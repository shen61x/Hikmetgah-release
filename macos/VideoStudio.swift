import SwiftUI
import AppKit
import QuartzCore
import AVFoundation
import UniformTypeIdentifiers

@MainActor final class VideoStudioModel: ObservableObject {
    @Published var selected = false
    @Published private(set) var input: VideoClip.Input?
    let player = AVPlayer()
    @Published private(set) var position = 0.0
    @Published private(set) var playing = false
    @Published private(set) var start = 0.0
    @Published private(set) var end = 0.0
    @Published private(set) var busy = false
    @Published private(set) var exporting = false
    @Published private(set) var progress = 0.0
    @Published private(set) var status = ""
    @Published private(set) var error: String?
    enum Activity { case generator, editor }
    @Published private(set) var activity: Activity = .editor
    @Published private(set) var isGenerated = false
    @Published var prompt = ""
    @Published var quality: VideoGeneration.Quality = .guided
    @Published private(set) var reference: PictureReference?
    @Published private(set) var modelReady = VideoGeneration.complete(VideoGeneration.root)
    @Published private(set) var modelDownloading = false
    @Published private(set) var bytesDownloaded: Int64 = 0
    @Published private(set) var downloadRate: Double = 0
    @Published private(set) var generating = false
    @Published private(set) var generationSeconds = 0
    @Published private(set) var samplingStep: Int?
    @Published private(set) var samplingTotal: Int?
    private var generationFolder: URL?
    var videoEngineAvailable: Bool { VideoGeneration.engine != nil }
    var videoModelPresent: Bool { FileManager.default.fileExists(atPath:VideoGeneration.root.path) }
    var canGenerate: Bool { !busy && modelReady && videoEngineAvailable && !prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && prompt.utf8.count<=2000 }
    func chooseReference() {
        guard !busy else {return}
        let panel=NSOpenPanel();panel.allowedContentTypes=[.png,.jpeg,.heic];panel.canChooseDirectories=false;panel.allowsMultipleSelection=false
        panel.begin { response in
            guard response == .OK,let url=panel.url else{return}
            Task { @MainActor in
                do { self.activity = .generator;self.reference=try PictureReference.load(url);self.error=nil;self.status="" }
                catch {self.error=error.localizedDescription}
            }
        }
    }
    func clearReference(){if !busy{reference=nil}}
    func importModelFolder() {
        guard !busy,!videoModelPresent else{return}
        let panel=NSOpenPanel();panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.allowsMultipleSelection=false
        panel.message=T("Wähle den Ordner mit den drei Wan2.1-Modelldateien.")
        panel.begin{ response in
            guard response == .OK,let url=panel.url else{return}
            Task{@MainActor in self.installModel(from:url)}
        }
    }
    func installModel(from source:URL?=nil) {
        guard !busy,!videoModelPresent,videoEngineAvailable else{return}
        activity = .generator;busy=true;modelDownloading=true;bytesDownloaded=0;downloadRate=0;error=nil
        status=T(source == nil ? "Videomodell wird geladen …" : "Prüfsumme wird überprüft …")
        task=Task{@MainActor in
            defer{self.busy=false;self.modelDownloading=false;self.task=nil}
            let fm=FileManager.default
            let parent=VideoGeneration.root.deletingLastPathComponent()
            let stage=parent.appendingPathComponent(".download-"+UUID().uuidString,isDirectory:true)
            defer{try? fm.removeItem(at:stage)}
            do {
                try fm.createDirectory(at:parent,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                guard try parent.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink != true else {throw LocalError.persistence}
                if let free=try? parent.resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
                   free<VideoGeneration.total+4_000_000_000 {throw LocalError.file(T("Nicht genug freier Speicher für das Videomodell."))}
                try fm.createDirectory(at:stage,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                let began=Date();var completed:Int64=0
                for weight in VideoGeneration.weights {
                    try Task.checkCancellation()
                    let path=stage.appendingPathComponent(weight.name)
                    if let source {
                        self.status=T("Prüfsumme wird überprüft …")
                        let origin=source.appendingPathComponent(weight.name)
                        let copy=Task.detached(priority:.utility){try VideoGeneration.verify(origin,weight:weight);try FileManager.default.copyItem(at:origin,to:path);try VideoGeneration.verify(path,weight:weight)}
                        try await withTaskCancellationHandler(operation:{try await copy.value},onCancel:{copy.cancel()})
                    } else {
                        self.status=T("Videomodell wird geladen …")
                        let offset=completed
                        let transfer=HubTransfer(target:path){ current in
                            Task{@MainActor in
                                guard self.modelDownloading else{return}
                                self.bytesDownloaded=max(self.bytesDownloaded,offset+min(weight.bytes,current))
                                self.downloadRate=Double(self.bytesDownloaded)/max(0.5,Date().timeIntervalSince(began))
                            }
                        }
                        try await transfer.run(weight.url)
                        self.status=T("Prüfsumme wird überprüft …")
                        try await VideoGeneration.verifyAsync(path,weight:weight)
                    }
                    completed+=weight.bytes;self.bytesDownloaded=completed
                }
                try Task.checkCancellation();try VideoGeneration.commit(stage,to:VideoGeneration.root)
                self.modelReady=VideoGeneration.complete(VideoGeneration.root);self.status=T("Videomodell bereit")
            } catch is CancellationError {self.status=T("Abgebrochen")}
            catch {if Task.isCancelled{self.status=T("Abgebrochen")}else{self.error=error.localizedDescription;self.status=""}}
        }
    }
    func removeVideoModel() {
        guard !busy,modelReady else{return}
        activity = .generator
        let dialog=NSAlert();dialog.messageText=T("Videomodell entfernen?")
        dialog.informativeText=T("Die drei Videomodell-Dateien kommen in den Papierkorb. Deine Videos bleiben erhalten.")
        dialog.addButton(withTitle:T("Entfernen"));dialog.addButton(withTitle:T("Abbrechen"))
        guard dialog.runModal() == .alertFirstButtonReturn else{return}
        do {
            let expected=Set(VideoGeneration.weights.map(\.name)+[VideoGeneration.markerName])
            let actual=Set(try FileManager.default.contentsOfDirectory(atPath:VideoGeneration.root.path))
            guard VideoGeneration.complete(VideoGeneration.root),actual == expected else{throw LocalError.file(T("Der Modellordner enthält weitere Dateien und wird nicht automatisch entfernt."))}
            try FileManager.default.trashItem(at:VideoGeneration.root,resultingItemURL:nil);modelReady=false;status=""
        }
        catch{self.error=error.localizedDescription}
    }
    @Published var zoomSeconds = 5
    @Published private(set) var remaining:Int?
    func makeZoom() {
        guard !busy,let ref=reference else {return}
        let seconds=zoomSeconds
        busy=true;activity = .generator;pause();error=nil;status="Foto-Zoom wird erstellt …"
        task=Task { @MainActor in
            let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            var retained=false
            defer {busy=false;task=nil;if !retained {try? FileManager.default.removeItem(at:folder)}}
            do {
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                let output=folder.appendingPathComponent("Foto-Zoom.mp4")
                try await VideoGeneration.zoom(ref.png,seconds:seconds,to:output)
                let ready=try await VideoClip.load(output)
                try Task.checkCancellation()
                player.replaceCurrentItem(with:AVPlayerItem(asset:ready.asset))
                if let prior=generationFolder {try? FileManager.default.removeItem(at:prior)}
                generationFolder=folder;retained=true
                input=ready;isGenerated=true;position=0;resetRange();status="Foto-Zoom fertig · MP4 unten speichern"
            } catch is CancellationError { status=T("Abgebrochen") }
            catch { status="";self.error=error.localizedDescription }
        }
    }
    func generate(prepare:@escaping @MainActor () async throws->Void) {
        guard canGenerate,let engine=VideoGeneration.engine else{return}
        let prompt=self.prompt,quality=self.quality
        activity = .generator;pause();busy=true;generating=true;generationSeconds=0;samplingStep=nil;samplingTotal=nil;error=nil;status=T("Video-KI wird gestartet …")
        task=Task{@MainActor in
            defer{self.busy=false;self.generating=false;self.task=nil}
            let fm=FileManager.default
            let folder=fm.temporaryDirectory.appendingPathComponent("hikmetgah-video-gen-"+UUID().uuidString,isDirectory:true)
            var retained=false
            var phase=VideoGeneration.Phase.preparation
            var exitCode:Int32?
            let log=folder.appendingPathComponent("engine.log")
            defer{if !retained{try? fm.removeItem(at:folder)}}
            do {
                try await prepare()
                try Task.checkCancellation()
                phase = .verification
                guard VideoGeneration.complete(VideoGeneration.root) else{throw LocalError.file(T("Die Videomodell-Prüfsumme ist ungültig."))}
                for weight in VideoGeneration.weights {
                    self.status=T("Prüfsumme wird überprüft …")
                    try await VideoGeneration.verifyAsync(VideoGeneration.root.appendingPathComponent(weight.name),weight:weight)
                }
                try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                try Data(prompt.utf8).write(to:folder.appendingPathComponent("prompt.txt"),options:.atomic)
                phase = .launch
                guard fm.createFile(atPath:log.path,contents:nil,attributes:[.posixPermissions:0o600]) else{throw LocalError.persistence}
                let writer=try FileHandle(forWritingTo:log);defer{try? writer.close()}
                let args=VideoGeneration.arguments(engine:engine,models:VideoGeneration.root,folder:folder,quality:quality,reference:false)
                // No network access for the local generation process, including prompts/images.
                let cmd=["/usr/bin/sandbox-exec","-p","(version 1)(allow default)(deny network*)"]+args
                let lease=try ServerLifetime(command:["--run"]+cmd,directory:folder,output:writer)
                defer{lease.terminate()}
                phase = .engine
                var baseline:(Int,Int)?;self.remaining=nil
                let began=Date();self.status=T("Video wird lokal erzeugt …")
                while lease.isRunning {
                    if Task.isCancelled {
                        lease.terminate()
                        let reap = Task.detached { while lease.isRunning {try? await Task.sleep(for:.milliseconds(150))} }
                        await reap.value
                        throw CancellationError()
                    }
                    self.generationSeconds=Int(Date().timeIntervalSince(began))
                    if self.generationSeconds >= (quality == .guided ? 600 : 900) || ProcessInfo.processInfo.thermalState == .critical {
                        phase = ProcessInfo.processInfo.thermalState == .critical ? .thermal : .timeout
                        lease.terminate()
                        let reap=Task.detached {while lease.isRunning {try? await Task.sleep(for:.milliseconds(150))}}
                        await reap.value
                        throw LocalError.file(T("Die Video-KI wurde wegen Zeitlimit oder kritischer Temperatur beendet."))
                    }
                    // Distinguish real sampling progress from total runtime: model loading and decode have no percentage.
                    let report=VideoGeneration.logTail(log)
                    if !report.isEmpty {
                        if report.contains("sample completed in ") {
                            self.status=T("Videoframes werden dekodiert …")
                            self.samplingStep=nil;self.samplingTotal=nil
                        } else if report.contains("sampling started:") {
                            self.status=T("Video wird lokal erzeugt …")
                            let expected=quality.values.3
                            if let start=report.range(of:"sampling started:",options:.backwards) {
                                let segment=String(report[start.lowerBound...])
                                if let regex=try? NSRegularExpression(pattern:"([0-9]+)/"+String(expected)+" -[^\\r\\n]*(?:s/it|it/s)"),
                                   let match=regex.matches(in:segment,range:NSRange(segment.startIndex...,in:segment)).last,
                                   let field=Range(match.range(at:1),in:segment),
                                   let done=Int(segment[field]),done>=0,done<=expected {
                                    self.samplingStep=done;self.samplingTotal=expected
                                    if let (first,at)=baseline,done>first {
                                        self.remaining=(self.generationSeconds-at)*(expected-done)/(done-first)
                                    } else if baseline == nil && done>0 { baseline=(done,self.generationSeconds) }
                                }
                            }
                        } else {self.status=T("Videomodell und Text werden vorbereitet …")}
                    }
                    try? await Task.sleep(for:.seconds(1))
                }
                try Task.checkCancellation()
                exitCode=lease.exitCode
                guard exitCode==0 else{throw LocalError.file(T("Die lokale Video-KI konnte kein Video erzeugen."))}
                phase = .frames
                let frameFiles=try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil).filter{$0.lastPathComponent.range(of:"^frame_[0-9]{3}\\.png$",options:.regularExpression) != nil}
                guard frameFiles.count==quality.values.2 else{throw LocalError.file(T("Die erzeugten Videoframes konnten nicht überprüft werden."))}
                phase = .encoding
                self.status=T("Videoframes werden als MP4 kodiert …")
                let output=folder.appendingPathComponent("generiert.mp4")
                try await VideoGeneration.encodeFrames(folder,quality:quality,to:output)
                phase = .output
                let ready=try await VideoClip.load(output)
                try Task.checkCancellation()
                self.player.replaceCurrentItem(with:AVPlayerItem(asset:ready.asset))
                if let prior=self.generationFolder {try? fm.removeItem(at:prior)}
                self.generationFolder=folder;retained=true
                self.input=ready;self.isGenerated=true;self.position=0;self.resetRange();self.status=T("Video erzeugt")
                // Prompt, input image, log and intermediate frames are not retained.
                for file in try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) where file != output {try? fm.removeItem(at:file)}
            }catch is CancellationError{self.status=T("Abgebrochen")}
            catch {
                if Task.isCancelled {self.status=T("Abgebrochen")}
                else {
                    self.error=VideoGeneration.diagnostic(phase:phase,quality:quality,reference:false,exit:exitCode,report:VideoGeneration.logTail(log))
                    self.status=""
                    // Persist only the bounded generic diagnostic, never raw log, prompt, or image.
                    UserDefaults.standard.set(self.error,forKey:"video.lastDiagnostic")
                }
            }
        }
    }
    private var task: Task<Void,Never>?
    private var timer: Any?
    private var endObserver: NSObjectProtocol?
    private var restarting: UUID?
    var duration: Double { input?.seconds ?? 0 }
    var clipDuration: Double { max(0,end-start) }
    init() {
        timer = player.addPeriodicTimeObserver(forInterval:CMTime(value:1,timescale:10),queue:.main) { [weak self] time in
            Task { @MainActor in
                guard let self, time.seconds.isFinite else { return }
                if self.restarting == nil {
                    self.position = max(0,min(self.duration,time.seconds))
                    self.playing = self.player.rate != 0
                }
            }
        }
        endObserver=NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:nil,queue:.main){[weak self] notification in
            Task { @MainActor in
                guard let self,self.restarting == nil,let item=notification.object as? AVPlayerItem,item === self.player.currentItem else{return}
                self.player.pause();self.playing=false;self.position=self.duration
            }
        }
    }
    deinit {
        if let timer { player.removeTimeObserver(timer) }
        if let endObserver {NotificationCenter.default.removeObserver(endObserver)}
    }
    func pause() { restarting=nil;player.pause(); playing = false }
    func playPause() {
        guard input != nil,!busy else { return }
        if player.rate != 0 || playing { pause();return }
        if position >= duration-0.03 || player.currentTime().seconds >= duration-0.03 {
            position=0;let item=player.currentItem;playing=true
            let request=UUID();restarting=request
            player.seek(to:.zero,toleranceBefore:.zero,toleranceAfter:.zero) { [weak self] completed in
                Task { @MainActor in
                    guard let self,self.restarting == request else{return}
                    self.restarting=nil
                    guard completed,!self.busy,item === self.player.currentItem else{self.playing=false;return}
                    self.player.play()
                }
            }
        } else {player.play();playing=true}
    }
    func seek(_ value: Double) {
        guard input != nil, value.isFinite else { return }
        position = min(duration,max(0,value))
        player.seek(to:CMTime(seconds:position,preferredTimescale:60000),toleranceBefore:.zero,toleranceAfter:.zero)
    }
    func setStart(_ value: Double) { start = max(0,min(value,end-VideoClip.minimumSeconds)) }
    func setEnd(_ value: Double) { end = min(duration,max(value,start+VideoClip.minimumSeconds)) }
    func resetRange() { start = 0; end = duration }
    func choose() {
        guard !busy else { return }
        pause()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.mpeg4Movie,.quickTimeMovie] + [UTType(filenameExtension:"m4v")].compactMap{$0}
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in self.load(url) }
        }
    }
    func load(_ url: URL) {
        guard !busy else { return }
        activity = .editor;pause(); busy = true; error = nil; status = T("Video wird geprüft …")
        task = Task { @MainActor in
            defer { self.busy = false; self.task = nil }
            do {
                let ready = try await VideoClip.load(url)
                try Task.checkCancellation()
                self.input = ready; self.isGenerated=false; self.player.replaceCurrentItem(with:AVPlayerItem(asset:ready.asset))
                if let prior=self.generationFolder {try? FileManager.default.removeItem(at:prior);self.generationFolder=nil}
                self.position = 0; self.resetRange(); self.status = ""
            } catch is CancellationError { self.status = "" }
            catch { self.error = error.localizedDescription; self.status = "" }
        }
    }
    func save() {
        guard !busy,let input else { return }
        pause()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = input.url.deletingPathExtension().lastPathComponent+"-Ausschnitt.mp4"
        panel.begin { response in
            guard response == .OK, let destination = panel.url else { return }
            Task { @MainActor in self.export(to:destination) }
        }
    }
    func export(to destination: URL) {
        guard !busy, let input else { return }
        let a = start,b = end
        activity = .editor;pause(); busy = true; exporting = true; progress = 0; error = nil; status = T("Video wird exportiert …")
        task = Task { @MainActor in
            defer { self.busy = false; self.exporting = false; self.task = nil }
            do {
                try await VideoClip.export(input,start:a,end:b,to:destination) { self.progress = $0 }
                self.status = T("Ausschnitt gespeichert: %@",destination.lastPathComponent)
            } catch is CancellationError { self.status = T("Videoexport abgebrochen.") }
            catch { self.error = error.localizedDescription; self.status = "" }
        }
    }
    func saveGIF() {
        guard !busy,let input else { return }
        activity = .editor
        guard clipDuration <= VideoGIF.maxSeconds else {
            error = T("Für GIF wähle einen Ausschnitt von maximal 10 Sekunden.")
            return
        }
        pause()
        let panel=NSSavePanel()
        panel.allowedContentTypes=[.gif]
        panel.nameFieldStringValue=input.url.deletingPathExtension().lastPathComponent+"-Ausschnitt.gif"
        panel.begin { response in
            guard response == .OK, let destination=panel.url else { return }
            Task { @MainActor in self.exportGIF(to:destination) }
        }
    }
    func exportGIF(to destination: URL) {
        guard !busy,let input else { return }
        let a=start,b=end
        activity = .editor;pause(); busy=true; exporting=true; progress=0; error=nil; status=T("GIF wird exportiert …")
        task=Task { @MainActor in
            defer { self.busy=false;self.exporting=false;self.task=nil }
            do {
                try await VideoGIF.export(input,start:a,end:b,to:destination) { fraction in
                    await MainActor.run { self.progress=fraction }
                }
                self.status=T("Ausschnitt gespeichert: %@",destination.lastPathComponent)
            } catch is CancellationError { self.status=T("GIF-Export abgebrochen.") }
            catch { if Task.isCancelled { self.status=T("GIF-Export abgebrochen.") }
                    else { self.error=error.localizedDescription;self.status="" } }
        }
    }
    func cancel() { task?.cancel() }
    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00.0" }
        let tenth = Int((seconds*10).rounded())
        return String(format:"%02d:%02d.%d",tenth/600,(tenth/10)%60,tenth%10)
    }
}

// Use the native AVFoundation playback layer instead of SwiftUI VideoPlayer.
// The latter crashes in _AVKit_SwiftUI generic metadata on macOS 27.3.
final class VideoSurface: NSView {
    override func makeBackingLayer() -> CALayer {
        let surface = AVPlayerLayer()
        surface.videoGravity = .resizeAspect
        surface.backgroundColor = NSColor.black.cgColor
        return surface
    }
    var playbackLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
}
struct NativeVideoPreview: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> VideoSurface {
        let view = VideoSurface()
        view.wantsLayer = true
        view.playbackLayer?.player = player
        return view
    }
    func updateNSView(_ view: VideoSurface, context: Context) {
        if view.playbackLayer?.player !== player { view.playbackLayer?.player = player }
    }
    static func dismantleNSView(_ view: VideoSurface, coordinator: ()) {
        view.playbackLayer?.player = nil
    }
}

struct VideoStudio: View {
    @ObservedObject var studio: VideoStudioModel
    let prepare: @MainActor () async throws -> Void
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                Label(T("Video"),systemImage:"film").font(.system(size:26,weight:.semibold)).foregroundStyle(HikTheme.text)
                Text(T("Videos lokal ansehen und Ausschnitte als MP4 speichern. Das Original bleibt unverändert."))
                    .foregroundStyle(HikTheme.muted)
                VStack(alignment:.leading,spacing:12) {
                    Label(T("Video generieren"),systemImage:"sparkles.tv").foregroundStyle(HikTheme.cyan)
                    Text("Wan2.1 T2V 1.3B · FP16 · 6,75 GB").font(.caption).foregroundStyle(HikTheme.muted)
                    Text(T("Text zu Video · lokal · ohne Ton. Foto-Zoom ist eine separate Funktion ohne KI.")).font(.caption).foregroundStyle(HikTheme.muted)
                    if studio.videoEngineAvailable {
                        HStack {
                            if !studio.modelReady {
                                Button(T("Videomodell laden")) {studio.installModel()}.disabled(studio.busy || studio.videoModelPresent)
                                Button(T("Ordner importieren")) {studio.importModelFolder()}.disabled(studio.busy || studio.videoModelPresent)
                            } else {
                                Label(T("Videomodell bereit"),systemImage:"checkmark.circle.fill").foregroundStyle(HikTheme.mint)
                                Button(T("Entfernen")){studio.removeVideoModel()}.disabled(studio.busy)
                            }
                        }
                        if studio.modelDownloading {
                            ProgressView(value:Double(studio.bytesDownloaded),total:Double(VideoGeneration.total))
                            Text(ByteCountFormatter.string(fromByteCount:studio.bytesDownloaded,countStyle:.file)+" / "+ByteCountFormatter.string(fromByteCount:VideoGeneration.total,countStyle:.file)+" · "+String(format:"%.1f MB/s",studio.downloadRate/1_000_000)).font(.caption.monospacedDigit())
                        }
                    } else {Text(T("Video-KI benötigt macOS 26 oder neuer und die lokale Engine.")).foregroundStyle(.orange)}
                    TextField(T("Beschreibe dein Video …"),text:$studio.prompt,axis:.vertical).lineLimit(2...5).disabled(studio.busy) 
                    Text("\(studio.prompt.utf8.count) / 2000 B").font(.caption.monospacedDigit())
                        .foregroundStyle(studio.prompt.utf8.count > 2000 ? Color.orange : HikTheme.muted)
                    Picker(T("Qualität"),selection:$studio.quality){ForEach(VideoGeneration.Quality.allCases){q in Text(q.title).tag(q)}}.disabled(studio.busy)
                    let (width,height,frames,steps)=studio.quality.values
                    Text(T("Ausgabe: %@ × %@ Pixel · %@ Frames · %@ Bilder/s · %@ s · %@ Schritte",
                           String(width),String(height),String(frames),String(VideoGeneration.Quality.fps),
                           String(format:"%.2f",Double(frames)/Double(VideoGeneration.Quality.fps)),String(steps)))
                        .font(.caption.monospacedDigit()).foregroundStyle(HikTheme.muted)
                    Text(studio.quality == .guided ? "M4-Test: ca. 6 min für 1,125 s · 30 Schritte" : "M4-Test: ca. 2 min 38 s für 1,125 s · 20 Schritte").font(.caption).foregroundStyle(HikTheme.muted)
                    Text(T("CFG: %@ · Euler · Flow-Shift 3",String(format:"%.1f",studio.quality.guidance))).font(.caption.monospacedDigit()).foregroundStyle(HikTheme.muted)
                    if studio.quality == .guided {Text(T("Qualitätstest · lokales Zeitlimit 10 Minuten")).font(.caption).foregroundStyle(HikTheme.muted)}
                    HStack {
                        Button(T("Video generieren")){studio.generate(prepare:prepare)}.buttonStyle(.borderedProminent).tint(HikTheme.cyan).disabled(!studio.canGenerate)
                        if studio.generating || studio.modelDownloading {Button(T("Abbrechen")){studio.cancel()}}
                    }
                    if studio.generating {
                        if let step=studio.samplingStep,let total=studio.samplingTotal {
                            ProgressView(value:Double(step),total:Double(total))
                            if let left=studio.remaining,left>0 {
                                Text("Verbleibende Rechenzeit ca. " + VideoStudioModel.time(Double(left)) + " + Export").font(.caption.monospacedDigit())
                            }
                            Text(T("Denoising-Schritte: %@ / %@",String(step),String(total))).font(.caption.monospacedDigit())
                        } else {ProgressView()}
                        Text(T("Vergangene Zeit: %@",VideoStudioModel.time(Double(studio.generationSeconds)))).font(.caption.monospacedDigit())
                    }
                    Divider()
                    HStack{
                        Text("Foto-Zoom").font(.caption.weight(.semibold)).foregroundStyle(HikTheme.cyan)
                        Button(T("Bildvorlage hinzufügen")){studio.chooseReference()}.disabled(studio.busy)
                        if let ref=studio.reference {Text(ref.name).lineLimit(1);Button(T("Vorlage entfernen")){studio.clearReference()}.disabled(studio.busy)}
                    }
                    if studio.reference != nil {
                        HStack {
                            Picker("Foto-Zoom",selection:$studio.zoomSeconds) {
                                ForEach([3,5,8],id:\.self) { Text(String($0)+" s").tag($0) }
                            }.frame(maxWidth:175).disabled(studio.busy)
                            Button("Zoom-Clip erstellen") {studio.makeZoom()}.disabled(studio.busy)
                            if studio.busy && !studio.generating && !studio.modelDownloading && studio.activity == .generator {
                                Button(T("Abbrechen")) {studio.cancel()}
                            }
                        }
                        Text("Ohne KI · 720p · 24 fps · automatischer Hoch- oder Querformat-Zuschnitt.").font(.caption).foregroundStyle(HikTheme.muted)
                    }
                    if studio.activity == .generator {
                        if !studio.status.isEmpty {Text(studio.status).font(.caption).foregroundStyle(HikTheme.muted)}
                        if let error=studio.error {Text(error).foregroundStyle(.orange).textSelection(.enabled)}
                    }
                }.padding(16).restrainedGlass(HikTheme.cyan,radius:14)
                VStack(alignment:.leading,spacing:12) {
                    Label(T("Video ansehen und schneiden"),systemImage:"film").font(.headline).foregroundStyle(HikTheme.text)
                    HStack {
                        Button { studio.choose() } label: { Label(T("Video wählen"),systemImage:"folder") }
                            .disabled(studio.busy)
                        if let input = studio.input {
                            Text(studio.isGenerated ? T("Erzeugtes Video") : input.url.lastPathComponent).lineLimit(1).truncationMode(.middle).foregroundStyle(HikTheme.text)
                        }
                    }
                    if let input = studio.input {
                        Text(VideoStudioModel.time(input.seconds)+" · "+ByteCountFormatter.string(fromByteCount:input.bytes,countStyle:.file))
                            .font(.caption.monospacedDigit()).foregroundStyle(HikTheme.muted)
                        NativeVideoPreview(player:studio.player).frame(minHeight:220,idealHeight:340,maxHeight:390)
                            .clipShape(RoundedRectangle(cornerRadius:10))
                        HStack(spacing:12) {
                            Button { studio.playPause() } label: { Image(systemName:studio.playing ? "pause.fill" : "play.fill") }
                                .accessibilityLabel(T(studio.playing ? "Video pausieren" : "Video abspielen"))
                            Slider(value:Binding(get:{studio.position},set:{studio.seek($0)}),in:0...studio.duration)
                                .accessibilityLabel(T("Wiedergabeposition"))
                            Text(VideoStudioModel.time(studio.position)).font(.caption.monospacedDigit())
                        }.disabled(studio.busy)
                    } else {
                        VStack(spacing:10) {
                            Image(systemName:"film").font(.system(size:42)).foregroundStyle(HikTheme.cyan)
                            Text(T("MP4, MOV oder M4V · bis 10 GB / 2 Stunden")).foregroundStyle(HikTheme.muted)
                        }.frame(maxWidth:.infinity,minHeight:180)
                    }
                }.padding(16).restrainedGlass(HikTheme.cyan,radius:14)
                if studio.input != nil {
                    VStack(alignment:.leading,spacing:12) {
                        Label(T("Ausschnitt"),systemImage:"scissors").foregroundStyle(HikTheme.cyan)
                        HStack {
                            Text(T("Schnittbeginn")).frame(width:100,alignment:.leading)
                            Slider(value:Binding(get:{studio.start},set:{studio.setStart($0)}),in:0...studio.duration)
                                .accessibilityLabel(T("Schnittbeginn"))
                            Text(VideoStudioModel.time(studio.start)).font(.caption.monospacedDigit()).frame(width:65)
                            Button(T("Aktuelle Position")) { studio.setStart(studio.position) }
                        }
                        HStack {
                            Text(T("Schnittende")).frame(width:100,alignment:.leading)
                            Slider(value:Binding(get:{studio.end},set:{studio.setEnd($0)}),in:0...studio.duration)
                                .accessibilityLabel(T("Schnittende"))
                            Text(VideoStudioModel.time(studio.end)).font(.caption.monospacedDigit()).frame(width:65)
                            Button(T("Aktuelle Position")) { studio.setEnd(studio.position) }
                        }
                        HStack {
                            Text(T("Ausschnittdauer: %@",VideoStudioModel.time(studio.clipDuration))).font(.caption.monospacedDigit()).foregroundStyle(HikTheme.muted)
                            Spacer()
                            Button(T("Gesamtes Video")) { studio.resetRange() }
                        }
                    }.disabled(studio.busy).padding(16).restrainedGlass(HikTheme.cyan,radius:14)
                }
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Button { studio.save() } label: { Label(T("Ausschnitt als MP4 speichern"),systemImage:"square.and.arrow.down") }
                            .buttonStyle(.borderedProminent).tint(HikTheme.cyan)
                            .disabled(studio.busy || studio.input == nil)
                        Button { studio.saveGIF() } label: { Label(T("Als GIF speichern"),systemImage:"photo.stack") }
                            .disabled(studio.busy || studio.input == nil)
                        if studio.busy && studio.activity == .editor { Button(T("Abbrechen")) { studio.cancel() } }
                    }
                    Text(T("GIF · max. 10 Sekunden · 480 Pixel · 10 Bilder/s · Schleife · ohne Ton"))
                        .font(.caption).foregroundStyle(HikTheme.muted)
                    if studio.exporting { ProgressView(value:studio.progress); Text("\(Int(studio.progress*100)) %").font(.caption.monospacedDigit()) }
                    else if studio.busy && studio.activity == .editor { ProgressView() }
                    if studio.activity == .editor {
                        if !studio.status.isEmpty { Text(studio.status).font(.caption).foregroundStyle(HikTheme.muted) }
                        if let error = studio.error { Text(error).foregroundStyle(.orange).textSelection(.enabled) }
                    }
                }.padding(16).restrainedGlass(HikTheme.cyan,radius:14)
            }.padding(26).frame(maxWidth:900).frame(maxWidth:.infinity,alignment:.center)
        }.onDisappear { studio.pause() }
    }
}
