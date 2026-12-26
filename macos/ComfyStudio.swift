import SwiftUI
import AppKit
import Foundation
import AVFoundation
import UniformTypeIdentifiers

enum ImageRunTime {
    static func seconds(since start: ContinuousClock.Instant) -> Double {
        let d=start.duration(to:.now).components
        return max(0,Double(d.seconds)+Double(d.attoseconds)/1e18)
    }
    static func clock(_ seconds:Double) -> String {
        let n=Int(max(0,seconds.rounded(.down)))
        return String(format:"%02d:%02d",n/60,n%60)
    }
    static func finished(_ seconds:Double) -> String {
        if seconds < 60 { return String(format:"%.1f s",locale:Locale.current,seconds) }
        return clock(seconds) + " min"
    }
}
struct ComfyFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
struct ComfyOutput: Identifiable, Hashable {
    let filename: String
    let subfolder: String
    let type: String
    var id: String { "\(type)/\(subfolder)/\(filename)" }
    var isVideo: Bool { ["mp4","webm","mov","mkv"].contains((filename as NSString).pathExtension.lowercased()) }
}
final class ComfyNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
struct ComfyClient {
    let port: Int
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.connectionProxyDictionary = [:]; c.timeoutIntervalForRequest = 10; c.timeoutIntervalForResource = 300
        c.urlCache = nil
        return URLSession(configuration:c,delegate:ComfyNoRedirect(),delegateQueue:nil)
    }()
    var base: URL { URL(string:"http://127.0.0.1:\(port)")! }
    func request(_ path: String, body: [String:Any]? = nil) async throws -> Data {
        var r = URLRequest(url:base.appendingPathComponent("api").appendingPathComponent(path)); r.timeoutInterval = 10
        if let body { r.httpMethod = "POST"; r.httpBody = try JSONSerialization.data(withJSONObject:body); r.setValue("application/json",forHTTPHeaderField:"Content-Type") }
        return try await perform(r)
    }
    private func perform(_ request: URLRequest) async throws -> Data {
        let (data,response) = try await session.data(for:request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ComfyFailure(message:"ComfyUI: HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0) – \(String(decoding:data.prefix(1500),as:UTF8.self))")
        }
        return data
    }
    func object(_ path: String, body: [String:Any]? = nil) async throws -> [String:Any] {
        guard let o = try JSONSerialization.jsonObject(with: await request(path,body:body)) as? [String:Any] else { throw ComfyFailure(message:"Ungültige ComfyUI-Antwort.") }; return o
    }
    func checkpoints() async throws -> [String] {
        let data = try await object("object_info/CheckpointLoaderSimple")
        let node = data["CheckpointLoaderSimple"] as? [String:Any]
        let input = node?["input"] as? [String:Any]
        let required = input?["required"] as? [String:Any]
        return (required?["ckpt_name"] as? [Any])?.first as? [String] ?? []
    }
    func upload(_ url: URL) async throws -> String {
        let bytes = try Data(contentsOf:url)
        guard bytes.count <= 30*1024*1024, NSImage(data:bytes) != nil else { throw ComfyFailure(message:"Nur gültige Bilder bis 30 MB werden unterstützt.") }
        let ext = url.pathExtension.lowercased()
        guard ["png","jpg","jpeg","webp","bmp","tiff","gif"].contains(ext) else { throw ComfyFailure(message:"Nicht unterstütztes Bildformat.") }
        let name = "hikmetgah-" + UUID().uuidString + "." + ext, boundary = UUID().uuidString
        var r = URLRequest(url:base.appendingPathComponent("api/upload/image")); r.httpMethod = "POST"
        r.setValue("multipart/form-data; boundary=\(boundary)",forHTTPHeaderField:"Content-Type")
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"\(name)\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8)
        body.append(bytes); body.append(Data("\r\n--\(boundary)--\r\n".utf8)); r.httpBody = body
        let result = try JSONSerialization.jsonObject(with:await perform(r)) as? [String:Any]
        guard let actual = result?["name"] as? String, actual == name else { throw ComfyFailure(message:"Bildübertragung fehlgeschlagen.") }
        return actual
    }
    func submit(_ graph: [String:Any]) async throws -> String {
        let result = try await object("prompt",body:["prompt":graph,"client_id":UUID().uuidString])
        guard let id = result["prompt_id"] as? String, UUID(uuidString:id) != nil else { throw ComfyFailure(message:"Workflow wurde nicht angenommen.") }; return id
    }
    func outputs(_ id: String) async throws -> [ComfyOutput]? {
        let all = try await object("history/\(id)")
        guard let history = all[id] as? [String:Any] else { return nil }
        let status = history["status"] as? [String:Any]
        if status?["status_str"] as? String == "error" { throw ComfyFailure(message:"Workflow fehlgeschlagen. Prüfe Modell, Nodes und Arbeitsspeicher. Details im ComfyUI-Editor.") }
        guard status?["completed"] as? Bool == true else { return nil }
        let nodes = history["outputs"] as? [String:Any] ?? [:]
        var result: [ComfyOutput] = []
        for key in nodes.keys.sorted() {
            guard let node = nodes[key] as? [String:Any] else { continue }
            for kind in ["images","gifs","videos","video"] {
                for item in node[kind] as? [[String:Any]] ?? [] {
                    guard let filename = item["filename"] as? String, !filename.isEmpty, let type = item["type"] as? String, ["output","temp"].contains(type) else { continue }
                    let ext = (filename as NSString).pathExtension.lowercased()
                    guard ["png","jpg","jpeg","webp","gif","mp4","webm","mov","mkv"].contains(ext) else { continue }
                    result.append(.init(filename:filename,subfolder:item["subfolder"] as? String ?? "",type:type))
                }
            }
        }
        return Array(Set(result)).sorted{$0.id < $1.id}
    }
    func fetch(_ output: ComfyOutput) async throws -> Data {
        var u = URLComponents(url:base.appendingPathComponent("api/view"),resolvingAgainstBaseURL:false)!
        u.queryItems = [.init(name:"filename",value:output.filename),.init(name:"subfolder",value:output.subfolder),.init(name:"type",value:output.type)]
        guard let url = u.url else { throw ComfyFailure(message:"Ungültige Ausgabe.") }
        return try await perform(URLRequest(url:url))
    }
    static func parse(_ data: Data) throws -> [String:Any] {
        guard data.count <= 4*1024*1024, let g = try JSONSerialization.jsonObject(with:data) as? [String:Any], !g.isEmpty, g.count <= 512,
              g.values.allSatisfy({ v in guard let n = v as? [String:Any] else{return false}; return n["class_type"] is String && n["inputs"] is [String:Any] }) else { throw ComfyFailure(message:"Bitte den Workflow in ComfyUI als API-JSON exportieren (nicht das normale Editor-JSON).") }; return g
    }
    static let testGraph: [String:Any] = ["1":["class_type":"EmptyImage","inputs":["width":128,"height":128,"batch_size":1,"color":0x21CDE5]],"2":["class_type":"SaveImage","inputs":["images":["1",0],"filename_prefix":"Hikmetgah-Test"]]]
    static func fluxGraph(prompt: String, edge: Int, seed: UInt64, reference: String? = nil, secondReference: String? = nil) -> [String:Any] {
        var g: [String:Any] = [
          "1":["class_type":"UnetLoaderGGUF","inputs":["unet_name":"flux-2-klein-4b-Q4_K_M.gguf"]],
          "2":["class_type":"CLIPLoaderGGUF","inputs":["clip_name":"Qwen3-4B-Q4_K_M.gguf","type":"flux2"]],
          "3":["class_type":"VAELoader","inputs":["vae_name":"flux2-vae.safetensors"]],
          "4":["class_type":"CLIPTextEncode","inputs":["clip":["2",0],"text":prompt]],
          "5":["class_type":"ConditioningZeroOut","inputs":["conditioning":["4",0]]],
          "6":["class_type":"EmptyFlux2LatentImage","inputs":["width":edge,"height":edge,"batch_size":1]],
          "7":["class_type":"Flux2Scheduler","inputs":["steps":4,"width":edge,"height":edge]],
          "8":["class_type":"RandomNoise","inputs":["noise_seed":seed]],
          "9":["class_type":"KSamplerSelect","inputs":["sampler_name":"euler"]],
          "10":["class_type":"CFGGuider","inputs":["model":["1",0],"positive":["4",0],"negative":["5",0],"cfg":1.0]],
          "11":["class_type":"SamplerCustomAdvanced","inputs":["noise":["8",0],"guider":["10",0],"sampler":["9",0],"sigmas":["7",0],"latent_image":["6",0]]],
          "12":["class_type":"VAEDecode","inputs":["samples":["11",0],"vae":["3",0]]],
          "13":["class_type":"SaveImage","inputs":["images":["12",0],"filename_prefix":"Hikmetgah-FLUX"]]
        ]
        if let reference {
            g["14"]=["class_type":"LoadImage","inputs":["image":reference]]
            g["15"]=["class_type":"ImageScaleToTotalPixels","inputs":["image":["14",0],"upscale_method":"area","megapixels":Double(edge*edge)/1_000_000,"resolution_steps":16]]
            g["16"]=["class_type":"GetImageSize","inputs":["image":["15",0]]]
            g["17"]=["class_type":"VAEEncode","inputs":["pixels":["15",0],"vae":["3",0]]]
            g["18"]=["class_type":"ReferenceLatent","inputs":["conditioning":["4",0],"latent":["17",0]]]
            g["19"]=["class_type":"ReferenceLatent","inputs":["conditioning":["5",0],"latent":["17",0]]]
            g["6"]=["class_type":"EmptyFlux2LatentImage","inputs":["width":["16",0],"height":["16",1],"batch_size":1]]
            g["7"]=["class_type":"Flux2Scheduler","inputs":["steps":4,"width":["16",0],"height":["16",1]]]
            g["10"]=["class_type":"CFGGuider","inputs":["model":["1",0],"positive":["18",0],"negative":["19",0],"cfg":1.0]]
            // A second independent reference is encoded and appended, not mixed into a collage.
            // ReferenceLatent explicitly supports chaining; preserve the first input's aspect ratio.
            if let secondReference {
                g["21"]=["class_type":"LoadImage","inputs":["image":secondReference]]
                g["22"]=["class_type":"ImageScaleToTotalPixels","inputs":["image":["21",0],"upscale_method":"area","megapixels":Double(edge*edge)/1_000_000,"resolution_steps":16]]
                g["23"]=["class_type":"VAEEncode","inputs":["pixels":["22",0],"vae":["3",0]]]
                g["24"]=["class_type":"ReferenceLatent","inputs":["conditioning":["18",0],"latent":["23",0]]]
                g["25"]=["class_type":"ReferenceLatent","inputs":["conditioning":["19",0],"latent":["23",0]]]
                g["10"]=["class_type":"CFGGuider","inputs":["model":["1",0],"positive":["24",0],"negative":["25",0],"cfg":1.0]]
                g["13"]=["class_type":"SaveImage","inputs":["images":["12",0],"filename_prefix":"Hikmetgah-MultiReference"]]
            }
        }
        return g
    }
    static func sdGraph(checkpoint: String, prompt: String, negative: String, steps: Int, edge: Int, seed: UInt64) -> [String:Any] {
        ["1":["class_type":"CheckpointLoaderSimple","inputs":["ckpt_name":checkpoint]],
         "2":["class_type":"CLIPTextEncode","inputs":["text":prompt,"clip":["1",1]]],
         "3":["class_type":"CLIPTextEncode","inputs":["text":negative,"clip":["1",1]]],
         "4":["class_type":"EmptyLatentImage","inputs":["width":edge,"height":edge,"batch_size":1]],
         "5":["class_type":"KSampler","inputs":["model":["1",0],"positive":["2",0],"negative":["3",0],"latent_image":["4",0],"seed":seed,"steps":steps,"cfg":7.0,"sampler_name":"euler","scheduler":"normal","denoise":1.0]],
         "6":["class_type":"VAEDecode","inputs":["samples":["5",0],"vae":["1",2]]],
         "7":["class_type":"SaveImage","inputs":["images":["6",0],"filename_prefix":"Hikmetgah"]]]
    }
}

@MainActor final class ComfyStudioModel: ObservableObject {
    nonisolated static let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Hikmetgâh/ComfyUI",isDirectory:true)
    @Published var selected = false
    @Published private(set) var ready = false
    @Published private(set) var busy = false
    @Published private(set) var runStarted: ContinuousClock.Instant?
    @Published private(set) var lastRunSeconds: Double?
    @Published private(set) var status = "Engine aus"
    @Published private(set) var error: String?
    @Published private(set) var results: [ComfyOutput] = []
    @Published private(set) var image: NSImage?
    @Published private(set) var previewURL: URL?
    let player = AVPlayer()
    @Published private(set) var checkpoints: [String] = []
    @Published var checkpoint = ""
    @Published var prompt = ""
    @Published var negative = ""
    @Published var steps = 20
    @Published var edge = 512
    @Published private(set) var graphName = ""
    @Published private(set) var nodes: [String] = []
    @Published var textNode = ""
    @Published var imageNode = ""
    @Published private(set) var imageNodes: [String] = []
    @Published private(set) var reference: URL?
    @Published private(set) var secondReference: URL?
    @Published var outputID = ""
    private var graph: [String:Any] = [:]
    private var client: ComfyClient?
    private var lease: ServerLifetime?
    private var job: Task<Void,Never>?
    private var previewData: Data?
    var installed: Bool { FileManager.default.isExecutableFile(atPath:Self.root.appendingPathComponent("venv/bin/python").path) && FileManager.default.fileExists(atPath:Self.root.appendingPathComponent("engine/main.py").path) }
    var editor: URL? { ready ? client?.base : nil }
    func start() {
        guard !busy, !ready, installed else { return }
        status = "Engine startet …"; error=nil; busy=true
        job = Task { @MainActor in
            defer { busy=false; job=nil }
            do {
                let c = ComfyClient(port:Int.random(in:49152...65534))
                let root=Self.root, engine=root.appendingPathComponent("engine")
                let env=ProcessInfo.processInfo.environment.merging(["PYTORCH_ENABLE_MPS_FALLBACK":"1","HF_HUB_OFFLINE":"1","TRANSFORMERS_OFFLINE":"1","PYTHONNOUSERSITE":"1"]) { _,new in new }
                let l=try ServerLifetime(command:["--run",root.appendingPathComponent("venv/bin/python").path,engine.appendingPathComponent("main.py").path,"--listen","127.0.0.1","--port",String(c.port),"--offline","--disable-all-custom-nodes","--whitelist-custom-nodes","ComfyUI-GGUF","--disable-auto-launch","--disable-metadata"],environment:env,directory:engine)
                lease=l; client=c
                for _ in 0..<90 {
                    try Task.checkCancellation()
                    guard l.isRunning else {throw ComfyFailure(message:"ComfyUI ist beim Start beendet worden (Code \(l.exitCode ?? -1)).")}
                    if let s = try? await c.object("system_stats"), s["system"] != nil { ready=true; status="Lokal verbunden"; await refresh(); return }
                    try await Task.sleep(for:.seconds(1))
                }
                throw ComfyFailure(message:"ComfyUI antwortet nicht.")
            } catch { lease?.terminate(); lease=nil; client=nil; ready=false; status="Engine aus"; if !Task.isCancelled { self.error=error.localizedDescription } }
        }
    }
    func openModels() { NSWorkspace.shared.open(Self.root.appendingPathComponent("engine/models",isDirectory:true)) }
    func refresh() async {
        guard let c=client, ready else{return}
        do { checkpoints=try await c.checkpoints(); if !checkpoints.contains(checkpoint){checkpoint=checkpoints.first ?? ""} }catch { self.error=error.localizedDescription }
    }
    func stop() { player.pause(); job?.cancel(); lease?.terminate(); lease=nil; client=nil; ready=false; status="Engine aus" }
    func importGraph() {
        let panel=NSOpenPanel(); panel.allowedContentTypes=[.json]; panel.allowsMultipleSelection=false
        guard panel.runModal() == .OK, let url=panel.url else{return}
        do {
            let new=try ComfyClient.parse(Data(contentsOf:url)); graph=new; graphName=url.lastPathComponent
            nodes=new.keys.sorted().filter { key in ((new[key] as? [String:Any])?["inputs"] as? [String:Any])?["text"] is String }
            imageNodes=new.keys.sorted().filter { key in (new[key] as? [String:Any])?["class_type"] as? String == "LoadImage" }
            // Automatically select only an unambiguous text input; retain manual override.
            textNode=nodes.count == 1 ? nodes[0] : ""
            if !textNode.isEmpty, let node=new[textNode] as? [String:Any], let inputs=node["inputs"] as? [String:Any] { prompt=inputs["text"] as? String ?? "" }
            imageNode=""; reference=nil; secondReference=nil; error=nil
        } catch { self.error=error.localizedDescription }
    }
    func chooseReference(second: Bool = false) {
        let panel=NSOpenPanel(); panel.allowedContentTypes=[.image]; panel.allowsMultipleSelection=false
        if panel.runModal() == .OK { if second { secondReference=panel.url } else { reference=panel.url } }
    }
    enum Mode: String, CaseIterable, Identifiable { case flux="FLUX.2 Klein 4B Q4 – Text zu Bild", fluxEdit="FLUX.2 Klein 4B Q4 – Bild bearbeiten", multiReference="FLUX.2 Klein – Multi-Reference / Object Swap", styleTransfer="FLUX.2 Klein – Style Transfer", test="Verbindungstest", image="Text zu Bild (SD/SDXL)", workflow="Eigener API-Workflow"; static var allCases: [Mode] { [.flux, .fluxEdit, .multiReference, .styleTransfer, .workflow] }; var id: String {rawValue} }
    enum StylePreset: String, CaseIterable, Identifiable {
        case oil="Ölgemälde", watercolor="Aquarell", pencil="Bleistiftzeichnung", anime="Anime", comic="Comic", lineArt="Ausmalbild / Line Art", reference="Stil aus Bild 2", custom="Eigener Stil"
        var id:String { rawValue }
        var instruction:String {
            switch self {
            case .oil: return "Re-render image 1 as an expressive oil painting with rich textured brushstrokes and painted canvas texture."
            case .watercolor: return "Re-render image 1 as a luminous watercolor illustration, with soft transparent washes and subtle watercolor paper texture."
            case .pencil: return "Convert image 1 into a detailed graphite pencil drawing on white paper, with delicate hatching and realistic shading."
            case .anime: return "Re-render image 1 as a polished anime illustration with clean expressive outlines, cel shading and harmonious colors."
            case .comic: return "Re-render image 1 as a colorful comic-book illustration with bold ink outlines and graphic shading."
            case .lineArt: return "Convert image 1 into crisp black and white coloring-book line art, with clean closed contours on white paper, no shading or text."
            case .reference: return "Apply the visual art style, color palette, texture and rendering technique from image 2 to image 1. Do not copy the subject or objects of image 2."
            case .custom: return "Transform the artistic style of image 1 as requested."
            }
        }
    }
    @Published var stylePreset: StylePreset = .oil
    @Published var styleDetails = ""
    @Published private(set) var styleReference: URL?
    func chooseStyleReference() { let panel=NSOpenPanel();panel.allowedContentTypes=[.image];panel.allowsMultipleSelection=false;if panel.runModal() == .OK {styleReference=panel.url} }
    var stylePrompt: String { stylePreset.instruction + " Preserve the original subject, identity, pose, proportions, composition and scene of image 1. " + styleDetails.trimmingCharacters(in:.whitespacesAndNewlines) }
    var styleReady: Bool { reference != nil && (stylePreset != .reference || styleReference != nil) && (stylePreset != .custom || !styleDetails.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) }
    @Published var mode: Mode = .flux
    var fluxReady: Bool { ["diffusion_models/flux-2-klein-4b-Q4_K_M.gguf","text_encoders/Qwen3-4B-Q4_K_M.gguf","vae/flux2-vae.safetensors"].allSatisfy{FileManager.default.fileExists(atPath:Self.root.appendingPathComponent("engine/models/"+$0).path)} }
    func run(prepare: @escaping @MainActor () async throws -> Void) {
        guard ready, !busy, let c=client else{return}
        busy=true; error=nil; results=[]; image=nil; previewData=nil; clearPreview(); status="Workflow wird vorbereitet …"
        let started=ContinuousClock.now; runStarted=started; lastRunSeconds=nil
        job=Task{@MainActor in
            defer{lastRunSeconds=ImageRunTime.seconds(since:started);runStarted=nil;busy=false;job=nil}
            do {
                var g: [String:Any]
                switch mode {
                case .flux, .fluxEdit, .multiReference:
                    guard fluxReady, !prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {throw ComfyFailure(message:"FLUX-Modell und Prompt erforderlich.")}
                    var uploaded: String? = nil
                    var uploadedSecond: String? = nil
                    if mode == .fluxEdit || mode == .multiReference {guard let ref=reference else {throw ComfyFailure(message:"Bitte das erste Referenzbild auswählen.")};uploaded=try await c.upload(ref)}
                    if mode == .multiReference {guard let ref=secondReference else {throw ComfyFailure(message:"Bitte das zweite Referenzbild auswählen.")};uploadedSecond=try await c.upload(ref)}
                    g=ComfyClient.fluxGraph(prompt:prompt,edge:mode == .multiReference ? min(edge,768) : edge,seed:UInt64.random(in:0...UInt64(Int64.max)),reference:uploaded,secondReference:uploadedSecond)
                case .styleTransfer:
                    guard fluxReady, styleReady, let ref=reference else {throw ComfyFailure(message:"Bitte Ausgangsbild und passenden Stil auswählen.")}
                    let uploaded=try await c.upload(ref)
                    var styleImage: String?=nil
                    if stylePreset == .reference,let styleRef=styleReference {styleImage=try await c.upload(styleRef)}
                    g=ComfyClient.fluxGraph(prompt:stylePrompt,edge:min(edge,768),seed:UInt64.random(in:0...UInt64(Int64.max)),reference:uploaded,secondReference:styleImage)
                    g["13"]=["class_type":"SaveImage","inputs":["images":["12",0],"filename_prefix":"Hikmetgah-StyleTransfer"]]
                case .test: g=ComfyClient.testGraph
                case .image:
                    guard !checkpoint.isEmpty, !prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{throw ComfyFailure(message:"Modell und Prompt auswählen.")}
                    g=ComfyClient.sdGraph(checkpoint:checkpoint,prompt:prompt,negative:negative,steps:steps,edge:edge,seed:UInt64.random(in:0...UInt64(Int64.max)))
                case .workflow:
                    guard !graph.isEmpty else {throw ComfyFailure(message:"API-Workflow auswählen.")}; g=graph
                    if !textNode.isEmpty, var n=g[textNode] as? [String:Any],var inputs=n["inputs"] as? [String:Any]{inputs["text"]=prompt;n["inputs"]=inputs;g[textNode]=n}
                    if !imageNode.isEmpty,let ref=reference,var n=g[imageNode] as? [String:Any],var inputs=n["inputs"] as? [String:Any]{inputs["image"]=try await c.upload(ref);n["inputs"]=inputs;g[imageNode]=n}
                }
                if mode != .test {try await prepare()}
                try Task.checkCancellation();let id=try await c.submit(g);status="Lokal in Berechnung …"
                for _ in 0..<3600 {
                    try Task.checkCancellation()
                    guard lease?.isRunning == true else {throw ComfyFailure(message:"Die lokale Engine wurde beendet.")}
                    if let out=try await c.outputs(id){guard !out.isEmpty else{throw ComfyFailure(message:"Workflow beendet, aber keine Bild- oder Video-Ausgabe gefunden. SaveImage/SaveVideo verwenden.")};results=out;outputID=out[0].id;try await load(out[0],client:c);status="Fertig · \(out.count) Ausgabe(n)";return}
                    try await Task.sleep(for:.seconds(1))
                }
                throw ComfyFailure(message:"Zeitlimit erreicht. Engine stoppen, um laufende Berechnung abzubrechen.")
            } catch {if !Task.isCancelled {self.error=error.localizedDescription;status="Workflow fehlgeschlagen"}}
        }
    }
    func selectOutput() {guard let c=client,let out=results.first(where:{$0.id==outputID}),!busy else{return};busy=true;job=Task{@MainActor in defer{busy=false;job=nil};do{try await load(out,client:c)}catch{self.error=error.localizedDescription}} }
    private func clearPreview(){player.pause();player.replaceCurrentItem(with:nil);if let u=previewURL{try? FileManager.default.removeItem(at:u)};previewURL=nil}
    private func load(_ out:ComfyOutput,client:ComfyClient) async throws {
        let data=try await client.fetch(out);try Task.checkCancellation();clearPreview();image=nil;previewData=data
        if out.isVideo {
            let ext=(out.filename as NSString).pathExtension
            let u=FileManager.default.temporaryDirectory.appendingPathComponent("hikmetgah-comfy-\(UUID().uuidString).\(ext)");try data.write(to:u,options:.atomic);previewURL=u;player.replaceCurrentItem(with:AVPlayerItem(url:u))
        } else {guard let preview=NSImage(data:data) else{throw ComfyFailure(message:"Bild konnte nicht angezeigt werden.")};image=preview}
    }
    func save() {
        guard let data=previewData,let out=results.first(where:{$0.id==outputID}) else{return}
        let panel=NSSavePanel();panel.nameFieldStringValue=(out.filename as NSString).lastPathComponent;panel.canCreateDirectories=true
        if panel.runModal() == .OK,let u=panel.url {do{try data.write(to:u,options:.atomic)}catch{self.error=error.localizedDescription}}
    }
    isolated deinit {lease?.terminate(); if let url=previewURL{try? FileManager.default.removeItem(at:url)}}
}

struct ComfyStudio: View {
    @ObservedObject var studio: ComfyStudioModel
    let prepare: @MainActor () async throws -> Void
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Label("ComfyUI",systemImage:"point.3.connected.trianglepath.dotted").font(.system(size:26,weight:.semibold)).foregroundStyle(HikTheme.text)
                Text("Lokale Bild- und Video-Workflows · Offline · GGUF-Erweiterung").foregroundStyle(HikTheme.muted)
                HStack {
                    if !studio.ready {Button("Engine starten"){studio.start()}.disabled(studio.busy || !studio.installed).buttonStyle(ConsoleButtonStyle(accent:HikTheme.mint,solid:true))}
                    if studio.ready || studio.busy {Button(studio.busy ? "Abbrechen & Engine stoppen" : "Engine stoppen"){studio.stop()}.buttonStyle(ConsoleButtonStyle(accent:HikTheme.mint))}
                    if let u=studio.editor {Link("Node-Editor öffnen",destination:u).buttonStyle(.bordered)}
                    Spacer();Text(studio.status).font(.caption).foregroundStyle(studio.ready ? HikTheme.mint:HikTheme.muted)
                    if let started=studio.runStarted {
                        TimelineView(.periodic(from:.now,by:1)){_ in Label("Laufzeit: \(ImageRunTime.clock(ImageRunTime.seconds(since:started)))",systemImage:"stopwatch").font(.caption.monospacedDigit()).foregroundStyle(HikTheme.mint)}
                    } else if let elapsed=studio.lastRunSeconds {
                        Label("Gesamtdauer: \(ImageRunTime.finished(elapsed))",systemImage:"stopwatch").font(.caption.monospacedDigit()).foregroundStyle(HikTheme.mint)
                    }
                }
                if !studio.installed {Text("Die separate ComfyUI-Engine ist nicht installiert.").foregroundStyle(.orange)}
                if let error=studio.error{Text(error).foregroundStyle(.orange).textSelection(.enabled)}
                Picker("Workflow",selection:$studio.mode){ForEach(ComfyStudioModel.Mode.allCases){m in Text(m.rawValue).tag(m)}}.disabled(studio.busy).onChange(of:studio.mode){_,value in if (value == .multiReference || value == .styleTransfer) && studio.edge > 768 {studio.edge=512}}
                if studio.mode == .flux || studio.mode == .fluxEdit || studio.mode == .multiReference {
                    Label(studio.fluxReady ? "FLUX.2 Klein 4B Q4 · Modell bereit" : "FLUX.2 Klein Q4 · Modelle fehlen",systemImage:studio.fluxReady ? "checkmark.circle.fill" : "exclamationmark.triangle").foregroundStyle(studio.fluxReady ? HikTheme.mint : .orange)
                    Text("4 Schritte · Euler · CFG 1 · lokal auf Apple Silicon").font(.caption).foregroundStyle(HikTheme.muted)
                    if studio.mode == .fluxEdit { Button("Referenzbild auswählen …"){studio.chooseReference()};Text(studio.reference?.lastPathComponent ?? "Kein Bild ausgewählt").font(.caption) }
                    if studio.mode == .multiReference {
                        Text("Bild 1 = Ausgangsbild · Bild 2 = neues Objekt, Person oder Stil").font(.caption).foregroundStyle(HikTheme.muted)
                        HStack(alignment:.top,spacing:22) {
                            VStack(alignment:.leading,spacing:6) {
                                Button("Bild 1 auswählen …"){studio.chooseReference()}
                                Text(studio.reference?.lastPathComponent ?? "Kein Bild ausgewählt").font(.caption).lineLimit(1)
                                if let u=studio.reference,let image=NSImage(contentsOf:u){Image(nsImage:image).resizable().scaledToFit().frame(width:150,height:110).accessibilityLabel("Vorschau Bild 1")}
                            }
                            VStack(alignment:.leading,spacing:6) {
                                Button("Bild 2 auswählen …"){studio.chooseReference(second:true)}
                                Text(studio.secondReference?.lastPathComponent ?? "Kein Bild ausgewählt").font(.caption).lineLimit(1)
                                if let u=studio.secondReference,let image=NSImage(contentsOf:u){Image(nsImage:image).resizable().scaledToFit().frame(width:150,height:110).accessibilityLabel("Vorschau Bild 2")}
                            }
                        }
                        Text("Beispiel: Replace the chair in image 1 with the chair from image 2. Keep the rest of the room unchanged.").font(.caption).foregroundStyle(HikTheme.muted)
                        Text("Empfohlen: 512 × 512 bei zwei Referenzbildern und 16 GB RAM. Das Ergebnis behält das Seitenverhältnis von Bild 1.").font(.caption).foregroundStyle(HikTheme.muted)
                    }
                    TextField(studio.mode == .flux ? "Beschreibe dein Bild …" : (studio.mode == .multiReference ? "Was soll mit Bild 1 und Bild 2 passieren?" : "Was soll am Bild geändert werden?"),text:$studio.prompt,axis:.vertical).lineLimit(3...6)
                    Picker("Auflösung",selection:$studio.edge){Text("512 × 512").tag(512);Text("768 × 768").tag(768);if studio.mode != .multiReference {Text("1024 × 1024").tag(1024)}}
                }
                if studio.mode == .styleTransfer {
                    Label(studio.fluxReady ? "FLUX.2 Klein · Modell bereit" : "Modelle fehlen",systemImage:studio.fluxReady ? "checkmark.circle.fill" : "exclamationmark.triangle").foregroundStyle(studio.fluxReady ? HikTheme.mint : .orange)
                    Text("Ändert die Bildsprache, ohne absichtlich Motiv oder Bildaufbau auszutauschen.").font(.caption).foregroundStyle(HikTheme.muted)
                    HStack(alignment:.top,spacing:22){
                        VStack(alignment:.leading,spacing:6){Button("Ausgangsbild auswählen …"){studio.chooseReference()};Text(studio.reference?.lastPathComponent ?? "Kein Bild ausgewählt").font(.caption).lineLimit(1);if let u=studio.reference,let image=NSImage(contentsOf:u){Image(nsImage:image).resizable().scaledToFit().frame(width:150,height:110).accessibilityLabel("Vorschau Ausgangsbild")}}
                        if studio.stylePreset == .reference {VStack(alignment:.leading,spacing:6){Button("Stilbild auswählen …"){studio.chooseStyleReference()};Text(studio.styleReference?.lastPathComponent ?? "Kein Stilbild ausgewählt").font(.caption).lineLimit(1);if let u=studio.styleReference,let image=NSImage(contentsOf:u){Image(nsImage:image).resizable().scaledToFit().frame(width:150,height:110).accessibilityLabel("Vorschau Stilbild")}}}
                    }
                    Picker("Stil",selection:$studio.stylePreset){ForEach(ComfyStudioModel.StylePreset.allCases){Text($0.rawValue).tag($0)}}
                    TextField(studio.stylePreset == .custom ? "Beschreibe deinen Wunschstil …" : "Weitere Wünsche (optional) …",text:$studio.styleDetails,axis:.vertical).lineLimit(2...5)
                    Picker("Auflösung",selection:$studio.edge){Text("512 × 512").tag(512);Text("768 × 768").tag(768)}
                    Text("Das Seitenverhältnis des Ausgangsbildes bleibt erhalten. Bei einem Stilbild empfehlen sich 512 auf dem M4 mit 16 GB.").font(.caption).foregroundStyle(HikTheme.muted)
                }
                if studio.mode == .test {Text("Erstellt ein kleines Testbild ohne KI-Modell. Prüft die lokale Verbindung und den Bildexport.").font(.caption).foregroundStyle(HikTheme.muted)}
                if studio.mode == .image {
                    HStack {Picker("Checkpoint",selection:$studio.checkpoint){Text("Modell auswählen").tag("");ForEach(studio.checkpoints,id:\.self){Text($0).tag($0)}};Button("Aktualisieren"){Task{await studio.refresh()}};Button("Modellordner öffnen"){studio.openModels()}}
                    if studio.checkpoints.isEmpty{Text("SD/SDXL-Safetensors in ComfyUI/models/checkpoints ablegen. Die vorhandenen Hikmetgâh-MLX-Modelle sind nicht direkt kompatibel.").font(.caption).foregroundStyle(HikTheme.muted)}
                    TextField("Beschreibe dein Bild …",text:$studio.prompt,axis:.vertical).lineLimit(3...6)
                    TextField("Negativer Prompt",text:$studio.negative)
                    Stepper("Schritte: \(studio.steps)",value:$studio.steps,in:1...50)
                    Picker("Auflösung",selection:$studio.edge){Text("512 × 512").tag(512);Text("768 × 768").tag(768);Text("1024 × 1024").tag(1024)}
                }
                if studio.mode == .workflow {
                    Button("API-JSON importieren …"){studio.importGraph()};Text(studio.graphName.isEmpty ? "Kein Workflow ausgewählt" : studio.graphName).font(.caption)
                    Picker("Prompt-Node",selection:$studio.textNode){Text("Original unverändert").tag("");ForEach(studio.nodes,id:\.self){Text("Node \($0)").tag($0)}}
                    if !studio.textNode.isEmpty {TextField("Neuer Prompt",text:$studio.prompt,axis:.vertical).lineLimit(2...6)}
                    if !studio.imageNodes.isEmpty {Picker("Bild-Node",selection:$studio.imageNode){Text("Original unverändert").tag("");ForEach(studio.imageNodes,id:\.self){Text("LoadImage \($0)").tag($0)}};if !studio.imageNode.isEmpty{Button("Referenzbild auswählen …"){studio.chooseReference()};Text(studio.reference?.lastPathComponent ?? "Kein Bild ausgewählt").font(.caption)}}
                    Text("In ComfyUI einen lokalen Workflow mit SaveImage oder SaveVideo als API-JSON exportieren. Modelle müssen lokal vorhanden sein.").font(.caption).foregroundStyle(HikTheme.muted)
                }
                HStack{Button("Ausführen"){studio.run(prepare:prepare)}.buttonStyle(ConsoleButtonStyle(accent:HikTheme.mint,solid:true)).disabled(!studio.ready || studio.busy || ((studio.mode == .flux || studio.mode == .fluxEdit || studio.mode == .multiReference) && (!studio.fluxReady || studio.prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || ((studio.mode == .fluxEdit || studio.mode == .multiReference) && studio.reference == nil) || (studio.mode == .multiReference && studio.secondReference == nil))) || (studio.mode == .styleTransfer && (!studio.fluxReady || !studio.styleReady))) ;if studio.busy{ProgressView().controlSize(.small)}}
                if let started=studio.runStarted {
                    TimelineView(.periodic(from:.now,by:1)){_ in Label("Laufzeit: \(ImageRunTime.clock(ImageRunTime.seconds(since:started)))",systemImage:"stopwatch").font(.caption.monospacedDigit()).foregroundStyle(HikTheme.mint)}
                } else if let elapsed=studio.lastRunSeconds {
                    Label("Gesamtdauer: \(ImageRunTime.finished(elapsed))",systemImage:"stopwatch").font(.caption.monospacedDigit()).foregroundStyle(HikTheme.mint)
                }
                if !studio.results.isEmpty {
                    Picker("Ergebnis",selection:$studio.outputID){ForEach(studio.results){Text($0.filename).tag($0.id)}}.onChange(of:studio.outputID){_,_ in if !studio.busy {studio.selectOutput()}}.disabled(studio.busy)
                    if let image=studio.image{Image(nsImage:image).resizable().scaledToFit().frame(maxHeight:520)}
                    if studio.previewURL != nil {
                        NativeVideoPreview(player:studio.player).frame(minHeight:240,idealHeight:340,maxHeight:390).clipShape(RoundedRectangle(cornerRadius:10))
                        HStack { Button("Abspielen"){studio.player.seek(to:.zero);studio.player.play()};Button("Pause"){studio.player.pause()} }
                    }
                    Button("Ausgabe speichern …"){studio.save()}.disabled(studio.busy)
                }
            }.padding(24).frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}
