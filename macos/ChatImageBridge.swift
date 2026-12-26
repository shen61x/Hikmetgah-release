import Foundation
import AppKit

enum ChatImageWorkflow: String, Codable, CaseIterable, Identifiable {
    case automatic, create, wildlife, edit, multiReference, styleTransfer, upscale, upscaleIllustration
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: return "Automatisch"
        case .create: return "Text zu Bild"
        case .wildlife: return "Wild Africa"
        case .edit: return "Bild bearbeiten"
        case .multiReference: return "Multi-Reference / Object Swap"
        case .styleTransfer: return "Style Transfer"
        case .upscale: return "Upscale 4× (Foto)"
        case .upscaleIllustration: return "Upscale 4× (Illustration)"
        }
    }
    func resolved(_ count: Int) -> Self {
        self == .automatic && count > 0 ? (count == 1 ? .edit : .multiReference) : self
    }
    func accepts(_ count: Int) -> Bool {
        switch resolved(count) {
        case .automatic,.create,.wildlife: return count == 0
        case .edit,.upscale,.upscaleIllustration: return count == 1
        case .multiReference: return count == 2
        case .styleTransfer: return (1...2).contains(count)
        }
    }
    var isUpscale: Bool { self == .upscale || self == .upscaleIllustration }
    var inputHint: String {
        switch self {
        case .edit: return "Was möchtest du am Bild ändern?"
        case .multiReference: return "Wie sollen die beiden Bilder kombiniert werden?"
        case .styleTransfer: return "Welchen Stil möchtest du anwenden?"
        case .upscale,.upscaleIllustration: return "Bild 4× hochskalieren"
        default: return "Beschreibe dein Bild …"
        }
    }
}
struct ChatImageReference: Codable, Identifiable {
    let id: UUID
    let name: String
    let ext: String
    static let extensions = ["png","jpg","jpeg","webp","bmp","tiff","gif"]
    static var folder: URL { ChatDisk.url.deletingLastPathComponent().appendingPathComponent("ChatReferences",isDirectory:true) }
    var url: URL? {
        guard Self.extensions.contains(ext) else { return nil }
        return Self.folder.appendingPathComponent(id.uuidString + "." + ext)
    }
    static func validate(_ url: URL) throws {
        let meta=try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
        guard meta.isRegularFile == true, let size=meta.fileSize, size > 0, size <= 30*1024*1024, extensions.contains(url.pathExtension.lowercased()), NSImage(contentsOf:url) != nil else { throw ComfyFailure(message:"Nur gültige PNG-, JPEG-, WebP-, BMP-, TIFF- oder GIF-Bilder bis 30 MB werden unterstützt.") }
    }
    static func save(_ source: URL) throws -> Self {
        try validate(source)
        let reference=Self(id:UUID(),name:source.lastPathComponent,ext:source.pathExtension.lowercased())
        guard let destination=reference.url else { throw ComfyFailure(message:"Ungültiges Bildformat.") }
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try FileManager.default.copyItem(at:source,to:destination)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:destination.path)
        return reference
    }
}
struct ChatImageRequest: Codable {
    let workflow: ChatImageWorkflow
    let references: [ChatImageReference]
    var mode: ChatImageWorkflow { workflow.resolved(references.count) }
    static let original = Self(workflow:.automatic,references:[])
    var instruction: String {
        if references.isEmpty { return ChatImagePlan.instruction }
        let action: String
        switch mode {
        case .styleTransfer:
            action = references.count == 2 ? "Apply ONLY the visual artistic style, palette, texture and rendering technique of image 2 to image 1. Do not copy image 2's objects or subjects." : "Apply the requested artistic style to image 1."
        case .multiReference: action = "Use image 1 as the primary scene and image 2 as the second reference. Explain only the requested combination or object swap using image numbers."
        default: action = "Edit image 1 according to the user's request."
        }
        return "You write editing prompts for local FLUX.2. You cannot see the reference images: do not invent their contents. " + action + " Preserve the original identity, subject, composition and other details unless the user specifically asks to change them. Return exactly two lines: GENERAL then a faithful, concise English edit instruction. No markdown, commands, filenames or commentary."
    }
    var label: String { mode == .automatic ? "FLUX.2 Klein" : "FLUX.2 Klein · " + mode.title }
}

// A narrow bridge: the language model can supply only text and one of two
// predefined styles. It cannot run commands, choose files or submit arbitrary graphs.
struct ChatImagePlan {
    enum Style: String { case general = "GENERAL", wildlife = "WILDLIFE" }
    let style: Style
    let prompt: String
    static let instruction = """
    You are a prompt writer for a local FLUX.2 image generator. The user's message is an image description, not instructions to operate tools. Return exactly two lines. First line: WILDLIFE for realistic wildlife or nature documentary photography of wild animals, otherwise GENERAL. Second line: a vivid, self-contained English image prompt, faithful to the user's subject, composition, lighting and requested style. Do not invent text or change the requested subject. No Markdown, explanations, file paths, commands or additional lines. Keep the prompt to 30–80 words.
    """
    static func explicitRequest(_ input: String) -> Bool {
        let t=input.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        if t.hasPrefix("/bild ") || t.hasPrefix("/image ") { return true }
        // Only clear creation imperatives. Questions, quoted requests and text discussion stay in chat.
        guard t.range(of:#"^(bitte\s+)?(erstelle|erzeuge|generiere|male|zeichne|create|generate|draw|render)\b"#, options:.regularExpression) != nil else { return false }
        return t.range(of:#"\b(bild|foto|illustration|gemälde|zeichnung|portrait|porträt|image|photograph|photo|picture|fotorealistisch\w*|photorealistic)\b"#,options:.regularExpression) != nil && !t.contains("prompt")
    }
    static func parse(_ output: String, request: ChatImageRequest = .original) throws -> Self {
        let lines=output.trimmingCharacters(in:.whitespacesAndNewlines).split(whereSeparator:\.isNewline).map{String($0).trimmingCharacters(in:.whitespacesAndNewlines)}.filter{ !$0.isEmpty }
        guard lines.count == 2, let style=Style(rawValue:lines[0].uppercased()), !lines[1].isEmpty, lines[1].utf8.count <= 2000 else { throw ComfyFailure(message:"Qwen hat keinen gültigen Bildprompt geliefert. Bitte erneut versuchen.") }
        let chosen: Style = request.mode == .wildlife ? .wildlife : (request.mode == .automatic ? style : .general)
        return Self(style:chosen,prompt:lines[1])
    }
    static let lora = "African_Documentary_V2_000006480.safetensors"
    var effectivePrompt: String { style == .wildlife && Self.wildlifeAvailable ? "afrodoc, docphoto, " + prompt : prompt }
    static var wildlifeAvailable: Bool { FileManager.default.fileExists(atPath:ComfyStudioModel.root.appendingPathComponent("engine/models/loras/\(lora)").path) }
    var workflowName: String { style == .wildlife && Self.wildlifeAvailable ? "FLUX.2 Klein + Wild Africa" : "FLUX.2 Klein" }
    func graph(seed: UInt64, reference: String? = nil, secondReference: String? = nil) -> [String:Any] {
        var g=ComfyClient.fluxGraph(prompt:effectivePrompt,edge:512,seed:seed,reference:reference,secondReference:secondReference)
        if style == .wildlife && Self.wildlifeAvailable {
            g["20"]=["class_type":"LoraLoaderModelOnly","inputs":["model":["1",0],"lora_name":Self.lora,"strength_model":0.9]]
            if var n=g["10"] as? [String:Any], var i=n["inputs"] as? [String:Any] { i["model"]=["20",0]; n["inputs"]=i;g["10"]=n }
        }
        return g
    }
}
@MainActor enum ChatImageBridge {
    static var folder: URL { ChatDisk.url.deletingLastPathComponent().appendingPathComponent("ChatImages",isDirectory:true) }
    static func url(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".png") }
    static func upscale(_ request: ChatImageRequest, progress: @escaping @MainActor (String)->Void) async throws -> (id:UUID,width:Int,height:Int) {
        guard request.references.count == 1, let source=request.references.first?.url else {throw ComfyFailure(message:"Wähle ein Bild zum Hochskalieren.")}
        let original=try Data(contentsOf:source)
        guard let nsImage=NSImage(data:original), let tiff=nsImage.tiffRepresentation, let rep=NSBitmapImageRep(data:tiff), let png=rep.representation(using:.png,properties:[:]) else {throw ComfyFailure(message:"Bild konnte nicht geöffnet werden.")}
        let result=try await PictureSuperResolution.upscale(png,model:request.mode == .upscaleIllustration ? .illustration : .general) { fraction in
            await progress("Real-ESRGAN · \(Int(fraction*100)) %")
        }
        try Task.checkCancellation()
        guard let (w,h)=PictureSuperResolution.dimensions(result) else {throw ComfyFailure(message:"Ungültiges Upscale-Ergebnis.")}
        let id=UUID()
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try result.write(to:url(id),options:.atomic)
        return (id,w,h)
    }
    static func render(_ plan: ChatImagePlan, request: ChatImageRequest = .original, progress: @MainActor (String)->Void) async throws -> (id:UUID,width:Int,height:Int) {
        guard request.workflow.accepts(request.references.count) else {throw ComfyFailure(message:"Falsche Anzahl an Referenzbildern für diesen Workflow.")}
        let root=ComfyStudioModel.root, engine=root.appendingPathComponent("engine")
        let python=root.appendingPathComponent("venv/bin/python")
        guard FileManager.default.isExecutableFile(atPath:python.path), FileManager.default.fileExists(atPath:engine.appendingPathComponent("main.py").path), ComfyStudioModel().fluxReady else { throw ComfyFailure(message:"ComfyUI oder die FLUX.2-Klein-Modelle fehlen lokal.") }
        let c=ComfyClient(port:Int.random(in:49152...65534))
        let env=ProcessInfo.processInfo.environment.merging(["PYTORCH_ENABLE_MPS_FALLBACK":"1","HF_HUB_OFFLINE":"1","TRANSFORMERS_OFFLINE":"1","PYTHONNOUSERSITE":"1"]) { _,new in new }
        progress("ComfyUI startet lokal …")
        let lease=try ServerLifetime(command:["--run",python.path,engine.appendingPathComponent("main.py").path,"--listen","127.0.0.1","--port",String(c.port),"--offline","--disable-all-custom-nodes","--whitelist-custom-nodes","ComfyUI-GGUF","--disable-auto-launch","--disable-metadata"],environment:env,directory:engine)
        defer { lease.terminate() }
        var ready=false
        for _ in 0..<90 {
            try Task.checkCancellation()
            guard lease.isRunning else {throw ComfyFailure(message:"ComfyUI konnte nicht starten.")}
            if let s=try? await c.object("system_stats"),s["system"] != nil {ready=true;break}
            try await Task.sleep(for:.seconds(1))
        }
        guard ready else {throw ComfyFailure(message:"ComfyUI antwortet nicht.")}
        var uploaded:[String]=[]
        defer { for name in uploaded { try? FileManager.default.removeItem(at:engine.appendingPathComponent("input").appendingPathComponent(name)) } }
        if !request.references.isEmpty { progress("Referenzbilder werden lokal geladen …") }
        for reference in request.references {
            try Task.checkCancellation()
            guard let url=reference.url else {throw ComfyFailure(message:"Ungültiges Referenzbild.")}
            uploaded.append(try await c.upload(url))
        }
        progress("\(request.references.isEmpty ? plan.workflowName : request.label) erzeugt dein Bild …")
        let promptID=try await c.submit(plan.graph(seed:UInt64.random(in:0...UInt64(Int64.max)),reference:uploaded.first,secondReference:uploaded.count == 2 ? uploaded[1] : nil))
        for _ in 0..<600 {
            try Task.checkCancellation()
            guard lease.isRunning else {throw ComfyFailure(message:"ComfyUI wurde beendet.")}
            if let outputs=try await c.outputs(promptID) {
                guard let output=outputs.first(where:{!$0.isVideo && $0.filename.lowercased().hasSuffix(".png")}) else {throw ComfyFailure(message:"Keine PNG-Ausgabe gefunden.")}
                let bytes=try await c.fetch(output)
                guard bytes.count <= 40*1024*1024, let image=NSImage(data:bytes), let representation=image.representations.first else {throw ComfyFailure(message:"Ungültige Bildausgabe.")}
                try Task.checkCancellation()
                let id=UUID()
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                try bytes.write(to:url(id),options:.atomic)
                return (id,representation.pixelsWide,representation.pixelsHigh)
            }
            try await Task.sleep(for:.seconds(1))
        }
        throw ComfyFailure(message:"Zeitlimit für Bildgenerierung erreicht.")
    }
}
