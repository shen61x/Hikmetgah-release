import Foundation
import CryptoKit

enum HubError: LocalizedError {
    case unavailable(Int), limited(Int), incompatible, alreadyAvailable, noSpace, badFile, checksum, startFailed
    var errorDescription: String? {
        switch self {
        case .unavailable(let code): return T("Hugging Face antwortet mit HTTP %@.",String(code))
        case .limited(let seconds): return T("Hugging Face begrenzt Anfragen. Bitte in etwa %@ Sekunden erneut versuchen.",String(seconds))
        case .incompatible: return T("Keine vollständigen öffentlichen GGUF-Dateien für dieses Repository gefunden.")
        case .alreadyAvailable: return T("Dieses Modell ist bereits vorhanden.")
        case .noSpace: return T("Nicht genug freier Speicher für diesen Download.")
        case .badFile: return T("Die Datei ist kein vollständiges GGUF-Modell.")
        case .checksum: return T("Die Prüfsumme stimmt nicht mit Hugging Face überein.")
        case .startFailed: return T("Das gewählte GGUF konnte nicht geladen werden. Prüfe Modellarchitektur, Größe und verfügbaren Arbeitsspeicher.")
        }
    }
}
struct HubRepo: Codable, Identifiable {
    let id: String
    let gated: Gate?
    let tags: [String]?
    let sha: String?
    var gguf: Info? = nil
    /// Optional hub metadata; an unexpected shape must never hide the repository.
    struct Info: Codable {
        let total: Double?
        private enum CodingKeys: String, CodingKey { case total }
        init(from decoder: Decoder) throws { total = try? decoder.container(keyedBy:CodingKeys.self).decode(Double.self,forKey:.total) }
    }
    struct Gate: Codable {
        let enabled: Bool
        init(from decoder: Decoder) throws {
            let item = try decoder.singleValueContainer()
            enabled = (try? item.decode(Bool.self)) ?? true
        }
        func encode(to encoder: Encoder) throws { var item = encoder.singleValueContainer(); try item.encode(enabled) }
    }
}
struct HubFile: Codable {
    let path: String
    let size: Int64
    let type: String
    let lfs: LFS?
    struct LFS: Codable { let oid: String }
}
struct HubVariant: Codable, Identifiable {
    let repo: String
    let revision: String
    let label: String
    let files: [HubFile]
    var tags: [String]? = nil
    var topology: ModelTopology { .catalog(repo + "/" + label, tags: tags) }
    var id: String { repo + "/" + label }
    var bytes: Int64 { files.reduce(0) { $0 + $1.size } }
}
struct SavedGGUF: Codable, Identifiable {
    let id: UUID
    let repo: String
    let revision: String
    let label: String
    let firstFile: String
    let bytes: Int64
    var verifiedParts: [HubFile]? = nil
    var storageRoot: URL? = nil
    var title: String { URL(fileURLWithPath: label).lastPathComponent }
    var folder: URL { (storageRoot ?? Hub.root).appendingPathComponent(id.uuidString, isDirectory: true) }
    var url: URL { folder.appendingPathComponent(firstFile) }
}
final class HubDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let update: @Sendable (Int64) -> Void
    init(_ update: @escaping @Sendable (Int64) -> Void) { self.update = update }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        update(totalBytesWritten)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(request.url.map(Hub.allowed) == true ? request : nil)
    }
}
final class HubTransfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let target: URL
    private let update: @Sendable (Int64) -> Void
    private let lock = NSLock()
    private var cancelled = false
    private var task: URLSessionDownloadTask?
    private var completion: CheckedContinuation<Void, Error>?
    private var receivedFile = false
    private var finishError: Error?

    init(target: URL, update: @escaping @Sendable (Int64) -> Void) {
        self.target = target
        self.update = update
    }

    func run(_ url: URL) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (promise: CheckedContinuation<Void, Error>) in
                lock.lock()
                defer { lock.unlock() }
                if cancelled { promise.resume(throwing: CancellationError()); return }
                completion = promise
                let config = URLSessionConfiguration.ephemeral
                config.httpShouldSetCookies = false
                config.timeoutIntervalForRequest = 45
                config.timeoutIntervalForResource = 10_800
                let session = URLSession(configuration:config, delegate:self, delegateQueue:nil)
                let t = session.downloadTask(with:url)
                task = t
                t.resume()
            }
        } onCancel: {
            self.lock.lock()
            self.cancelled = true
            self.task?.cancel()
            self.lock.unlock()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(request.url.map(Hub.allowed) == true ? request : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > 0 { update(totalBytesWritten) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { throw HubError.unavailable(code) }
            try FileManager.default.moveItem(at:location,to:target)
            receivedFile = true
        } catch { finishError = error }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let promise = completion
        completion = nil
        self.task = nil
        lock.unlock()
        session.finishTasksAndInvalidate()
        if let failure = error ?? finishError { promise?.resume(throwing:failure) }
        else if receivedFile { promise?.resume() }
        else { promise?.resume(throwing:HubError.badFile) }
    }
}


actor HubQuota {
    static let shared = HubQuota()
    private var until = Date.distantPast
    func remaining() -> Int { max(0,Int(ceil(until.timeIntervalSinceNow))) }
    func limit(_ seconds: Int) { until = max(until, Date().addingTimeInterval(Double(seconds))) }
}
enum LocalModelPresence { case managed(SavedGGUF), configured }

enum Hub {
    static let base = URL(string: "https://huggingface.co")!
    static let root = ChatDisk.url.deletingLastPathComponent().appendingPathComponent("Modelle", isDirectory: true)
    static let downloadKey = "hikmetgah.textModelDownloadBookmark"
    static let historyKey = "hikmetgah.textModelLocations"
    static func resolve(_ data:Data) -> URL? {
        var stale=false
        guard let url=try? URL(resolvingBookmarkData:data,options:[.withoutUI,.withoutMounting],relativeTo:nil,bookmarkDataIsStale:&stale), !stale,
              let info=try? url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]),info.isDirectory == true,info.isSymbolicLink != true else {return nil}
        return url
    }
    static var downloadRoot: URL? {
        guard let bookmark=UserDefaults.standard.data(forKey:downloadKey) else {return root}
        return resolve(bookmark)
    }
    static func chooseDownloadRoot(_ url:URL) throws {
        let values=try url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true, FileManager.default.isWritableFile(atPath:url.path) else {throw HubError.badFile}
        let bookmark=try url.bookmarkData(options:[],includingResourceValuesForKeys:nil,relativeTo:nil)
        var history=UserDefaults.standard.array(forKey:historyKey) as? [Data] ?? []
        if !history.contains(bookmark) {history.append(bookmark)}
        UserDefaults.standard.set(history,forKey:historyKey)
        UserDefaults.standard.set(bookmark,forKey:downloadKey)
    }
    static var libraryRoots: [URL] {
        var result=[root]
        for data in UserDefaults.standard.array(forKey:historyKey) as? [Data] ?? [] {
            if let url=resolve(data), !result.contains(where:{$0.standardizedFileURL == url.standardizedFileURL}) {result.append(url)}
        }
        return result
    }
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 10_800
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()
    static func allowed(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.password == nil, let host = url.host?.lowercased() else { return false }
        return host == "huggingface.co" || host.hasSuffix(".huggingface.co") || host.hasSuffix(".hf.co")
    }
    static func component(_ s: String) -> Bool {
        !s.isEmpty && s != "." && s != ".." && s.utf8.count <= 240 &&
        s.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 65 && $0 <= 90) || ($0 >= 97 && $0 <= 122) || [45,46,95].contains($0) }
    }
    static func modelName(_ name: String) -> Bool {
        name.lowercased().hasSuffix(".gguf") && !name.hasPrefix(" ") &&
        component(name.replacingOccurrences(of:" ", with:"_"))
    }
    static func modelPath(_ value: String) -> [String]? {
        let items = value.components(separatedBy:"/")
        guard let last = items.last, modelName(last), items.dropLast().allSatisfy(component) else { return nil }
        return items
    }
    static func path(_ s: String) -> [String]? {
        let items = s.components(separatedBy: "/")
        return items.allSatisfy(component) ? items : nil
    }
    static func adding(_ parts: [String], to base: URL = base) -> URL {
        parts.reduce(base) { $0.appendingPathComponent($1, isDirectory: false) }
    }
    static func read<T: Decodable>(_ url: URL) async throws -> T {
        let remaining = await HubQuota.shared.remaining()
        if remaining > 0 { throw HubError.limited(remaining) }
        let (body, response) = try await session.data(for: URLRequest(url: url), delegate: HubDelegate { _ in })
        let http = response as? HTTPURLResponse
        let code = http?.statusCode ?? 0
        if code == 429 {
            let after = min(900,max(10,http?.value(forHTTPHeaderField:"Retry-After").flatMap(Int.init) ?? 60))
            await HubQuota.shared.limit(after)
            throw HubError.limited(after)
        }
        guard code == 200 else { throw HubError.unavailable(code) }
        return try JSONDecoder().decode(T.self, from: body)
    }
    static func search(_ query: String) async throws -> [HubRepo] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let direct = term.replacingOccurrences(of: "https://huggingface.co/", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if let repo = path(direct), repo.count == 2, !direct.contains("://") {
            let item: HubRepo = try await read(adding(["api","models"] + repo))
            return (item.gated?.enabled ?? false) ? [] : [item]
        }
        var c = URLComponents(url: adding(["api","models"]), resolvingAgainstBaseURL: false)!
        c.queryItems = [.init(name:"search",value:term), .init(name:"filter",value:"gguf"), .init(name:"sort",value:"downloads"), .init(name:"direction",value:"-1"), .init(name:"limit",value:"25")]
        c.queryItems? += ["tags","sha","gated","gguf"].map { .init(name:"expand[]",value:$0) }
        let items: [HubRepo] = try await read(c.url!)
        return items.filter { !($0.gated?.enabled ?? false) }
    }
    static func variants(_ repo: String, pinned: String? = nil, tags: [String]? = nil) async throws -> [HubVariant] {
        struct Meta: Decodable { let sha: String; let gated: HubRepo.Gate?; let tags: [String]? }
        guard let parts = path(repo), parts.count == 2 else { throw HubError.incompatible }
        let api = adding(["api","models"] + parts)
        let revision: String
        var metadata = tags
        if let pinned, pinned.range(of:"^[A-Fa-f0-9]{40}$",options:.regularExpression) != nil { revision = pinned }
        else {
            let meta: Meta = try await read(api)
            guard component(meta.sha), !(meta.gated?.enabled ?? false) else { throw HubError.incompatible }
            revision = meta.sha
            metadata = meta.tags ?? tags
        }
        var tree = URLComponents(url: adding(["tree",revision], to:api), resolvingAgainstBaseURL:false)!
        tree.queryItems = [.init(name:"recursive",value:"true")]
        let files: [HubFile] = try await read(tree.url!)
        let result = group(repo: repo, revision: revision, input: files, tags:metadata)
        guard !result.isEmpty else { throw HubError.incompatible }
        return result
    }
    static func auxiliary(_ file: String) -> Bool {
        let terms = file.lowercased().split { !$0.isLetter && !$0.isNumber }
        let blocklist: Set<String> = ["mmproj","projector","dspark","dflash","drafter","draft","mtp"]
        let prefixes = ["dflash","dspark","mmproj","projector","nextn"]
        return terms.contains { term in blocklist.contains(String(term)) || prefixes.contains { term.hasPrefix($0) } }
    }
    static func group(repo: String, revision: String, input: [HubFile], tags: [String]? = nil) -> [HubVariant] {
        var singles: [HubVariant] = []
        var groups: [String:[(Int,Int,HubFile)]] = [:]
        let regex = try! NSRegularExpression(pattern: #"^(.*)-([0-9]{5})-of-([0-9]{5})\.gguf$"#, options: [.caseInsensitive])
        for file in input where file.type == "file" && file.size > 0 && file.size < 2_000_000_000_000 && file.path.lowercased().hasSuffix(".gguf") {
            guard modelPath(file.path) != nil else { continue }
            guard !auxiliary(file.path) else { continue }
            let ns = file.path as NSString
            if let m = regex.firstMatch(in: file.path, range: NSRange(location:0,length:ns.length)),
               let index = Int(ns.substring(with:m.range(at:2))), let total = Int(ns.substring(with:m.range(at:3))), total > 1 {
                groups[ns.substring(with:m.range(at:1)), default:[]].append((index,total,file))
            } else {
                singles.append(.init(repo:repo,revision:revision,label:file.path,files:[file],tags:tags))
            }
        }
        for (name, parts) in groups {
            let sorted = parts.sorted { $0.0 < $1.0 }
            guard let count = sorted.first?.1, sorted.count == count,
                  sorted.enumerated().allSatisfy({ $0.offset + 1 == $0.element.0 && $0.element.1 == count }) else { continue }
            singles.append(.init(repo:repo,revision:revision,label:name + ".gguf",files:sorted.map { $0.2 },tags:tags))
        }
        return singles.sorted { $0.bytes < $1.bytes }
    }
    static func library() -> [SavedGGUF] {
        var seen=Set<UUID>()
        return libraryRoots.flatMap { directory in
            let folders=(try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey])) ?? []
            return folders.compactMap { folder -> SavedGGUF? in
                guard let info=try? folder.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]),info.isDirectory == true,info.isSymbolicLink != true,
                      let bytes=try? Data(contentsOf:folder.appendingPathComponent("model.json")),
                      var item=try? JSONDecoder().decode(SavedGGUF.self,from:bytes),item.id.uuidString == folder.lastPathComponent,
                      modelName(item.firstFile),!auxiliary(item.firstFile) else {return nil}
                item.storageRoot=directory
                guard FileManager.default.isReadableFile(atPath:item.url.path),seen.insert(item.id).inserted else {return nil}
                return item
            }
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
    static func delete(_ item: SavedGGUF, in directory: URL? = nil) throws {
        let base=directory ?? item.storageRoot ?? root
        if directory == nil && !libraryRoots.contains(where:{$0.standardizedFileURL == base.standardizedFileURL}) {throw HubError.badFile}
        let folder=base.appendingPathComponent(item.id.uuidString,isDirectory:true)
        let values=try folder.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true,
              let data=try? Data(contentsOf:folder.appendingPathComponent("model.json")),
              let stored=try? JSONDecoder().decode(SavedGGUF.self,from:data),
              stored.id == item.id, stored.repo == item.repo, stored.revision == item.revision,
              stored.label == item.label, stored.firstFile == item.firstFile, modelName(stored.firstFile) else {throw HubError.badFile}
        try FileManager.default.removeItem(at:folder)
    }
    static func complete(_ parts: [HubFile], in directory: URL, first: String) -> Bool {
        guard !parts.isEmpty, modelPath(parts[0].path)?.last == first,
              let kind = try? directory.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]),
              kind.isDirectory == true, kind.isSymbolicLink != true else { return false }
        var seen = Set<String>()
        return parts.allSatisfy { part in
            guard let name = modelPath(part.path)?.last, !auxiliary(part.path),
                  seen.insert(name.lowercased()).inserted else { return false }
            let url = directory.appendingPathComponent(name)
            guard let kind = try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),
                  kind.isRegularFile == true, kind.isSymbolicLink != true else { return false }
            return (try? verify(url,expectedBytes:part.size,sha:nil)) != nil
        }
    }
    static func sameContents(_ lhs: [HubFile], _ rhs: [HubFile]) -> Bool {
        func fingerprint(_ parts: [HubFile]) -> [String]? {
            guard !parts.isEmpty else { return nil }
            var tokens: [String] = []
            for part in parts {
                guard let sha = part.lfs?.oid.lowercased(),
                      sha.range(of:"^[0-9a-f]{64}$",options:.regularExpression) != nil else { return nil }
                tokens.append(String(part.size) + ":" + sha)
            }
            return tokens
        }
        guard let left = fingerprint(lhs), let right = fingerprint(rhs) else { return false }
        return left == right
    }
    static func existing(_ v: HubVariant, library: [SavedGGUF], in directory: URL? = nil) -> LocalModelPresence? {
        if configured(v) { return .configured }
        for item in library where item.bytes == v.bytes {
            let pinned = item.repo.caseInsensitiveCompare(v.repo) == .orderedSame && item.revision == v.revision && item.label == v.label
            let parts = item.verifiedParts ?? v.files
            guard pinned || (item.verifiedParts != nil && sameContents(parts,v.files)) else { continue }
            let folder = (directory ?? item.storageRoot ?? root).appendingPathComponent(item.id.uuidString,isDirectory:true)
            if complete(parts,in:folder,first:item.firstFile) { return .managed(item) }
        }
        return nil
    }
    private static let testedParts: [HubFile] = [
        .init(path:"Qwen4-35B-A3B-UD-IQ1_S-00001-of-00002.gguf",size:9_752_076_384,type:"file",
              lfs:.init(oid:"4356054864a5999aabbf931e13198f0c05bc3e9a65f95ab625caa412a2ce25ee")),
        .init(path:"Qwen4-35B-A3B-UD-IQ1_S-00002-of-00002.gguf",size:11_520_258_240,type:"file",
              lfs:.init(oid:"419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4")),
    ]
    private static func configured(_ v: HubVariant) -> Bool {
        guard sameContents(testedParts,v.files),
              let data = try? Data(contentsOf:LocalQwen.plist),
              let config = (try? PropertyListSerialization.propertyList(from:data,format:nil)) as? [String:Any],
              let args = config["ProgramArguments"] as? [String],
              let index = args.firstIndex(of:"-m"), args.indices.contains(index+1) else { return false }
        let first = URL(fileURLWithPath:args[index+1])
        return complete(testedParts,in:first.deletingLastPathComponent(),first:first.lastPathComponent)
    }
    static func download(_ choice: HubVariant, progress: @escaping @Sendable (Int64) -> Void) async throws -> SavedGGUF {
        guard existing(choice,library:library()) == nil else { throw HubError.alreadyAvailable }
        guard let repo = path(choice.repo), repo.count == 2, component(choice.revision),
              !choice.files.contains(where:{ auxiliary($0.path) }),
              let first = choice.files.first, let firstName = modelPath(first.path)?.last else { throw HubError.incompatible }
        guard let chosenRoot=downloadRoot else {throw LocalError.file(T("Der ausgewählte Downloadordner ist nicht verfügbar. Bitte verbinde den Datenträger oder wähle den Standardordner."))}
        let object = SavedGGUF(id: UUID(), repo: choice.repo, revision: choice.revision, label: choice.label, firstFile: firstName, bytes: choice.bytes, verifiedParts:choice.files,storageRoot:chosenRoot)
        let fm = FileManager.default
        try fm.createDirectory(at: object.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var success = false
        defer { if !success { try? fm.removeItem(at:object.folder) } }
        if let free = try? object.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, free < choice.bytes + 512_000_000 {
            throw HubError.noSpace
        }
        var completed: Int64 = 0
        for file in choice.files {
            try Task.checkCancellation()
            guard let parts = modelPath(file.path), let name = parts.last else { throw HubError.badFile }
            let url = adding(repo + ["resolve",choice.revision] + parts)
            let offset = completed
            let target = object.folder.appendingPathComponent(name)
            let transfer = HubTransfer(target:target) { progress(offset + $0) }
            try await transfer.run(url)
            try Task.checkCancellation()
            try await Task.detached { try verify(target, expectedBytes:file.size, sha:file.lfs?.oid) }.value
            completed += file.size
            progress(completed)
        }
        try Task.checkCancellation()
        try JSONEncoder().encode(object).write(to:object.folder.appendingPathComponent("model.json"),options:.atomic)
        success = true
        return object
    }
    static func verify(_ url: URL, expectedBytes: Int64, sha: String?) throws {
        guard let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize, Int64(size) == expectedBytes else { throw HubError.badFile }
        let f = try FileHandle(forReadingFrom: url)
        defer { try? f.close() }
        guard try f.read(upToCount:4) == Data("GGUF".utf8) else { throw HubError.badFile }
        guard let sha else { return }
        var digest = SHA256()
        digest.update(data:Data("GGUF".utf8))
        while let block = try f.read(upToCount:1024*1024), !block.isEmpty { digest.update(data:block) }
        let hex = digest.finalize().map { String(format:"%02x",$0) }.joined()
        guard hex == sha.lowercased().replacingOccurrences(of:"sha256:",with:"") else { throw HubError.checksum }
    }
}
// The mode records the successful launch configuration; it is not a GPU utilization measurement.
enum HubExecutionMode: Equatable {
    enum CPUReason: Equatable {
        case anotherServer, gpuStartFailed
        var message: String {
            switch self {
            case .anotherServer: return T("Läuft auf CPU (langsamer): anderer llama-server aktiv.")
            case .gpuStartFailed: return T("Läuft auf CPU (langsamer): GPU-Start fehlgeschlagen.")
            }
        }
    }
    case gpu, cpu(CPUReason)
    static func initial(memoryBytes:UInt64,anotherServer:Bool) -> Self {
        memoryBytes <= 16 * 1024 * 1024 * 1024 && anotherServer ? .cpu(.anotherServer) : .gpu
    }
    var isCPU: Bool { if case .cpu = self {return true};return false }
    var extraArguments: [String] {
        isCPU ? ["-ngl","0","-b","256","-ub","128","--no-warmup"] : ["-ngl","99","--flash-attn","on"]
    }
}
@MainActor final class HubEngine {
    static let shared = HubEngine()
    static let base = URL(string:"http://127.0.0.1:8098")!
    static let alias = "hub-local"
    private var process: ServerLifetime?
    private var activeID: UUID?
    private var loadedContext: Int?
    private var loadedMode: HubExecutionMode?
    private var loadedDevice:MacDeviceEvidence = .unknown
    func deviceEvidence(_ item:SavedGGUF) -> MacDeviceEvidence { isRunning(item) ? loadedDevice : .unknown }
    func executionMode(_ item: SavedGGUF) -> HubExecutionMode? { isRunning(item) ? loadedMode : nil }
    func isRunning(_ item: SavedGGUF) -> Bool { activeID == item.id && process?.isRunning == true }
    func stop() {
        if let process, process.isRunning { process.terminate() }
        process = nil
        activeID = nil
        loadedContext = nil
        loadedMode = nil
        loadedDevice = .unknown
    }
    func stopAndWait() async throws {
        let old = process
        let oldID = activeID
        let oldContext = loadedContext
        let oldMode = loadedMode
        let oldDevice = loadedDevice
        stop()
        for _ in 0..<24 {
            if old?.isRunning != true { return }
            try await Task.sleep(for:.milliseconds(125))
        }
        process = old
        activeID = oldID
        loadedContext = oldContext
        loadedMode = oldMode
        loadedDevice = oldDevice
        throw LocalError.startup(T("Das Modell wird noch beendet. Prüfe den Status bitte erneut."))
    }
    func start(_ item: SavedGGUF, contextTokens: Int = 4096, retryGPU: Bool = false) async throws {
        if !retryGPU, activeID == item.id, loadedContext == contextTokens, process?.isRunning == true, await LocalQwen.ready(Self.base) { return }
        try await stopAndWait()
        // Only stop a process whose lifetime is owned by this app. Never stop another llama-server.
        try await LocalQwen.stopOwned()
        let initial = HubExecutionMode.initial(memoryBytes:ProcessInfo.processInfo.physicalMemory,anotherServer:otherServerRunning())
        if initial.isCPU {
            // A GPU retry rechecks the constraint; if the other server is still active, keep the safe CPU mode.
            try await launch(item,contextTokens:contextTokens,mtp:false,mode:initial)
            return
        }
        let url = item.url
        let hasMTP = await Task.detached(priority:.utility) { EmbeddedDraft.hasMTP(url) }.value
        if hasMTP {
            do { try await launch(item,contextTokens:contextTokens,mtp:true,mode:.gpu); return }
            catch is CancellationError { throw CancellationError() }
            catch { try await stopAndWait() }
        }
        do { try await launch(item,contextTokens:contextTokens,mtp:false,mode:.gpu) }
        catch HubError.startFailed {
            try Task.checkCancellation()
            try await stopAndWait()
            try await launch(item,contextTokens:contextTokens,mtp:false,mode:.cpu(.gpuStartFailed))
        }
    }
    private func otherServerRunning() -> Bool {
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath:"/usr/bin/pgrep")
        probe.arguments = ["-x","llama-server"]
        probe.standardOutput = FileHandle.nullDevice
        do { try probe.run(); probe.waitUntilExit(); return probe.terminationStatus == 0 }
        catch { return false }
    }
    private func launch(_ item: SavedGGUF,contextTokens: Int,mtp: Bool,mode:HubExecutionMode) async throws {
        // Do not mistake a different listener for our own newly launched process.
        guard !(await LocalQwen.ready(Self.base)) else {throw HubError.startFailed}
        var args = ["-m",item.url.path,"--alias",Self.alias,"--host","127.0.0.1","--port","8098","-c",String(contextTokens),"--parallel","1","--cache-ram","0","--offline","--no-webui-mcp-proxy","--no-agent","--no-reasoning-preserve"]
        args += mode.extraArguments
        if mtp { args += EmbeddedDraft.flags }
        let engine=try LlamaRuntime.serverURL().path
        let diagnostic=await MacDeviceEvidence.diagnosticArguments(engine:engine,args:args)
        let capture=StartupBackendCapture()
        let p = try ServerLifetime(command:["--run",engine] + diagnostic,startupCapture:capture)
        process = p
        activeID = item.id
        loadedContext = contextTokens
        do {
            for _ in 0..<(mode.isCPU ? 480 : 90) {
                try Task.checkCancellation()
                guard p.isRunning else { throw HubError.startFailed }
                if await LocalQwen.ready(Self.base) { try await Task.sleep(for:.milliseconds(100)); loadedMode=mode; loadedDevice=capture.finish(forcedCPU:mode.isCPU); return }
                try await Task.sleep(for:.milliseconds(500))
            }
            throw HubError.startFailed
        } catch { _=capture.finish(); try? await stopAndWait(); throw error }
    }
}
