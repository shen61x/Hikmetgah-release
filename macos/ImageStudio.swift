import SwiftUI
import AppKit
import CryptoKit
import UniformTypeIdentifiers
import ImageIO

private enum ImageStudioIssue: LocalizedError {
    case setup, space, asset, image
    var errorDescription: String? {
        switch self {
        case .setup: return T("Die lokale Bild-Engine ist nicht verfügbar.")
        case .space: return T("Für das Bildmodell ist nicht genug freier Speicher vorhanden.")
        case .asset: return T("Eine Modelldatei ist unvollständig. Setze den Download fort.")
        case .image: return T("Kein Bild erzeugt. Die Engine konnte die Anfrage nicht abschließen oder der Sicherheitsfilter hat das Bild nicht freigegeben.")
        }
    }
}

private enum ImageAssets {
    static let root = ChatDisk.url.deletingLastPathComponent().appendingPathComponent("ImageModels",isDirectory:true)
    private static let catalogURL = root.appendingPathComponent("PictureCatalog.json")
    static func folder(_ spec: PictureModel) -> URL { root.appendingPathComponent(spec.folderName,isDirectory:true) }
    static func savedCatalog() -> [PictureModel] {
        guard let data = try? Data(contentsOf:catalogURL), data.count < 2_000_000,
              let list = try? JSONDecoder().decode([PictureModel].self,from:data) else { return [] }
        return list.filter(\.valid)
    }
    static func saveCatalog(_ list: [PictureModel]) {
        try? FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        if let data = try? JSONEncoder().encode(list) { try? data.write(to:catalogURL,options:.atomic) }
    }
    static var engine: URL? {
        guard let u = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("HikmetgahImageEngine"),
              FileManager.default.isExecutableFile(atPath:u.path) else { return nil }
        return u
    }
    static func ready(_ spec: PictureModel) -> Bool {
        guard spec.valid else { return false }
        return spec.parts.allSatisfy { validSize(folder(spec).appendingPathComponent($0.path),$0.size) }
    }
    static func validSize(_ u: URL, _ bytes: Int64) -> Bool {
        guard let v = try? u.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]),
              v.isRegularFile == true, v.isSymbolicLink != true else { return false }
        return v.fileSize.map(Int64.init) == bytes
    }
    static func verify(_ url: URL, _ part: PictureAsset) throws {
        guard validSize(url,part.size) else { throw ImageStudioIssue.asset }
        if let sha = part.sha {
            let f = try FileHandle(forReadingFrom:url)
            defer { try? f.close() }
            var hash = SHA256()
            while let block = try f.read(upToCount:1024*1024), !block.isEmpty {
                try Task.checkCancellation()
                hash.update(data:block)
            }
            guard hash.finalize().map({ String(format:"%02x",$0) }).joined() == sha else { throw ImageStudioIssue.asset }
        }
    }
    static func install(_ spec: PictureModel, progress: @escaping @Sendable (Int64) -> Void) async throws {
        guard spec.valid, let repo = Hub.path(spec.repo) else { throw ImageStudioIssue.setup }
        let prefix: [String]
        if (spec.mlxBackend != nil) { prefix = [] }
        else if let parsed = Hub.path(spec.prefix) { prefix = parsed }
        else { throw ImageStudioIssue.setup }
        if ready(spec) { return }
        let model = folder(spec)
        let fm = FileManager.default
        let staging = root.appendingPathComponent(".partial-" + spec.folderName,isDirectory:true)
        let total = spec.bytes
        try fm.createDirectory(at:staging,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        var completed: Int64 = 0
        for part in spec.parts {
            try Task.checkCancellation()
            guard let pathParts = Hub.path(part.path) else { throw ImageStudioIssue.setup }
            let target = staging.appendingPathComponent(part.path)
            if let _ = try? verify(target,part) {
                completed += part.size
                progress(completed)
                continue
            }
            if fm.fileExists(atPath:target.path) { try fm.removeItem(at:target) }
            if let free = try? staging.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
               free < total - completed + 384_000_000 { throw ImageStudioIssue.space }
            try fm.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
            let offset = completed
            let url = Hub.adding(repo + ["resolve",spec.revision] + prefix + pathParts)
            let transfer = HubTransfer(target:target) { n in progress(offset + min(n,part.size)) }
            try await transfer.run(url)
            try verify(target,part)
            completed += part.size
            progress(completed)
        }
        try Task.checkCancellation()
        // Preserve an older/incomplete installation instead of overwriting it.
        if fm.fileExists(atPath:model.path) {
            let backup = root.appendingPathComponent(".previous-" + UUID().uuidString)
            try fm.moveItem(at:model,to:backup)
            do { try fm.moveItem(at:staging,to:model) }
            catch { try? fm.moveItem(at:backup,to:model); throw error }
        } else {
            try fm.moveItem(at:staging,to:model)
        }
    }
}

@MainActor final class ImageStudioModel: ObservableObject {
    @Published var selected = false
    @Published var prompt = ""
    @Published var steps = 20
    @Published private(set) var progress: Int64 = 0
    @Published private(set) var downloading = false
    @Published private(set) var generating = false
    @Published private(set) var preparingFlux = false
    @Published var fluxEdge = 512
    @Published private(set) var generationStarted: ContinuousClock.Instant?
    @Published private(set) var lastGenerationSeconds: Int?
    @Published private(set) var ready = false
    @Published private(set) var current = PictureCatalog.base
    @Published private(set) var models: [PictureModel] = []
    @Published var showModels = false
    @Published var removalCandidate: PictureModel?
    @Published private(set) var removing = false
    @Published private(set) var removalNotice: String?
    @Published private(set) var removalError: String?
    @Published var modelSearch = ""
    @Published private(set) var loadingCatalog = false
    @Published private(set) var catalogNotice: String?
    var visibleModels: [PictureModel] {
        let word = modelSearch.trimmingCharacters(in:.whitespacesAndNewlines)
        return word.isEmpty ? models : models.filter {
            $0.title.localizedCaseInsensitiveContains(word) || $0.repo.localizedCaseInsensitiveContains(word) || $0.resolution.contains(word)
        }
    }
    init() {
        var seen = Set<String>()
        models = (PictureCatalog.bundled + ImageAssets.savedCatalog()).filter { seen.insert($0.id).inserted }
        if let preferred = models.first(where:{ $0.id == UserDefaults.standard.string(forKey:"hikmetgah.imageModel") }) { current = preferred }
        ready = ImageAssets.ready(current) && (current.mlxBackend == nil || FluxRuntime.python != nil)
    }
    func select(_ model: PictureModel) {
        guard !downloading, !generating, !removing else { return }
        current = model
        UserDefaults.standard.set(model.id,forKey:"hikmetgah.imageModel")
        ready = ImageAssets.ready(model) && (model.mlxBackend == nil || FluxRuntime.python != nil)
        error = nil
    }
    func isAvailable(_ model: PictureModel) -> Bool { ImageAssets.ready(model) && (model.mlxBackend == nil || FluxRuntime.python != nil) }
    func canRemove(_ model: PictureModel) -> Bool { PictureModelFiles.canRemove(model,in:ImageAssets.root) }
    func remove(_ model: PictureModel) {
        guard !downloading, !generating, !removing, canRemove(model) else { return }
        removing = true
        removalNotice = nil
        removalError = nil
        Task {
            defer { self.removing = false }
            do {
                try await Task.detached(priority:.utility) { try PictureModelFiles.remove(model,in:ImageAssets.root) }.value
                if self.current.id == model.id { self.ready = false }
                self.removalNotice = T("%@ wurde endgültig entfernt.",model.title)
            } catch {
                self.removalError = error.localizedDescription
            }
        }
    }
    func refresh() async {
        guard !loadingCatalog else { return }
        loadingCatalog = true
        catalogNotice = nil
        defer { loadingCatalog = false }
        do {
            let published = try await PictureCatalog.network()
            var seen = Set<String>()
            // Keep downloaded versions installed; newer remote entries do not replace them.
            let keep = models.filter { ImageAssets.ready($0) || $0.id == current.id }
            let merged = (PictureCatalog.bundled + keep + published + models).filter { seen.insert($0.id).inserted }
            models = merged
            ImageAssets.saveCatalog(merged)
            if published.isEmpty { catalogNotice = T("Keine weiteren kompatiblen Modelle gefunden.") }
        } catch {
            if !Task.isCancelled { catalogNotice = T("Live-Katalog momentan nicht erreichbar. Die vorhandene Auswahl bleibt verfügbar.") }
        }
    }
    @Published private(set) var reference: PictureReference?
    @Published private(set) var result: NSImage?
    @Published private(set) var copied = false
    @Published private(set) var exportingPrint = false
    @Published private(set) var printProgress: Double = 0
    @Published private(set) var printUsesAI = false
    @Published var printMode: PrintMode = .general
    enum PrintMode: String, CaseIterable {
        case general, illustration, plain
        var model: PictureSuperResolution.Model? {
            switch self { case .general: return .general; case .illustration: return .illustration; case .plain: return nil }
        }
        var title: String {
            switch self { case .general: return T("Foto / allgemein"); case .illustration: return T("Illustration"); case .plain: return T("Aus") }
        }
    }
    private var printJob: Task<Void,Never>?
    var printAIAvailable: Bool { PictureSuperResolution.available() }
    func cancelPrint() { printJob?.cancel() }
    @Published var error: String?
    private var png: Data?
    private var job: Task<Void,Never>?
    private var engineLease: ServerLifetime?
    var engineAvailable: Bool { current.valid && ((current.mlxBackend != nil) || ImageAssets.engine != nil) }
    var selectedResolution: String {
        if current.mlxBackend == .flux, let reference { let size = reference.dimensions(edge:fluxEdge); return "\(size.0) × \(size.1)" }
        return (current.mlxBackend != nil) ? "\(fluxEdge) × \(fluxEdge)" : current.resolution
    }
    var supportsReference: Bool { current.mlxBackend == .flux }
    var canChooseReference: Bool { !generating && !downloading && !removing && models.contains { $0.mlxBackend == .flux && isAvailable($0) } }
    func chooseReference() {
        guard canChooseReference else { return }
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = [.png,.jpeg,.heic]
        dialog.allowsMultipleSelection = false
        dialog.canChooseDirectories = false
        dialog.begin { answer in
            Task { @MainActor in
                guard answer == .OK, let url = dialog.url, self.canChooseReference else { return }
                do {
                    let input = try PictureReference.load(url)
                    guard let model = self.models.first(where:{ $0.mlxBackend == .flux && self.isAvailable($0) }) else { return }
                    self.select(model)
                    self.reference = input
                    self.error = nil
                } catch { self.error = error.localizedDescription }
            }
        }
    }
    func clearReference() { if !generating { reference = nil } }
    var downloadSize: Int64 { current.bytes }
    var canGenerate: Bool { (reference == nil || supportsReference) && ready && engineAvailable && !generating && !downloading && !removing && !exportingPrint && !prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && prompt.utf8.count <= 2000 }
    func install() {
        guard engineAvailable, !ready, !downloading, !generating, !removing else { return }
        downloading = true
        progress = 0
        error = nil
        let spec = current
        job = Task { [self] in
            defer {
                self.downloading = false
                self.preparingFlux = false
                self.ready = self.isAvailable(spec)
            }
            do {
                if (spec.mlxBackend != nil), FluxRuntime.python == nil {
                    self.preparingFlux = true
                    try await FluxRuntime.prepare { self.engineLease = $0 }
                    self.preparingFlux = false
                }
                try await ImageAssets.install(spec) { bytes in
                    Task { @MainActor [weak self] in
                        guard let self, self.downloading else { return }
                        self.progress = max(self.progress,bytes)
                    }
                }
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
    func generate(prepare: @escaping @MainActor () async throws -> Void) {
        guard canGenerate else { return }
        let spec = current
        guard let engine = (spec.mlxBackend != nil) ? FluxRuntime.python : ImageAssets.engine else { return }
        let started = ContinuousClock.now
        generationStarted = started
        generating = true
        error = nil
        let text = prompt.trimmingCharacters(in:.whitespacesAndNewlines)
        let count = steps
        let edge = fluxEdge
        let reference = self.reference
        let seed = UInt32.random(in:0...UInt32.max)
        job = Task {
            defer {
                self.engineLease?.terminate()
                self.engineLease = nil
                self.generating = false
                self.generationStarted = nil
            }
            do {
                try await prepare()
                try Task.checkCancellation()
                let output = FileManager.default.temporaryDirectory.appendingPathComponent("Hikmetgah-Image-" + UUID().uuidString,isDirectory:true)
                try FileManager.default.createDirectory(at:output,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                defer { try? FileManager.default.removeItem(at:output) }
                let filename = (spec.mlxBackend != nil) ? "image.png" : "image.\(seed).final.png"
                let argv: [String]
                if let backend = spec.mlxBackend {
                    let referenceURL: URL?
                    if let reference, backend == .flux {
                        let url = output.appendingPathComponent("reference.png")
                        try reference.png.write(to:url,options:.atomic)
                        referenceURL = url
                    } else { referenceURL = nil }
                    argv = FluxRuntime.renderArguments(python:engine,backend:backend,model:ImageAssets.folder(spec),output:output.appendingPathComponent(filename),text:text,edge:edge,seed:seed,reference:referenceURL,dimensions:reference?.dimensions(edge:edge))
                } else {
                    argv = ["--run",engine.path,"--resource-path",ImageAssets.folder(spec).path,
                            "--compute-units","cpuAndGPU","--reduce-memory","--step-count",String(count),
                            "--seed",String(seed),"--scheduler","dpmpp","--output-path",output.path] + spec.commandFlags + ["--",text]
                }
                let run = try ServerLifetime(command:argv,environment:(spec.mlxBackend != nil) ? FluxRuntime.environment : nil)
                self.engineLease = run
                let deadline = ContinuousClock.now.advanced(by:.seconds(spec.xl || (spec.mlxBackend != nil) ? 900 : 360))
                while run.isRunning && ContinuousClock.now < deadline {
                    try await Task.sleep(for:.milliseconds(200))
                }
                try Task.checkCancellation()
                guard !run.isRunning,
                      let data = try? Data(contentsOf:output.appendingPathComponent(filename)),
                      data.count < 8_000_000, let image = NSImage(data:data), image.isValid else { throw ImageStudioIssue.image }
                self.copied = false
                self.lastGenerationSeconds = PictureRenderTime.seconds(since:started)
                self.result = image
                self.png = data
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
    func cancel() { engineLease?.terminate(); job?.cancel() }
    func copy() {
        guard let png, let result else { return }
        copied = ImageClipboard.write(png:png,image:result)
        if !copied { error = T("Das Bild konnte nicht kopiert werden.") }
    }
    func savePrint(_ format: PicturePrint.Format, ai: PictureSuperResolution.Model? = nil) {
        guard let png, !exportingPrint, !generating else { return }
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [format == .pdf ? .pdf : .png]
        dialog.nameFieldStringValue = format == .pdf ? "Hikmetgah-A4.pdf" : "Hikmetgah-A4-300dpi.png"
        dialog.begin { answer in
            Task { @MainActor in
                guard answer == .OK, let url = dialog.url, !self.exportingPrint, !self.generating else { return }
                self.exportingPrint = true
                self.printUsesAI = ai != nil
                self.printProgress = 0
                self.error = nil
                self.printJob = Task { @MainActor in
                    defer { self.exportingPrint = false; self.printJob = nil; self.printUsesAI = false }
                    let worker = Task.detached(priority:.utility) {
                        let input: Data
                        if let ai {
                            input = try await PictureSuperResolution.upscale(png,model:ai) { value in
                                await MainActor.run { self.printProgress = value }
                            }
                        } else { input = png }
                        try Task.checkCancellation()
                        let exported = try PicturePrint.export(png:input,format:format)
                        try Task.checkCancellation()
                        return exported
                    }
                    do {
                        let rendered = try await withTaskCancellationHandler(operation: { try await worker.value },onCancel:{ worker.cancel() })
                        try Task.checkCancellation()
                        try rendered.write(to:url,options:.atomic)
                    } catch is CancellationError {} catch { self.error = error.localizedDescription }
                }
            }
        }
    }
    func save() {
        guard let png else { return }
        let dialog = NSSavePanel()
        dialog.allowedContentTypes = [.png]
        dialog.nameFieldStringValue = "Hikmetgah.png"
        dialog.begin { answer in
            Task { @MainActor in
                guard answer == .OK, let url = dialog.url else { return }
                do { try png.write(to:url,options:.atomic) }
                catch { self.error = error.localizedDescription }
            }
        }
    }
}

struct ImageStudio: View {
    @ObservedObject var studio: ImageStudioModel
    let prepare: @MainActor () async throws -> Void
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                Image(systemName:"photo.on.rectangle.angled").font(.title2).foregroundStyle(HikTheme.mint)
                VStack(alignment:.leading,spacing:4) {
                    Text(T("Bilder")).font(.system(size:24,weight:.semibold))
                    Text(T("Lokal auf deinem Mac. Keine Bilder oder Prompts in der Cloud.")).font(.caption).foregroundStyle(HikTheme.muted)
                }
                Spacer()
                Menu {
                    ForEach(studio.models.filter { $0.id == studio.current.id || studio.isAvailable($0) }) { item in
                        Button { studio.select(item) } label: {
                            if item.id == studio.current.id { Label(item.title,systemImage:"checkmark") }
                            else { Text(item.title) }
                        }.disabled(studio.downloading || studio.generating || studio.removing)
                    }
                    Divider()
                    Button(T("Modelle entdecken"),systemImage:"square.stack.3d.up") { studio.showModels = true }
                } label: {
                    Label(studio.current.title,systemImage:"cpu")
                        .font(.system(size:12,weight:.medium)).lineLimit(1)
                }.menuStyle(.borderlessButton).fixedSize(horizontal:false,vertical:true)
                 .padding(.horizontal,10).padding(.vertical,6)
                 .background(HikTheme.ink.opacity(0.45),in:Capsule())
                 .overlay { Capsule().strokeBorder(HikTheme.edge).allowsHitTesting(false) }
                 .accessibilityLabel(T("Modell wählen") + ": " + studio.current.title)
                 .help(T("Modell wählen"))
                 .layoutPriority(1)
            }.padding(.horizontal,24).padding(.vertical,17)
            Rectangle().fill(HikTheme.edge).frame(height:1)
            ScrollView {
                VStack(spacing:18) {
                    if let image = studio.result {
                        Image(nsImage:image).resizable().scaledToFit().frame(maxWidth:512)
                            .clipShape(RoundedRectangle(cornerRadius:20))
                            .accessibilityLabel(T("Erzeugtes Bild"))
                        HStack(spacing:10) {
                            Button(T(studio.copied ? "Bild kopiert" : "Bild kopieren"),
                                   systemImage:studio.copied ? "checkmark" : "doc.on.doc") { studio.copy() }
                                .buttonStyle(ConsoleButtonStyle(accent:HikTheme.mint))
                            Button(T("PNG speichern"),systemImage:"square.and.arrow.down") { studio.save() }
                                .buttonStyle(ConsoleButtonStyle(accent:HikTheme.mint))
                            Spacer(minLength:0)
                            if let seconds = studio.lastGenerationSeconds {
                                Label(T("Dauer: %@",PictureRenderTime.display(seconds)),systemImage:"stopwatch")
                                    .font(.caption.monospacedDigit()).foregroundStyle(HikTheme.muted)
                            }
                        }.frame(maxWidth:512)
                        HStack(spacing:10) {
                            Menu {
                                Button(T("A4-PDF · 300 dpi speichern")) { studio.savePrint(.pdf,ai:studio.printMode.model) }
                                Button(T("A4-PNG · 300 dpi speichern")) { studio.savePrint(.png,ai:studio.printMode.model) }
                            } label: { Label(T("Druckexport · A4"),systemImage:"printer") }
                            .disabled(studio.exportingPrint || studio.generating || (studio.printMode.model != nil && !studio.printAIAvailable))
                            Picker(T("KI-Hochskalierung"),selection:$studio.printMode) {
                                ForEach(ImageStudioModel.PrintMode.allCases,id:\.self) { mode in
                                    Text(mode.title).tag(mode)
                                }
                            }.fixedSize().disabled(studio.exportingPrint)
                            if studio.exportingPrint {
                                if studio.printUsesAI {
                                    ProgressView(value:studio.printProgress).frame(width:90)
                                    Text("\(Int(studio.printProgress*100)) %").font(.caption.monospacedDigit())
                                } else { ProgressView().controlSize(.small) }
                                Button(T("Abbrechen")) { studio.cancelPrint() }
                            }
                            Spacer(minLength:0)
                            if !studio.printAIAvailable {
                                Text(T("KI nicht verfügbar")).font(.caption2).foregroundStyle(HikTheme.muted)
                            }
                        }.frame(maxWidth:512)
                    } else {
                        VStack(spacing:10) {
                            Image(systemName:"photo.badge.plus")
                                .font(.system(size:42,weight:.light)).foregroundStyle(HikTheme.mint)
                            Text(T(studio.reference == nil ? "Aus Text wird ein Bild" : "Aus deiner Vorlage wird eine Variante")).font(.system(size:21,weight:.medium))
                            Text(studio.current.title + " · " + studio.selectedResolution + ((studio.current.mlxBackend != nil) ? " · MLX" : " · Apple Core ML")).font(.caption).foregroundStyle(HikTheme.muted)
                        }.frame(maxWidth:.infinity,minHeight:140)
                         .padding(14).background(HikTheme.panel.opacity(0.7),in:RoundedRectangle(cornerRadius:19))
                    }
                    if !studio.engineAvailable {
                        Text(T("Die lokale Bild-Engine ist nicht verfügbar.")).foregroundStyle(.orange)
                    } else if studio.preparingFlux {
                        HStack { ProgressView().controlSize(.small); Text(T("Lokale MLX-Bild-Engine wird eingerichtet …")); Spacer() }
                    } else if studio.downloading {
                        PictureDownloadStatus(studio:studio)
                    } else if !studio.ready {
                        let size = ByteCountFormatter.string(fromByteCount:studio.downloadSize,countStyle:.file)
                        HStack(spacing:14) {
                            VStack(alignment:.leading,spacing:4) {
                                Text(T("Einmaliger Modelldownload · %@",size)).font(.callout.weight(.medium))
                                Link(T("Modell und Lizenz auf Hugging Face"),destination:studio.current.source).font(.caption)
                            }
                            Spacer()
                            Button(T("Bildmodell laden"),systemImage:"arrow.down.circle") { studio.install() }
                                .buttonStyle(ConsoleButtonStyle(accent:HikTheme.mint))
                        }
                    }
                    if let started = studio.generationStarted {
                        TimelineView(.periodic(from:Date.now,by:1)) { _ in
                            HStack {
                                ProgressView().controlSize(.small)
                                Text(T("Bild wird auf diesem Mac erzeugt …")).font(.callout)
                                Spacer()
                                Label(PictureRenderTime.display(PictureRenderTime.seconds(since:started)),systemImage:"stopwatch")
                                    .font(.callout.monospacedDigit()).foregroundStyle(HikTheme.mint)
                            }
                        }
                    }
                    if let error = studio.error {
                        Text(error).font(.caption).foregroundStyle(.orange).frame(maxWidth:.infinity,alignment:.leading)
                    }
                }.frame(maxWidth:640).padding(24).frame(maxWidth:.infinity)
            }
            VStack(alignment:.leading,spacing:9) {
                HStack(spacing:10) {
                    Button(T("Vorlage hinzufügen"),systemImage:"photo.badge.plus") { studio.chooseReference() }
                        .buttonStyle(ConsoleButtonStyle(accent:HikTheme.mint)).disabled(!studio.canChooseReference)
                    if let ref = studio.reference {
                        if let preview = NSImage(data:ref.png) { Image(nsImage:preview).resizable().scaledToFit().frame(width:42,height:42).clipShape(RoundedRectangle(cornerRadius:5)) }
                        Text(ref.name).font(.caption).lineLimit(1).truncationMode(.middle)
                        Button(T("Vorlage entfernen"),systemImage:"xmark.circle") { studio.clearReference() }.disabled(studio.generating)
                    } else { Text(T("Bildvorlagen mit FLUX.2 Klein 4B")).font(.caption2).foregroundStyle(HikTheme.muted) }
                    Spacer(minLength:0)
                }
                if studio.reference != nil, !studio.supportsReference { Text(T("Wähle FLUX für die Bildvorlage oder entferne sie.")).font(.caption).foregroundStyle(.orange) }
                TextField(T(studio.reference == nil ? "Beschreibe dein Bild …" : "Was soll an der Vorlage verändert werden?"),text:$studio.prompt,axis:.vertical).lineLimit(2...4)
                    .textFieldStyle(.plain).padding(10)
                    .background(HikTheme.ink.opacity(0.6),in:RoundedRectangle(cornerRadius:11))
                    .accessibilityLabel(T("Bildbeschreibung")) 
                    Text("\(studio.prompt.utf8.count) / 2000 B").font(.caption.monospacedDigit())
                        .foregroundStyle(studio.prompt.utf8.count > 2000 ? Color.orange : HikTheme.muted)
                HStack(spacing:10) {
                    if let backend = studio.current.mlxBackend {
                        Picker(T("Auflösung"),selection:$studio.fluxEdge) {
                            ForEach([512,768],id:\.self) { edge in Text(studio.reference != nil && studio.supportsReference ? "\(edge) px" : "\(edge) × \(edge)").tag(edge) }
                        }.fixedSize().disabled(studio.generating)
                        Text("\(backend.steps) " + T("Schritte") + " · " + backend.label).font(.caption2).foregroundStyle(HikTheme.muted)
                    } else {
                        Picker(T("Schritte"),selection:$studio.steps) {
                            ForEach([12,20,30],id:\.self) { Text(String($0)).tag($0) }
                        }.fixedSize().disabled(studio.generating)
                    }
                    Spacer()
                    if studio.downloading || studio.generating {
                        Button(T("Abbrechen")) { studio.cancel() }
                    } else {
                        Button(T(studio.reference == nil ? "Bild erzeugen" : "Variante erzeugen"),systemImage:"sparkles") { studio.generate(prepare:prepare) }
                            .buttonStyle(ConsoleButtonStyle(accent:HikTheme.mint)).disabled(!studio.canGenerate)
                    }
                }
                Text(T("Kurze englische Beschreibungen funktionieren am besten. Während der Erzeugung wird der Textserver gestoppt."))
                    .font(.caption2).foregroundStyle(HikTheme.muted)
            }.padding(.horizontal,24).padding(.vertical,14)
            .background(HikTheme.panel.opacity(0.62))
        }.foregroundStyle(HikTheme.text).frame(maxWidth:.infinity,maxHeight:.infinity)
            .sheet(isPresented:$studio.showModels) { PictureModelBrowser(studio:studio) }
    }
}

private struct PictureModelBrowser: View {
    @ObservedObject var studio: ImageStudioModel
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text(T("Bildmodelle")).font(.system(size:25,weight:.semibold))
                    Text(T("Kompatible Bildmodelle auf Hugging Face · Core ML und MLX")).font(.caption).foregroundStyle(HikTheme.muted)
                }
                Spacer()
                Button(T("Fertig")) { studio.showModels = false }.keyboardShortcut(.cancelAction)
            }
            HStack {
                TextField(T("Bildmodelle suchen …"),text:$studio.modelSearch).textFieldStyle(.roundedBorder)
                Button(T("Katalog aktualisieren"),systemImage:"arrow.clockwise") { Task { await studio.refresh() } }
                    .disabled(studio.loadingCatalog)
                if studio.loadingCatalog { ProgressView().controlSize(.small) }
            }
            if let note = studio.catalogNotice { Text(note).font(.caption).foregroundStyle(HikTheme.muted) }
            ScrollView {
                VStack(spacing:8) {
                    ForEach(studio.visibleModels) { model in
                        HStack(alignment:.center,spacing:12) {
                            VStack(alignment:.leading,spacing:4) {
                                Text(model.title).font(.headline)
                                Text(((model.mlxBackend != nil) ? "512 / 768 px · MLX" : model.resolution) + " · " + ByteCountFormatter.string(fromByteCount:model.bytes,countStyle:.file))
                                    .font(.caption).foregroundStyle(HikTheme.muted)
                                Link(T("Quelle: Hugging Face"),destination:model.source).font(.caption2)
                                if model.xl { Text(T("Höherer Speicherbedarf · auf diesem Mac nicht getestet")).font(.caption2).foregroundStyle(.orange) }
                            }
                            Spacer(minLength:5)
                            if studio.isAvailable(model) {
                                Label(T("Bereits vorhanden"),systemImage:"checkmark.circle").font(.caption2).foregroundStyle(HikTheme.mint)
                                Button(T(model.id == studio.current.id ? "Ausgewählt" : "Verwenden")) {
                                    studio.select(model); studio.showModels = false
                                }.disabled(studio.downloading || studio.generating || studio.removing)
                            } else {
                                Button(T("Auswählen")) { studio.select(model); studio.showModels = false }
                                    .disabled(studio.downloading || studio.generating || studio.removing)
                                Button(T("Laden"),systemImage:"arrow.down.circle") {
                                    studio.select(model); studio.showModels = false; studio.install()
                                }.buttonStyle(ConsoleButtonStyle(accent:HikTheme.mint))
                                 .disabled(studio.downloading || studio.generating || studio.removing)
                            }
                            if studio.canRemove(model) {
                                Button { studio.removalCandidate = model } label: { Image(systemName:"trash") }
                                    .buttonStyle(.borderless)
                                    .help(T("Bildmodell entfernen"))
                                    .accessibilityLabel(T("Bildmodell entfernen") + ": " + model.title)
                                    .disabled(studio.downloading || studio.generating || studio.removing)
                            }
                        }.padding(12)
                         .background(HikTheme.panel.opacity(0.7),in:RoundedRectangle(cornerRadius:12))
                    }
                }
            }
            if studio.removing { ProgressView(T("Bildmodell wird entfernt …")).controlSize(.small) }
            if let message = studio.removalNotice { Label(message,systemImage:"checkmark.circle").font(.caption).foregroundStyle(HikTheme.mint) }
            if let error = studio.removalError { Label(error,systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
            if studio.preparingFlux { Text(T("Lokale MLX-Bild-Engine wird eingerichtet …")).font(.caption) }
            else if studio.downloading { PictureDownloadStatus(studio:studio) }
            Text(T("Die Auflösung hängt vom Modell ab. Es wird nur geladen, was du auswählst und ausdrücklich herunterlädst."))
                .font(.caption).foregroundStyle(HikTheme.muted)
        }.padding(22).frame(minWidth:600,idealWidth:660,minHeight:380,idealHeight:470)
         .background { NeuralBackdrop(tint:HikTheme.mint,reading:true,desktopGlass:false).ignoresSafeArea() }
         .foregroundStyle(HikTheme.text)
         .alert(T("Bildmodell entfernen?"),
                isPresented:Binding(get:{ studio.removalCandidate != nil },set:{ if !$0 { studio.removalCandidate = nil } }),
                presenting:studio.removalCandidate) { model in
             Button(T("Endgültig löschen"),role:.destructive) { studio.remove(model) }
             Button(T("Abbrechen"),role:.cancel) {}
         } message: { model in
             Text(T("„%@“ wird direkt gelöscht, ohne Papierkorb. Deine Bilder bleiben erhalten.",model.title))
         }
    }
}

private struct PictureDownloadStatus: View {
    @ObservedObject var studio: ImageStudioModel
    @Environment(\.locale) private var locale
    private func gigabytes(_ n: Int64) -> String {
        (Double(n)/1_000_000_000).formatted(.number.precision(.fractionLength(2)).locale(locale))
    }
    var body: some View {
        let total = max(1,studio.downloadSize)
        let received = min(total,max(0,studio.progress))
        let percent = received == total ? 100 : Int(Double(received)/Double(total)*100)
        ProgressView(value:Double(received),total:Double(total)) {
            Text(studio.current.title).font(.callout.weight(.medium))
        } currentValueLabel: {
            Text(T("%@ von %@ GB · %@ %%",gigabytes(received),gigabytes(total),String(percent)))
                .font(.caption.monospacedDigit())
        }
        if received == total {
            Text(T("Dateien werden geprüft …")).font(.caption).foregroundStyle(HikTheme.muted)
        }
    }
}

private enum PictureRenderTime {
    static func seconds(since start: ContinuousClock.Instant) -> Int {
        max(0,Int(start.duration(to:.now).components.seconds))
    }
    static func display(_ seconds: Int) -> String {
        String(format:"%d:%02d",seconds/60,seconds%60)
    }
}
