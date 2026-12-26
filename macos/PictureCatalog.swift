import Foundation

enum PictureMLXBackend: String, Sendable {
    case flux = "mflux-community/flux2-klein-4b-mflux-q4"
    case zImage = "mflux-community/z-image-turbo-mflux-q4"

    var revision: String {
        switch self {
        case .flux: return "794cd159538149ad9830848508c31f0ea7088e58"
        case .zImage: return "f427e257d8e6ffa03edd4d9ac554a05809da456c"
        }
    }
    var module: String {
        switch self {
        case .flux: return "mflux.models.flux2.cli.flux2_generate"
        case .zImage: return "mflux.models.z_image.cli.z_image_turbo_generate"
        }
    }
    var baseModel: String { self == .flux ? "flux2-klein-4b" : "z-image-turbo" }
    var steps: Int { self == .flux ? 4 : 9 }
    var label: String { self == .flux ? "FLUX" : "Z-Image Turbo" }
}

struct PictureAsset: Codable, Sendable {
    let path: String
    let size: Int64
    let sha: String?
}
struct PictureModel: Codable, Identifiable, Sendable {
    let title: String
    let repo: String
    let revision: String
    let prefix: String
    let width: Int
    let height: Int
    let xl: Bool
    let parts: [PictureAsset]
    var id: String { repo }
    var mlxBackend: PictureMLXBackend? { PictureMLXBackend(rawValue:repo) }
    var bytes: Int64 { parts.reduce(0) { $0 + $1.size } }
    var resolution: String { "\(width) × \(height)" }
    var source: URL { Hub.adding(repo.split(separator:"/").map(String.init)) }
    var folderName: String {
        if repo == "apple/coreml-stable-diffusion-v1-4" { return "SD14-" + revision }
        return (Hub.path(repo)?.last ?? "CoreML") + "-" + revision
    }
    var commandFlags: [String] { xl ? ["--xl"] : [] }
    var valid: Bool {
        let isMLX = mlxBackend != nil
        guard (PictureCatalog.accepts(repo) || isMLX), revision.range(of:"^[0-9a-f]{40}$",options:.regularExpression) != nil,
              (isMLX ? prefix.isEmpty : ["compiled","original/compiled"].contains(prefix)),
              (256...1536).contains(width), (256...1536).contains(height),
              width.isMultiple(of:64), height.isMultiple(of:64), (5...120).contains(parts.count),
              Set(parts.map(\.path)).count == parts.count,
              parts.allSatisfy({ Hub.path($0.path) != nil && (1...14_000_000_000).contains($0.size) }),
              bytes < 20_000_000_000 else { return false }
        let dirs = Set(parts.compactMap { Hub.path($0.path)?.first })
        if let mlxBackend {
            let expected: Set<String> = ["transformer","vae","text_encoder","tokenizer"]
            return revision == mlxBackend.revision && width == 512 && height == 512 && !xl &&
                dirs == expected && parts.allSatisfy {
                    if $0.path.hasSuffix(".safetensors") { return $0.sha?.range(of:"^[0-9a-f]{64}$",options:.regularExpression) != nil }
                    return $0.path.hasSuffix(".json") || $0.path == "tokenizer/chat_template.jinja"
                }
        }
        var required: Set<String> = ["TextEncoder.mlmodelc","Unet.mlmodelc","VAEDecoder.mlmodelc","merges.txt","vocab.json"]
        if xl { required.insert("TextEncoder2.mlmodelc") }
        return required.isSubset(of:dirs) && xl == (repo.contains("-xl-"))
    }
}
enum PictureCatalog {
    private struct Meta: Decodable { let sha: String; let gated: HubRepo.Gate? }
    private struct ModelSchema: Decodable {
        let inputSchema: [Input]
        struct Input: Decodable { let name: String; let shape: String? }
    }
    static let base = PictureModel(title:"Stable Diffusion 1.4",repo:"apple/coreml-stable-diffusion-v1-4",
                                   revision:"12d7ed98a2ddd7fb055c1671e0a538dad31892e5",prefix:"original/compiled",
                                   width:512,height:512,xl:false,parts:resource("SD14CoreML",as:[PictureAsset].self) ?? [])
    static let bundled = ([base] + (resource("ImageSeedCatalog",as:[PictureModel].self) ?? [])).filter(\.valid)
    private static func resource<Value:Decodable>(_ name: String, as type: Value.Type) -> Value? {
        Bundle.main.url(forResource:name,withExtension:"json").flatMap {
            guard let data = try? Data(contentsOf:$0) else { return nil }
            return try? JSONDecoder().decode(Value.self,from:data)
        }
    }
    static func accepts(_ name: String) -> Bool {
        guard let path = Hub.path(name), path.count == 2, path[0] == "apple" else { return false }
        return path[1].range(of:#"^coreml-stable-diffusion-(?:v1-[0-9]+|2(?:-[0-9]+)?-base|xl-base)(?:-palettized)?$"#,options:.regularExpression) != nil
    }
    static func dimensions(from shape: String) -> (Int,Int)? {
        let numbers = shape.trimmingCharacters(in:CharacterSet(charactersIn:"[] "))
            .split(separator:",").compactMap { Int($0.trimmingCharacters(in:.whitespaces)) }
        guard numbers.count == 4, numbers[1] == 4, (32...192).contains(numbers[2]), (32...192).contains(numbers[3]),
              numbers[2].isMultiple(of:8), numbers[3].isMultiple(of:8) else { return nil }
        return (numbers[3]*8,numbers[2]*8)
    }
    static func network() async throws -> [PictureModel] {
        let root = Hub.adding(["api","models"])
        var query = URLComponents(url:root,resolvingAgainstBaseURL:false)!
        query.queryItems = [.init(name:"author",value:"apple"),.init(name:"search",value:"coreml-stable-diffusion"),.init(name:"limit",value:"40")]
        let repos: [HubRepo] = try await Hub.read(query.url!)
        let candidates = repos.filter { accepts($0.id) && !($0.gated?.enabled ?? false) && !bundled.map(\.id).contains($0.id) }
        var result: [PictureModel] = []
        for repo in candidates.prefix(8) {
            try Task.checkCancellation()
            if let value = try? await details(repo.id) { result.append(value) }
        }
        return result
    }
    private static func details(_ repo: String) async throws -> PictureModel {
        guard accepts(repo), let path = Hub.path(repo) else { throw HubError.incompatible }
        let api = Hub.adding(["api","models"] + path)
        let meta: Meta = try await Hub.read(api)
        guard !(meta.gated?.enabled ?? false), meta.sha.range(of:"^[0-9a-f]{40}$",options:.regularExpression) != nil else { throw HubError.incompatible }
        let xl = repo.contains("-xl-")
        for prefix in xl ? ["compiled","original/compiled"] : ["original/compiled","compiled"] {
            guard let folders = Hub.path(prefix) else { continue }
            var tree = URLComponents(url:Hub.adding(["tree",meta.sha] + folders,to:api),resolvingAgainstBaseURL:false)!
            tree.queryItems = [.init(name:"recursive",value:"true")]
            guard let files: [HubFile] = try? await Hub.read(tree.url!) else { continue }
            let required = ["TextEncoder.mlmodelc","TextEncoder2.mlmodelc","Unet.mlmodelc","VAEDecoder.mlmodelc","SafetyChecker.mlmodelc","vocab.json","merges.txt"]
            let parts: [PictureAsset] = files.compactMap { item in
                guard item.type == "file", item.path.hasPrefix(prefix+"/") else { return nil }
                let relative = String(item.path.dropFirst(prefix.count+1))
                guard let first = Hub.path(relative)?.first, required.contains(first) else { return nil }
                return .init(path:relative,size:item.size,sha:item.lfs?.oid)
            }
            guard parts.contains(where:{ $0.path == "Unet.mlmodelc/metadata.json" }) else { continue }
            let schemaURL = Hub.adding(path + ["resolve",meta.sha] + folders + ["Unet.mlmodelc","metadata.json"])
            guard let schema: [ModelSchema] = try? await Hub.read(schemaURL),
                  let shape = schema.first?.inputSchema.first(where:{ $0.name == "sample" })?.shape,
                  let (width,height) = dimensions(from:shape) else { continue }
            let label = path[1].replacingOccurrences(of:"coreml-stable-diffusion-",with:"")
            let name = "Stable Diffusion " + label.replacingOccurrences(of:"xl",with:"XL").replacingOccurrences(of:"-",with:" ")
            let candidate = PictureModel(title:name,repo:repo,revision:meta.sha,prefix:prefix,width:width,height:height,xl:xl,parts:parts)
            if candidate.valid { return candidate }
        }
        throw HubError.incompatible
    }
}

enum PictureModelFiles {
    static func canRemove(_ model: PictureModel, in root: URL) -> Bool {
        guard model.valid, Hub.component(model.folderName) else { return false }
        let folder = root.appendingPathComponent(model.folderName,isDirectory:true)
        guard let kind = try? folder.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]),
              kind.isDirectory == true, kind.isSymbolicLink != true else { return false }
        return true
    }

    static func remove(_ model: PictureModel, in root: URL) throws {
        let fm = FileManager.default
        let folder = root.appendingPathComponent(model.folderName,isDirectory:true)
        let keys: Set<URLResourceKey> = [.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey]
        guard canRemove(model,in:root),
              let r = try? root.resourceValues(forKeys:keys),
              r.isDirectory == true, r.isSymbolicLink != true,
              folder.resolvingSymlinksInPath().deletingLastPathComponent().standardizedFileURL.path ==
              root.resolvingSymlinksInPath().standardizedFileURL.path else {
            throw LocalError.file(T("Der Modellordner ist nicht eindeutig. Nichts wurde gelöscht."))
        }
        let files = Set(model.parts.map(\.path))
        var directories = Set<String>()
        for file in files {
            guard var components = Hub.path(file) else { throw HubError.badFile }
            while components.count > 1 {
                components.removeLast()
                directories.insert(components.joined(separator:"/"))
            }
        }
        var scanFailed = false
        guard let scan = fm.enumerator(at:folder,includingPropertiesForKeys:Array(keys),options:[],errorHandler:{ _,_ in
            scanFailed = true
            return false
        }) else { throw HubError.badFile }
        let prefix = folder.standardizedFileURL.path + "/"
        for case let entry as URL in scan {
            let path = entry.standardizedFileURL.path
            guard path.hasPrefix(prefix), let kind = try? entry.resourceValues(forKeys:keys),
                  kind.isSymbolicLink != true else {
                throw LocalError.file(T("Der Modellordner enthält fremde Dateien oder Verknüpfungen. Nichts wurde gelöscht."))
            }
            let relative = String(path.dropFirst(prefix.count))
            guard (kind.isDirectory == true && directories.contains(relative)) ||
                  (kind.isRegularFile == true && files.contains(relative)) else {
                throw LocalError.file(T("Der Modellordner enthält fremde Dateien oder Verknüpfungen. Nichts wurde gelöscht."))
            }
        }
        guard !scanFailed else { throw LocalError.file(T("Der Modellordner konnte nicht vollständig geprüft werden. Nichts wurde gelöscht.")) }
        try fm.removeItem(at:folder)
    }
}
