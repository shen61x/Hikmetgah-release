import SwiftUI
import AppKit
import CryptoKit
import UniformTypeIdentifiers

enum AudioModel: String, CaseIterable, Identifiable {
    case base, small, turbo, large
    var id: String { rawValue }
    var name: String {
        switch self {
        case .base: return "Whisper Base"
        case .small: return "Whisper Small"
        case .turbo: return "Whisper Large-v3 Turbo"
        case .large: return "Whisper Large-v3"
        }
    }
    var filename: String {
        switch self {
        case .base: return "ggml-base.bin"
        case .small: return "ggml-small.bin"
        case .turbo: return "ggml-large-v3-turbo.bin"
        case .large: return "ggml-large-v3.bin"
        }
    }
    var bytes: Int64 {
        switch self {
        case .base: return 147951465
        case .small: return 487601967
        case .turbo: return 1624555275
        case .large: return 3095033483
        }
    }
    var sha: String {
        switch self {
        case .base: return "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"
        case .small: return "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b"
        case .turbo: return "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69"
        case .large: return "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2"
        }
    }
    var detail: String {
        switch self {
        case .base: return T("Klein und schnell")
        case .small: return T("Gute Balance")
        case .turbo: return T("Hohe Qualität, schneller als Large-v3")
        case .large: return T("Hohe Genauigkeit, mehr Rechenaufwand")
        }
    }
    var sizeLabel: String {
        ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
    }
    var remote: URL {
        URL(string:"https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/" + filename)!
    }
}
private enum AudioAssets {
    static let root = ChatDisk.url.deletingLastPathComponent().appendingPathComponent("AudioModels",isDirectory:true)
    static func url(_ model: AudioModel) -> URL { root.appendingPathComponent(model.filename) }
    static func ready(_ model: AudioModel) -> Bool {
        guard let v = try? url(model).resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]) else { return false }
        return v.isRegularFile == true && v.isSymbolicLink != true && Int64(v.fileSize ?? 0) == model.bytes
    }
    static func present(_ model: AudioModel) -> Bool {
        FileManager.default.fileExists(atPath:url(model).path)
    }
    static var worker: URL? {
        guard let u = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("HikmetgahAudioWorker"),
              FileManager.default.isExecutableFile(atPath:u.path) else { return nil }
        return u
    }
    static func prepare(_ model: AudioModel, factor: Int64) throws {
        let fm = FileManager.default
        try fm.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        guard try root.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else { throw LocalError.file(T("Ungültiger Audiomodellordner.")) }
        if let free = try? root.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           free < model.bytes*factor + 100_000_000 {
            throw LocalError.file(T("Nicht genug freier Speicher für das Audiomodell."))
        }
        guard !present(model) else { throw LocalError.file(T("Eine vorhandene Audiomodelldatei wird nicht überschrieben.")) }
    }
    static func verify(_ url: URL, model: AudioModel) throws {
        guard let v=try? url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]),
              v.isRegularFile == true, v.isSymbolicLink != true, Int64(v.fileSize ?? 0) == model.bytes else {
            throw LocalError.file(T("Die Prüfsumme des Audiomodells ist ungültig."))
        }
        let f = try FileHandle(forReadingFrom:url)
        defer { try? f.close() }
        var hash = SHA256(), count: Int64 = 0
        while let bytes = try f.read(upToCount:1024*1024), !bytes.isEmpty {
            try Task.checkCancellation()
            hash.update(data:bytes); count += Int64(bytes.count)
        }
        guard count == model.bytes, hash.finalize().map({ String(format:"%02x",$0) }).joined() == model.sha else {
            throw LocalError.file(T("Die Prüfsumme des Audiomodells ist ungültig."))
        }
    }
    static func verifyAsync(_ url: URL, model: AudioModel) async throws {
        let check=Task.detached { try verify(url,model:model) }
        try await withTaskCancellationHandler { try await check.value } onCancel: { check.cancel() }
    }
}
@MainActor final class AudioStudioModel: ObservableObject {
    @Published var selected = false
    @Published var language = "auto"
    @Published private(set) var source: URL?
    @Published private(set) var transcript = ""
    @Published private(set) var subtitles = ""
    @Published private(set) var chosen = AudioModel(rawValue:UserDefaults.standard.string(forKey:"audio.model") ?? "") ?? .small
    @Published private(set) var installed = Set(AudioModel.allCases.filter { AudioAssets.ready($0) })
    @Published private(set) var downloadBytes: Int64?
    @Published private(set) var downloadRate: Double?
    var ready: Bool { installed.contains(chosen) && AudioAssets.ready(chosen) }
    var hasFile: Bool { AudioAssets.present(chosen) }
    func select(_ model: AudioModel) {
        guard !busy else { return }
        chosen = model
        UserDefaults.standard.set(model.rawValue,forKey:"audio.model")
        installed = Set(AudioModel.allCases.filter { AudioAssets.ready($0) })
        status = ""; error = nil; progress = nil; downloadBytes = nil; downloadRate = nil
    }
    @Published private(set) var busy = false
    @Published private(set) var progress: Double?
    @Published private(set) var status = ""
    @Published private(set) var error: String?
    private var task: Task<Void,Never>?
    private var lifetime: ServerLifetime?
    func chooseFile() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.audio,.movie,.mpeg4Movie]
        if panel.runModal() == .OK {
            source = panel.url; transcript = ""; subtitles = ""; error = nil; status = ""; progress = nil
        }
    }
    func download() {
        guard !busy, !ready else { return }
        let model = chosen
        busy = true; error = nil; progress = 0; status = T("Audiomodell wird geladen …")
        downloadBytes = 0; downloadRate = nil
        let start = Date()
        task = Task { [self] in
            defer { busy = false; task = nil }
            let temp = AudioAssets.root.appendingPathComponent(".download-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at:temp) }
            do {
                try AudioAssets.prepare(model,factor:2)
                let transfer = HubTransfer(target:temp) { [weak self] value in
                    Task { @MainActor in
                        guard let self, self.busy, self.chosen == model else { return }
                        self.progress = min(1,Double(value)/Double(model.bytes))
                        self.downloadBytes = min(model.bytes,value)
                        let seconds = Date().timeIntervalSince(start)
                        if seconds > 0.5 { self.downloadRate = Double(value)/seconds }
                    }
                }
                try await transfer.run(model.remote)
                status = T("Prüfsumme wird überprüft …")
                try await AudioAssets.verifyAsync(temp,model:model)
                try Task.checkCancellation()
                try FileManager.default.moveItem(at:temp,to:AudioAssets.url(model))
                installed.insert(model); progress = 1; status = T("Audiomodell bereit")
            } catch is CancellationError { status = T("Abgebrochen"); progress = nil }
            catch { self.error = error.localizedDescription; progress = nil; status = "" }
            downloadRate = nil; downloadBytes = nil
        }
    }
    func importModel() {
        guard !busy, !ready else { return }
        let model = chosen
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension:"bin") ?? .data]
        panel.message = T("Wähle die passende offizielle Whisper-Datei: %@",model.filename)
        guard panel.runModal() == .OK, let source = panel.url else { return }
        busy = true; error = nil; progress = nil; status = T("Prüfsumme wird überprüft …")
        task = Task { [self] in
            defer { busy = false; task = nil }
            let temp = AudioAssets.root.appendingPathComponent(".import-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at:temp) }
            do {
                try AudioAssets.prepare(model,factor:1)
                let copy=Task.detached {
                    try AudioAssets.verify(source,model:model)
                    try FileManager.default.copyItem(at:source,to:temp)
                    try AudioAssets.verify(temp,model:model)
                }
                try await withTaskCancellationHandler { try await copy.value } onCancel: { copy.cancel() }
                try Task.checkCancellation()
                try FileManager.default.moveItem(at:temp,to:AudioAssets.url(model))
                installed.insert(model); progress = 1; status = T("Audiomodell bereit")
            } catch is CancellationError { status = T("Abgebrochen"); progress = nil }
            catch { self.error = error.localizedDescription; status = ""; progress = nil }
        }
    }
    func removeModel() {
        guard !busy, hasFile else { return }
        let model = chosen
        let alert = NSAlert()
        alert.messageText = T("Audiomodell entfernen?")
        alert.informativeText = T("%@ wird in den Papierkorb verschoben. Andere Modelle und Transkripte bleiben erhalten.",model.name)
        alert.addButton(withTitle:T("Entfernen"))
        alert.addButton(withTitle:T("Abbrechen"))
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try FileManager.default.trashItem(at:AudioAssets.url(model),resultingItemURL:nil)
            installed.remove(model); progress = nil; status = ""; error = nil
        } catch { self.error = error.localizedDescription }
    }
    func transcribe(prepare: @escaping @MainActor () async throws -> Void) {
        guard !busy, ready, let source, let worker = AudioAssets.worker else {
            error = T("Die lokale Audio-Engine ist nicht verfügbar."); return
        }
        busy = true; error = nil; progress = nil; status = T("Audio wird vorbereitet …"); transcript = ""; subtitles = ""
        let chosenLanguage = language
        let model = chosen
        task = Task {
            defer { lifetime = nil; busy = false; task = nil }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Hikmetgah-audio-" + UUID().uuidString,isDirectory:true)
            do {
                try await prepare()
                try Task.checkCancellation()
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                defer { try? FileManager.default.removeItem(at:folder) }
                let process = try ServerLifetime(command:["--run",worker.path,source.path,AudioAssets.url(model).path,chosenLanguage,folder.path])
                lifetime = process
                while process.isRunning {
                    if Task.isCancelled {
                        process.terminate()
                        while process.isRunning { await Task.detached { try? await Task.sleep(nanoseconds:100_000_000) }.value }
                        throw CancellationError()
                    }
                    if let raw = try? String(contentsOf:folder.appendingPathComponent("progress"),encoding:.utf8) {
                        if let n = Double(raw) { progress = max(0,min(1,n/100)); status = T("Transkription läuft …") }
                        else if raw == "decode" { status = T("Audio wird vorbereitet …") }
                        else if raw == "load" { status = T("Audiomodell wird geladen …") }
                    }
                    try? await Task.sleep(nanoseconds:250_000_000)
                }
                try Task.checkCancellation()
                guard process.exitCode == 0 else {
                    throw LocalError.file((try? String(contentsOf:folder.appendingPathComponent("error.txt"),encoding:.utf8)) ?? T("Die Transkription konnte nicht abgeschlossen werden."))
                }
                transcript = try String(contentsOf:folder.appendingPathComponent("transcript.txt"),encoding:.utf8)
                subtitles = try String(contentsOf:folder.appendingPathComponent("transcript.srt"),encoding:.utf8)
                progress = 1; status = transcript.isEmpty ? T("Keine Sprache erkannt") : T("Transkription fertig")
            } catch is CancellationError { status = T("Abgebrochen"); progress = nil }
            catch { self.error = error.localizedDescription; status = ""; progress = nil }
        }
    }
    func cancel() { task?.cancel(); lifetime?.terminate() }
    func save(srt: Bool) {
        let content = srt ? subtitles : transcript
        guard !content.isEmpty else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (source?.deletingPathExtension().lastPathComponent ?? "Transkript") + (srt ? ".srt" : ".txt")
        panel.allowedContentTypes = [srt ? (UTType(filenameExtension:"srt") ?? .plainText) : .plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do { try content.write(to:url,atomically:true,encoding:.utf8) }
            catch { self.error = error.localizedDescription }
        }
    }
}
struct AudioStudio: View {
    @ObservedObject var studio: AudioStudioModel
    let prepare: @MainActor () async throws -> Void
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                Label(T("Audio transkribieren"),systemImage:"waveform").font(.system(size:26,weight:.semibold)).foregroundStyle(HikTheme.text)
                Text(T("Audio und Video lokal in Text umwandeln. Keine Datei verlässt deinen Mac.")).foregroundStyle(HikTheme.muted)
                VStack(alignment:.leading,spacing:10) {
                    Label(T("Audiomodell"),systemImage:"waveform.badge.magnifyingglass").foregroundStyle(HikTheme.cyan)
                    Picker(T("Audiomodell"),selection:Binding(get:{ studio.chosen },set:{ studio.select($0) })) {
                        ForEach(AudioModel.allCases) { model in
                            Text(model.name + " · " + model.sizeLabel + (studio.installed.contains(model) ? " ✓" : "")).tag(model)
                        }
                    }.pickerStyle(.menu).labelsHidden().disabled(studio.busy)
                    Text(studio.chosen.detail).font(.caption).foregroundStyle(HikTheme.muted)
                    HStack {
                        Label(studio.ready ? T("Audiomodell bereit") : T("Audiomodell fehlt"),systemImage:studio.ready ? "checkmark.circle.fill" : "arrow.down.circle")
                            .foregroundStyle(studio.ready ? HikTheme.cyan : HikTheme.muted)
                        Spacer()
                        if !studio.ready && !studio.hasFile {
                            Button(T("Modell herunterladen")) { studio.download() }.disabled(studio.busy)
                            Button(T("Datei importieren")) { studio.importModel() }.disabled(studio.busy)
                        }
                        if studio.hasFile {
                            Button(T("Entfernen")) { studio.removeModel() }.disabled(studio.busy)
                        }
                    }
                    if let bytes = studio.downloadBytes {
                        HStack {
                            Text(ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file) + " / " + studio.chosen.sizeLabel)
                            Spacer()
                            if let rate = studio.downloadRate {
                                Text(String(format:"%.1f MB/s",rate/1_000_000))
                            }
                        }.font(.caption.monospacedDigit()).foregroundStyle(HikTheme.muted)
                    }
                }.padding(16).restrainedGlass(HikTheme.cyan,radius:14)
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Button { studio.chooseFile() } label: { Label(T("Audio oder Video wählen"),systemImage:"folder") }.disabled(studio.busy)
                        if let source = studio.source { Text(source.lastPathComponent).lineLimit(1).truncationMode(.middle).foregroundStyle(HikTheme.text) }
                    }
                    Picker(T("Sprache"),selection:$studio.language) {
                        Text(T("Automatisch")).tag("auto")
                        Text("Deutsch").tag("de")
                        Text("Türkçe").tag("tr")
                        Text("English").tag("en")
                    }.pickerStyle(.menu).disabled(studio.busy)
                    HStack {
                        Button { studio.transcribe(prepare:prepare) } label: { Label(T("Transkribieren"),systemImage:"waveform") }
                            .buttonStyle(.borderedProminent).tint(HikTheme.cyan)
                            .disabled(studio.busy || !studio.ready || studio.source == nil)
                        if studio.busy { Button(T("Stopp")) { studio.cancel() } }
                    }
                    if studio.busy || !studio.status.isEmpty {
                        Text(studio.status).font(.caption).foregroundStyle(HikTheme.muted)
                        if let fraction = studio.progress {
                            ProgressView(value:fraction)
                            Text("\(Int(fraction*100)) %").font(.caption.monospacedDigit()).foregroundStyle(HikTheme.muted)
                        } else if studio.busy { ProgressView() }
                    }
                    if let error = studio.error { Text(error).foregroundStyle(.orange).textSelection(.enabled) }
                }.padding(16).restrainedGlass(HikTheme.cyan,radius:14)
                if !studio.transcript.isEmpty {
                    VStack(alignment:.leading,spacing:12) {
                        HStack {
                            Text(T("Transkript")).font(.headline)
                            Spacer()
                            Text(T("%@ Wörter",studio.transcript.split(whereSeparator: { $0.isWhitespace }).count.formatted())).font(.caption.monospacedDigit()).foregroundStyle(HikTheme.muted)
                        }
                        Text(studio.transcript).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                        HStack {
                            Button(T("Kopieren")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(studio.transcript,forType:.string) }
                            Button(T("TXT speichern")) { studio.save(srt:false) }
                            Button(T("SRT speichern")) { studio.save(srt:true) }
                        }
                    }.padding(16).restrainedGlass(HikTheme.cyan,radius:14)
                }
            }.padding(26).frame(maxWidth:900).frame(maxWidth:.infinity,alignment:.center)
        }
    }
}

