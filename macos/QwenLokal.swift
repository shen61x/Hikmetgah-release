import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor final class ChatModel: ObservableObject {
    @Published var chats: [Conversation] = []
    @Published var selection: UUID? {
        didSet {
            guard oldValue != selection else { return }
            if let oldValue, chats.contains(where: { $0.id == oldValue }) {
                drafts[oldValue] = input.isEmpty ? nil : input
            }
            input = selection.flatMap { drafts.removeValue(forKey:$0) } ?? ""
        }
    }
    @Published var chatToDelete: Conversation?
    @Published var historyQuery = ""
    @Published var input = ""
    @Published private var draftWorkflows: [UUID:ChatImageWorkflow] = [:]
    @Published private var draftImages: [UUID:[URL]] = [:]
    var imageWorkflow: ChatImageWorkflow { selection.flatMap { draftWorkflows[$0] } ?? .automatic }
    var imageReferences: [URL] { selection.flatMap { draftImages[$0] } ?? [] }
    var imageMode: Bool { imageWorkflow != .automatic || !imageReferences.isEmpty }
    var resolvedWorkflow: ChatImageWorkflow { imageWorkflow.resolved(imageReferences.count) }
    func chooseWorkflow(_ mode: ChatImageWorkflow) { guard let selection,active == nil, !engineBusy else {return}; draftWorkflows[selection]=mode }
    func chooseImageReferences() {
        guard let selection, active == nil, !engineBusy, filesForDraft.isEmpty else {return}
        let panel=NSOpenPanel(); panel.allowedContentTypes=[.image]; panel.allowsMultipleSelection=true
        if panel.runModal() == .OK {
            var refs=draftImages[selection] ?? []
            do {
                for url in panel.urls where !refs.contains(url) {
                    guard refs.count < 2 else {throw ComfyFailure(message:"Maximal zwei Referenzbilder pro Bildauftrag.")}
                    try ChatImageReference.validate(url); refs.append(url)
                }
                draftImages[selection]=refs
                if imageWorkflow == .create || imageWorkflow == .wildlife { draftWorkflows[selection] = .automatic }
                error=nil
            } catch {self.error=error.localizedDescription}
        }
    }
    func removeImageReference(_ url: URL) { if let selection {draftImages[selection]?.removeAll {$0 == url}} }
    func prepareImageAction(_ id:UUID, mode:ChatImageWorkflow, prompt:String = "", immediately:Bool = false) {
        guard let selection,active == nil,!engineBusy,area == .chat else {return}
        guard input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,filesForDraft.isEmpty,imageReferences.isEmpty else { error="Bitte sende oder leere zuerst deinen aktuellen Entwurf.";return }
        let url=ChatImageBridge.url(id)
        do {try ChatImageReference.validate(url)} catch { self.error=error.localizedDescription;return }
        draftWorkflows[selection]=mode;draftImages[selection]=[url];input=prompt
        if immediately { send() }
    }
    var imageHint: String? {
        guard imageMode else {return nil}
        if !filesForDraft.isEmpty {return "Bitte Textanhänge entfernen, um einen Bild-Workflow zu nutzen."}
        if !imageWorkflow.accepts(imageReferences.count) {return "Wähle die passende Anzahl Referenzbilder für \(imageWorkflow.title)."}
        if !imageReferences.isEmpty && !resolvedWorkflow.isUpscale {return "Qwen formuliert deine Anweisung; FLUX erhält die ausgewählten Bilder lokal."}
        return nil
    }
    @Published var showingFiles = false
    @Published var showingInference = false
    @Published private var pendingFiles: [UUID:[PromptAttachment]] = [:]
    @Published private(set) var importing = false
    @Published private var settingsRevision = 0
    var filesForDraft: [PromptAttachment] { selection.flatMap { pendingFiles[$0] } ?? [] }
    var canSend: Bool {
        guard !importing else {return false}
        if imageMode { return area == .chat && filesForDraft.isEmpty && imageWorkflow.accepts(imageReferences.count) && (resolvedWorkflow.isUpscale || !input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) }
        return !filesForDraft.isEmpty || !input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
    }
    var contextOptions: [Int] { InferenceLimits.options(ram:ProcessInfo.processInfo.physicalMemory) }
    var contextKey: String { "inference.ctx." + (chosen?.id.uuidString ?? "default") }
    var contextTokens: Int {
        let defaultValue = chosen == nil ? 24576 : 16384
        let stored = UserDefaults.standard.integer(forKey:contextKey)
        return contextOptions.contains(stored) ? stored : defaultValue
    }
    var maxOutput: Int {
        let saved = UserDefaults.standard.integer(forKey:"inference.replyLimit")
        return InferenceLimits.responses.contains(saved) ? saved : 0
    }
    func setMaxOutput(_ tokens: Int) {
        guard InferenceLimits.responses.contains(tokens) else { return }
        UserDefaults.standard.set(tokens,forKey:"inference.replyLimit")
        settingsRevision += 1
    }
    func setContext(_ tokens: Int) async {
        guard contextOptions.contains(tokens), tokens != contextTokens, active == nil, !engineBusy else { return }
        let key = contextKey
        if online {
            await stopModel()
            guard error == nil, key == contextKey else { return }
        }
        UserDefaults.standard.set(tokens,forKey:key)
        settingsRevision += 1
    }
    func removeDraftFile(_ id: UUID) {
        guard let selection else { return }
        pendingFiles[selection]?.removeAll { $0.id == id }
    }
    func importFiles(_ result: Result<[URL],Error>) {
        guard let owner = selection, !importing else { return }
        switch result {
        case .failure(let issue):
            if (issue as NSError).code != NSUserCancelledError { error = issue.localizedDescription }
        case .success(let urls):
            guard !urls.isEmpty else { return }
            importing = true
            Task {
                let result = await Task.detached(priority:.userInitiated) {
                    var found: [PromptAttachment] = []
                    var failures: [String] = []
                    for url in urls.prefix(PromptAttachment.maxCount) {
                        do { found.append(try PromptAttachment.read(url)) }
                        catch { failures.append(error.localizedDescription) }
                    }
                    return (found,failures)
                }.value
                importing = false
                guard chats.contains(where:{ $0.id == owner }) else { return }
                var existing = pendingFiles[owner] ?? []
                var failures = result.1
                if urls.count > PromptAttachment.maxCount { failures.append(T("Höchstens vier Anhänge pro Nachricht.")) }
                for file in result.0 {
                    guard existing.count < PromptAttachment.maxCount else { failures.append(T("Höchstens vier Anhänge pro Nachricht.")); break }
                    let projected = existing.reduce(file.text.utf8.count) { $0 + $1.text.utf8.count }
                    if projected <= PromptAttachment.maxTextBytes { existing.append(file) }
                    else { failures.append(T("Zu viel Text im Anhang: %@.",file.name)) }
                }
                pendingFiles[owner] = existing
                if !failures.isEmpty { error = Array(Set(failures)).sorted().joined(separator:"\n") }
            }
        }
    }
    @Published private(set) var area: ChatArea = .chat
    private var drafts: [UUID:String] = [:]
    func draftText(_ id:UUID) -> String { id == selection ? input : drafts[id] ?? "" }
    private var areaSelections: [ChatArea:UUID] = [:]
    private var areaModels: [ChatArea:SavedGGUF] = [:]
    var reasoning: ReasoningMode {
        let stored = UserDefaults.standard.string(forKey:"reasoning.\(area.rawValue)") ?? ""
        return stored == "on" ? .medium : (ReasoningMode(rawValue:stored) ?? .automatic)
    }
    func setReasoning(_ mode: ReasoningMode) {
        objectWillChange.send()
        UserDefaults.standard.set(mode.rawValue,forKey:"reasoning.\(area.rawValue)")
    }
    @Published private(set) var liveMetrics: InferenceMetrics?
    @Published private(set) var generationPhase = "Modell wird vorbereitet …"
    @Published private(set) var imageRunStarted: ContinuousClock.Instant?
    var visibleChats: [Conversation] { Conversation.visible(chats,for:area) }
    var historyChats: [Conversation] { visibleChats.filter { !draftText($0.id).isEmpty || !$0.turns.isEmpty || !(pendingFiles[$0.id] ?? []).isEmpty || !(draftImages[$0.id] ?? []).isEmpty } }
    var isCoding: Bool { area == .coding }
    func switchArea(_ next: ChatArea) {
        guard next != area, active == nil, !engineBusy else { return }
        areaSelections[area] = selection
        areaModels[area] = chosen
        area = next
        chosen = areaModels[next]
        error = nil
        online = false
        server = "Wird geprüft"
        selection = visibleChats.first(where:{ $0.id == areaSelections[next] })?.id ?? visibleChats.first?.id
        if selection == nil { newChat() }
        Task { await self.check() }
    }
    @Published var active: UUID? { didSet { lastUse = .now } }
    @Published var idleMinutes = UserDefaults.standard.object(forKey:"ram.idle") as? Int ?? 15 {
        didSet { UserDefaults.standard.set(idleMinutes,forKey:"ram.idle"); lastUse = .now }
    }
    @Published var pressureEnabled = UserDefaults.standard.object(forKey:"ram.pressure") as? Bool ?? true {
        didSet { UserDefaults.standard.set(pressureEnabled,forKey:"ram.pressure") }
    }
    @Published private(set) var criticalPressure = false
    @Published private(set) var lastRelease = ""
    private var lastUse = ContinuousClock.now
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask:[.normal,.warning,.critical],queue:.main)
    private func listenForPressure() {
        pressure.setEventHandler { [weak self] in
            guard let self else {return}
            self.criticalPressure = self.pressure.data.contains(.critical)
        }
        pressure.resume()
    }
    func manageMemory() async {
        let owned = chosen.map { HubEngine.shared.isRunning($0) } ?? LocalQwen.ownsDefault
        guard let reason = RAMPolicy.release(owned:owned && online,busy:active != nil || engineBusy || importing,
            idle:Double(lastUse.duration(to:.now).components.seconds),minutes:idleMinutes,
            critical:criticalPressure,pressureEnabled:pressureEnabled) else {return}
        stopping = true
        do {
            if chosen != nil { try await HubEngine.shared.stopAndWait() }
            else { try await LocalQwen.stopOwned() }
            online = false
            server = "Nicht geladen"
            lastRelease = reason == .critical ? "Entladen: kritischer Speicherdruck" : "Entladen: Leerlauf"
        } catch { self.error = error.localizedDescription }
        lastUse = .now
        stopping = false
    }

    @Published var server = "Wird geprüft"
    @Published private(set) var executionMode: HubExecutionMode?
    @Published private(set) var deviceEvidence:MacDeviceEvidence = .unknown
    @Published var online = false { didSet { if online && !oldValue { lastUse = .now; lastRelease = "" } } }
    @Published var chosen: SavedGGUF?
    @Published var showingModels = false
    let hub = HubModel()
    var target: URL { chosen == nil ? LocalQwen.base : HubEngine.base }
    var displayModel: String { chosen?.title ?? "Qwen4 · 35B-A3B" }
    func use(_ model: SavedGGUF?) {
        guard active == nil, !engineBusy else { return }
        showingModels = false
        if chosen?.id == model?.id { return }
        chosen = model
        online = false
        server = "Modell wird gewechselt …"
        newChat()
        Task { await self.start() }
    }
    @Published var stopping = false
    var engineBusy: Bool { starting || stopping }
    @Published var starting = false
    @Published var error: String?
    var task: Task<Void, Never>?
    private var canSave = true
    init() {
        listenForPressure()
        do { chats = try ChatDisk.load() }
        catch { self.error = T("Der vorhandene Verlauf konnte nicht geöffnet werden und wird nicht überschrieben."); canSave = false }
        selection = visibleChats.first?.id
        if selection == nil { newChat() }
    }
    var selected: Conversation? { visibleChats.first { $0.id == selection } }
    func save() {
        guard canSave else { return }
        do { try ChatDisk.save(ChatDisk.persistable(chats)) }
        catch { self.error = LocalError.persistence.localizedDescription }
    }
    func newChat() {
        let empty = chats.filter { $0.workspace == area && draftText($0.id).isEmpty && !importing && $0.turns.isEmpty && (pendingFiles[$0.id] ?? []).isEmpty && (draftImages[$0.id] ?? []).isEmpty }
        let removed = Set(empty.map(\.id))
        chats.removeAll { removed.contains($0.id) }
        let chat = Conversation(area:area)
        chats.insert(chat, at: 0)
        selection = chat.id
        input = ""
    }
    func check() async {
        if engineBusy { return }
        let endpoint = target
        let expected = chosen
        let expectedArea = area
        let live: Bool
        if let expected, !HubEngine.shared.isRunning(expected) { live = false }
        else { live = await LocalQwen.ready(endpoint) }
        guard expectedArea == area, expected?.id == chosen?.id, !engineBusy else { return }
        online = live
        executionMode = live ? expected.flatMap { HubEngine.shared.executionMode($0) } : nil
        deviceEvidence = live ? (expected.map {HubEngine.shared.deviceEvidence($0)} ?? LocalQwen.defaultDevice) : .unknown
        server = online ? "Lokal verbunden" : "Nicht geladen"
    }
    func start(retryGPU:Bool = false) async {
        guard !engineBusy else { return }
        if retryGPU { guard active == nil, chosen != nil, online, executionMode?.isCPU == true else { return } }
        executionMode = nil
        deviceEvidence = .unknown
        starting = true
        server = "Modell lädt …"
        error = nil
        do {
            if let chosen { try await HubEngine.shared.start(chosen,contextTokens:contextTokens,retryGPU:retryGPU) }
            else { HubEngine.shared.stop(); try await LocalQwen.start(contextTokens:contextTokens) }
        }
        catch { self.error = error.localizedDescription }
        starting = false
        await check()
    }
    func stopModel() async {
        guard !engineBusy else { return }
        stopping = true
        server = "Modell stoppt …"
        error = nil
        if let run = task, active != nil {
            run.cancel()
            await run.value
        }
        do {
            if chosen != nil { try await HubEngine.shared.stopAndWait() }
            else { try await LocalQwen.stopDefault() }
        } catch { self.error = error.localizedDescription }
        stopping = false
        await check()
    }
    func deleteModel(_ item: SavedGGUF) async {
        guard active == nil, !engineBusy, hub.library.contains(where:{ $0.id == item.id }) else { return }
        stopping = true
        hub.error = nil
        hub.notice = nil
        do {
            if HubEngine.shared.isRunning(item) { try await HubEngine.shared.stopAndWait() }
            try Hub.delete(item)
            hub.library = Hub.library()
            areaModels = areaModels.filter { $0.value.id != item.id }
            if chosen?.id == item.id { chosen = nil; online = false }
            hub.notice = T("„%@“ wurde endgültig gelöscht.",item.title)
        } catch { hub.error = T("Modell konnte nicht entfernt werden: %@",error.localizedDescription) }
        stopping = false
        await check()
    }
    var canDeleteChat: Bool { canSave && active == nil }
    func deleteChat(_ chat: Conversation) {
        guard canDeleteChat, chat.workspace == area, chats.contains(where:{ $0.id == chat.id }) else { return }
        do {
            chats = try ChatDisk.deleting(chat.id,from:chats)
            pendingFiles.removeValue(forKey:chat.id)
            draftImages.removeValue(forKey:chat.id); draftWorkflows.removeValue(forKey:chat.id)
            drafts.removeValue(forKey:chat.id)
            if areaSelections[area] == chat.id { areaSelections.removeValue(forKey:area) }
            if selection == chat.id {
                selection = visibleChats.first?.id
                if selection == nil { newChat() }
            }
        } catch { self.error = LocalError.persistence.localizedDescription }
    }
    func send() {
        let typed=input.trimmingCharacters(in:.whitespacesAndNewlines), attachments=filesForDraft
        guard active == nil,!engineBusy,canSend,let id=selection,let index=chats.firstIndex(where:{$0.id==id && $0.workspace==area}) else {return}
        let wantsImage=area == .chat && attachments.isEmpty && (imageMode || ChatImagePlan.explicitRequest(typed))
        let prompt=typed.isEmpty ? (wantsImage && resolvedWorkflow.isUpscale ? "Bild 4× hochskalieren" : T("Fasse die Anhänge kurz zusammen.")) : typed
        var request:ChatImageRequest?
        if wantsImage {
            var refs:[ChatImageReference]=[]
            do {
                for url in imageReferences {refs.append(try ChatImageReference.save(url))}
                request=ChatImageRequest(workflow:imageWorkflow,references:refs)
            } catch {
                for ref in refs {if let url=ref.url {try? FileManager.default.removeItem(at:url)}}
                self.error=error.localizedDescription;return
            }
        }
        input="";error=nil
        if chats[index].turns.isEmpty {chats[index].title=String(prompt.split(whereSeparator:\.isWhitespace).joined(separator:" ").prefix(50))}
        let user=Turn(role:"user",text:prompt,attachments:attachments.isEmpty ? nil : attachments,imageRequest:wantsImage ? true : nil,imageWorkflow:request)
        pendingFiles.removeValue(forKey:id);draftImages.removeValue(forKey:id);draftWorkflows.removeValue(forKey:id)
        chats[index].turns.append(user)
        if let request {generateImage(id:id,prompt:prompt,request:request)} else {generateResponse(id:id,history:chats[index].turns)}
    }
    func canRegenerate(_ turn: Turn) -> Bool {
        active == nil && !engineBusy && !importing && selected?.turns.last?.id == turn.id && turn.role == "assistant" && (selected?.turns.dropLast().last?.role == "user")
    }
    func regenerate(_ turn: Turn) {
        guard canRegenerate(turn), let original = selected else { return }
        var branch = Conversation(title:original.title + " · " + T("Neue Antwort"),turns:Array(original.turns.dropLast()),area:area)
        branch.id = UUID()
        chats.insert(branch,at:0)
        selection = branch.id
        if let request=branch.turns.last, request.imageRequest == true { generateImage(id:branch.id,prompt:request.text,request:request.imageWorkflow ?? .original) }
        else { generateResponse(id:branch.id,history:branch.turns) }
    }
    private func generateImage(id:UUID,prompt:String,request:ChatImageRequest) {
        guard active == nil, !engineBusy, let index=chats.firstIndex(where:{$0.id==id}) else {return}
        error=nil
        let draft=Turn(role:"assistant",text:"")
        chats[index].turns.append(draft)
        let started=ContinuousClock.now; imageRunStarted=started
        active=id; liveMetrics=nil; generationPhase=request.mode.isUpscale ? "Upscale wird vorbereitet …" : "Qwen formuliert den Bildprompt …"; save()
        task=Task {
            var result: (UUID,String)?
            defer {
                if let c=self.chats.firstIndex(where:{$0.id==id}),let m=self.chats[c].turns.firstIndex(where:{$0.id==draft.id}) {
                    if let result { self.chats[c].turns[m].imageID=result.0; self.chats[c].turns[m].text=result.1 }
                    else { self.chats[c].turns.remove(at:m) }
                }
                self.imageRunStarted=nil; self.active=nil; self.liveMetrics=nil; self.generationPhase="Modell wird vorbereitet …"; self.save()
            }
            do {
                // The separate terminal server cannot be silently stopped by this feature.
                if await LocalQwen.ready(URL(string:"http://127.0.0.1:8080")!) { throw ComfyFailure(message:"Bitte den separaten Qwen-Terminalserver (Port 8080) zuerst beenden, damit genügend RAM frei ist.") }
                if request.mode.isUpscale {
                    if self.chosen != nil {try await HubEngine.shared.stopAndWait()} else {try await LocalQwen.stopDefault()}
                    self.online=false;self.server="Nicht geladen"
                    let rendered=try await ChatImageBridge.upscale(request) {self.generationPhase=$0}
                    result=(rendered.id,"Bild hochskaliert · Real-ESRGAN 4× · \(rendered.width) × \(rendered.height) · Gesamtdauer: \(ImageRunTime.finished(ImageRunTime.seconds(since:started)))")
                    return
                }
                if !self.online { await self.start() }
                guard self.online else {throw LocalError.startup(self.error ?? "Qwen ist nicht erreichbar.")}
                try Task.checkCancellation()
                var response=""
                try await LocalQwen.stream([Turn(role:"user",text:prompt)],at:self.target,model:self.chosen == nil ? "qwen4-mac" : HubEngine.alias,reasoning:.off,agentInstruction:request.instruction,contextTokens:self.contextTokens,maxOutput:384) { part in response += part }
                let plan=try ChatImagePlan.parse(response,request:request)
                generationPhase="Sprachmodell wird entladen …"
                if self.chosen != nil { try await HubEngine.shared.stopAndWait() } else { try await LocalQwen.stopDefault() }
                self.online=false; self.server="Nicht geladen"
                try Task.checkCancellation()
                let rendered=try await ChatImageBridge.render(plan,request:request) { self.generationPhase=$0 }
                result=(rendered.id,"Bild erstellt · \(request.references.isEmpty ? plan.workflowName : request.label) · \(rendered.width) × \(rendered.height) · Gesamtdauer: \(ImageRunTime.finished(ImageRunTime.seconds(since:started)))\n\nPrompt: \(plan.effectivePrompt)")
            } catch {
                if !Task.isCancelled { self.error=error.localizedDescription; await self.check() }
            }
        }
    }
    private func generateResponse(id:UUID,history:[Turn]) {
        guard active == nil, !engineBusy, let index = chats.firstIndex(where:{ $0.id == id }) else { return }
        error = nil
        let draft = Turn(role: "assistant", text: "")
        chats[index].turns.append(draft)
        active = id
        liveMetrics = nil
        generationPhase = "Modell wird vorbereitet …"
        let requestedReasoning = reasoning
        let requestedLanguage = HikLanguage.selected.resolved
        let requestedContext = contextTokens
        let requestedMaxOutput = maxOutput
        save()
        task = Task {
            var received: InferenceMetrics?
            var nextRender = Date.distantPast
            var buffer = ""
            var deadline = ContinuousClock.now
            defer {
                if let c = self.chats.firstIndex(where: { $0.id == id }) {
                    if let m = self.chats[c].turns.firstIndex(where:{ $0.id == draft.id }) {
                        self.chats[c].turns[m].text += buffer
                        self.chats[c].turns[m].metrics = received
                    }
                    self.chats[c].turns.removeAll { $0.id == draft.id && $0.text.isEmpty }
                }
                self.active = nil
                self.liveMetrics = nil
                self.generationPhase = "Modell wird vorbereitet …"
                self.save()
            }
            do {
                if !self.online { await self.start() }
                guard self.online else { throw LocalError.startup(self.error ?? T("Qwen ist noch nicht erreichbar.")) }
                try Task.checkCancellation()
                generationPhase = "Warte auf Modell …"
                try await LocalQwen.stream(history, at:self.target, model:self.chosen == nil ? "qwen4-mac" : HubEngine.alias, reasoning:requestedReasoning, replyLanguage:requestedLanguage, contextTokens:requestedContext, maxOutput:requestedMaxOutput, metrics:{ m in
                    received = received?.merging(m) ?? m
                    let now = Date()
                    if now >= nextRender {
                        self.liveMetrics = received
                        nextRender = now.addingTimeInterval(0.20)
                    }
                }, phase:{ thinking in
                    let next = thinking ? "Modell denkt …" : "Modell antwortet …"
                    if self.generationPhase != next { self.generationPhase = next }
                }) { part in
                    buffer += part
                    let now = ContinuousClock.now
                    guard now >= deadline else { return }
                    deadline = now.advanced(by:.milliseconds(50))
                    guard let c = self.chats.firstIndex(where: { $0.id == id }),
                          let m = self.chats[c].turns.firstIndex(where: { $0.id == draft.id }) else { return }
                    self.chats[c].turns[m].text += buffer
                    buffer = ""
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                    await self.check()
                }
            }
        }
    }
    func stop() { task?.cancel() }
}
struct ChatWindow: View {
    @StateObject private var images = ImageStudioModel()
    @StateObject private var comfy = ComfyStudioModel()
    @StateObject private var audio = AudioStudioModel()
    @StateObject private var video = VideoStudioModel()
    private final class HardwarePopover: ObservableObject { @Published var visible = false }
    @StateObject private var hardwarePopover = HardwarePopover()
    private var showImages: Bool { images.selected }
    private var showAudio: Bool { audio.selected }
    private var showVideo: Bool { video.selected }
    private var showMedia: Bool { showImages || showAudio || showVideo || comfy.selected }
    @ObservedObject var model: ChatModel
    @ObservedObject var updater: AppUpdater
    @AppStorage(HikLanguage.key) private var interfaceLanguage: HikLanguage = .system
    @AppStorage("hikmetgah.sidebarVisible") private var sidebarVisible = true
    private final class ResponsiveLayout: ObservableObject {
        @Published var compactSidebar=false
        @Published var compact=false
        @Published var showImageModels=false
        @Published var showRuntime=false
        @Published var runtimeNotice=""
    }
    @StateObject private var layout = ResponsiveLayout()
    private var compact: Bool { layout.compact }
    private var railVisible: Bool { compact ? layout.compactSidebar : sidebarVisible }
    private func toggleRail() {
        if compact { layout.compactSidebar.toggle() } else { sidebarVisible.toggle() }
    }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var composerFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var areaMotion: Animation? { reduceMotion ? nil : .easeInOut(duration:0.22) }
    private var panelTransition: AnyTransition {
        reduceMotion ? .identity : .asymmetric(insertion:.offset(x:8).combined(with:.opacity),removal:.opacity)
    }
    private var accent: Color { HikTheme.accent(model.area) }
    private var responsiveContent: some View {
        GeometryReader { geo in
            ZStack(alignment:.leading) {
                HStack(spacing:0) {
                    if !compact && sidebarVisible { sidebar }
                    VStack(spacing:0) {
                        compactNavigation
                        content
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
                if compact && layout.compactSidebar {
                    Color.black.opacity(0.35).onTapGesture { layout.compactSidebar = false }
                    sidebar.shadow(radius:12).transition(.move(edge:.leading))
                }
            }
            .onAppear { layout.compact = geo.size.width < 870 }
            .onChange(of:geo.size.width) { _,width in
                let next = width < 870
                if next != compact { layout.compact = next; layout.compactSidebar = false }
            }
        }
    }
    var body: some View {
        responsiveContent
        .background {
            NeuralBackdrop(tint:accent,reading:!(model.selected?.turns.isEmpty ?? true)).ignoresSafeArea()
        }
        .background { GlassWindowAppearance(opaque:true).allowsHitTesting(false) }
        .toolbar {
            ToolbarItem(placement:.primaryAction) {
                Button { updater.open=true } label: { Image(systemName:updater.candidate == nil ? "arrow.triangle.2.circlepath" : "arrow.down.circle.fill") }
                    .help(T("App-Updates"))
                    .accessibilityLabel(T("App-Updates"))
            }
            ToolbarItem(placement:.navigation) {
                Button { withAnimation(areaMotion) { toggleRail() } } label: { Image(systemName:"sidebar.left") }
                    .help(railVisible ? T("Seitenleiste ausblenden") : T("Seitenleiste einblenden"))
                    .accessibilityLabel(railVisible ? T("Seitenleiste ausblenden") : T("Seitenleiste einblenden"))
                    .keyboardShortcut("s",modifiers:[.command,.control])
            }
        }
        .task { await updater.startup() }
        .sheet(isPresented:$updater.open) { AppUpdatePane(updater:updater) }
        .toolbarBackground(HikTheme.ink,for:.windowToolbar)
        .toolbarBackground(.visible,for:.windowToolbar)
        .id(interfaceLanguage)
        .environment(\.locale,interfaceLanguage.locale)
        .navigationTitle("Hikmetgâh")
        .frame(minWidth:420,minHeight:470)
        .tint(accent)
        .preferredColorScheme(.dark)
        .alert(T("Unterhaltung löschen?"),isPresented:Binding(get:{ model.chatToDelete != nil },set:{ if !$0 { model.chatToDelete = nil } }),presenting:model.chatToDelete) { chat in
            Button(T("Löschen"),role:.destructive) { model.deleteChat(chat) }
            Button(T("Abbrechen"),role:.cancel) {}
        } message: { chat in
            Text(T("„%@“ wird aus dem Verlauf gelöscht. Das lässt sich nicht rückgängig machen.",chat.title))
        }
        .fileImporter(isPresented:$model.showingFiles,allowedContentTypes:[.data],allowsMultipleSelection:true,onCompletion:model.importFiles)
        .sheet(isPresented:$model.showingModels) {
            ModelPanel(hub:model.hub,selected:model.chosen?.id,canSwitch:model.active == nil && !model.engineBusy,use:model.use,remove:{ item in Task { await model.deleteModel(item) } },close:{ model.showingModels = false })
                .presentationBackground(.ultraThinMaterial)
        }
         .sheet(isPresented:$layout.showImageModels) { imageModelPanel }
        .sheet(isPresented:$layout.showRuntime) {
            VStack(alignment:.leading,spacing:14) {
                Text("llama.cpp Engine").font(.title2.bold())
                Text(layout.runtimeNotice).font(.caption).textSelection(.enabled)
                Text(T("Die mitgelieferte Metal-Engine bleibt Standard. Eine andere Engine wird nur nach Auswahl verwendet.")).font(.caption)
                HStack {
                    Button(T("Engine auswählen …")) {
                        let panel=NSOpenPanel(); panel.canChooseDirectories=false; panel.canChooseFiles=true; panel.allowsMultipleSelection=false
                        if panel.runModal() == .OK, let url=panel.url {
                            if url.lastPathComponent == "llama-server" && FileManager.default.isExecutableFile(atPath:url.path) { UserDefaults.standard.set(url.path,forKey:LlamaRuntime.preferenceKey); layout.runtimeNotice=url.path }
                            else { layout.runtimeNotice=T("Bitte eine ausführbare llama-server-Datei auswählen.") }
                        }
                    }.disabled(model.online || model.engineBusy)
                    Button(T("Standard")) { UserDefaults.standard.removeObject(forKey:LlamaRuntime.preferenceKey); layout.runtimeNotice=(try? LlamaRuntime.serverURL().path) ?? T("Keine ausführbare Engine gefunden") }.disabled(model.online || model.engineBusy)
                    Spacer(); Button(T("Fertig")) { layout.showRuntime=false }
                }
            }.padding(24).frame(minWidth:400,idealWidth:520)
        }
        .task {
            while !Task.isCancelled {
                await model.check()
                if !Task.isCancelled { await model.manageMemory() }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
    private var compactNavigation: some View {
        HStack(spacing:5) {
            ForEach(ChatArea.allCases) { area in
                Button { if comfy.selected { comfy.stop() }; comfy.selected = false; video.selected = false; images.selected = false; audio.selected = false; model.switchArea(area); layout.compactSidebar = false } label: {
                    Label(area.title,systemImage:HikTheme.symbol(area)).font(.system(size:12,weight:.medium)).padding(.horizontal,9).padding(.vertical,6)
                        .background(!showMedia && model.area == area ? HikTheme.soft : .clear,in:Capsule())
                }.buttonStyle(.plain).accessibilityAddTraits(!showMedia && model.area == area ? .isSelected : [])
            }
            Button { if comfy.selected { comfy.stop() }; comfy.selected = false; video.selected = false; images.selected = false; audio.selected = true; layout.compactSidebar = false } label: {
                Label(T("Audio"),systemImage:"waveform").font(.system(size:12,weight:.medium)).padding(.horizontal,9).padding(.vertical,6)
                    .background(showAudio ? HikTheme.soft : .clear,in:Capsule())
            }.buttonStyle(.plain).accessibilityAddTraits(showAudio ? .isSelected : [])
            Spacer(minLength:0)
            Button { layout.showImageModels = true } label: { Image(systemName:"photo.on.rectangle.angled") }.buttonStyle(.borderless).help(T("Bildmodelle")).accessibilityLabel(T("Bildmodelle"))
        }.padding(.horizontal,12).padding(.vertical,6)
        .disabled(model.active != nil || model.engineBusy || images.generating || images.exportingPrint || audio.busy || video.busy || comfy.busy)
    }
    private var imageModelPanel: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack { Text(T("Bildmodelle")).font(.title2.bold()); Spacer(); Button(T("Fertig")) { layout.showImageModels = false } }
            Label(T(comfy.installed ? "ComfyUI installiert" : "ComfyUI fehlt"),systemImage:comfy.installed ? "checkmark.circle" : "exclamationmark.triangle")
            Label(T(comfy.fluxReady ? "FLUX.2 Klein 4B Q4 bereit" : "FLUX.2 Klein 4B Q4 fehlt"),systemImage:comfy.fluxReady ? "checkmark.circle" : "exclamationmark.triangle")
            Text(ComfyStudioModel.root.appendingPathComponent("engine/models").path).font(.caption).textSelection(.enabled)
            Button(T("Modellordner öffnen")) { comfy.openModels() }.disabled(!comfy.installed)
            if !comfy.installed || !comfy.fluxReady {
                Text(T("Die optionale Einrichtung lädt die Bildmodelle erst nach deinem ausdrücklichen Start herunter.")).font(.caption)
                Link(T("Installationsanleitung"),destination:URL(string:"https://github.com/shen61x/Hikmetgah-release/blob/main/macos/README-MAC-INSTALL.md")!)
            }
            Button(T("ComfyUI öffnen")) { layout.showImageModels = false; audio.selected=false; images.selected=false; video.selected=false; comfy.selected=true; layout.compactSidebar=false }
        }.padding(24).frame(minWidth:380,idealWidth:480)
    }
    @ViewBuilder private var content: some View {
            if comfy.selected {
                ComfyStudio(studio:comfy) {
                    try await HubEngine.shared.stopAndWait()
                    try await LocalQwen.stopDefault()
                    await model.check()
                }
            } else if showVideo {
                VideoStudio(studio:video) {
                    try await HubEngine.shared.stopAndWait()
                    try await LocalQwen.stopDefault()
                    await model.check()
                }
            } else if showAudio {
                AudioStudio(studio:audio) {
                    try await HubEngine.shared.stopAndWait()
                    try await LocalQwen.stopDefault()
                    await model.check()
                }
            } else if showImages {
                ImageStudio(studio:images) {
                    try await HubEngine.shared.stopAndWait()
                    try await LocalQwen.stopDefault()
                    await model.check()
                }
            } else {
                workspace
            }
    }
    private var sidebar: some View {
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing:9) {
                    Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:36,height:36).accessibilityHidden(true)
                    VStack(alignment:.leading,spacing:2) {
                        Text("Hikmetgâh").font(.system(size:18,weight:.semibold)).tracking(-0.45).foregroundStyle(HikTheme.text)
                        Text(T("LOKALER ARBEITSPLATZ")).font(.system(size:8,weight:.medium)).tracking(1).foregroundStyle(HikTheme.muted)
                    }
                    Spacer(minLength:0)
                    if compact { Button { layout.compactSidebar = false } label: { Image(systemName:"chevron.left") }.buttonStyle(.borderless).accessibilityLabel(T("Seitenleiste schließen")) }
                    Menu {
                        ForEach(HikLanguage.allCases) { option in
                            Button { interfaceLanguage = option } label: {
                                if interfaceLanguage == option { Label(option.name,systemImage:"checkmark") }
                                else { Text(option.name) }
                            }
                        }
                    } label: { Image(systemName:"globe").foregroundStyle(HikTheme.muted) }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel(T("Sprache"))
                    .help(T("Sprache"))
                }.padding(.vertical,4)
                if !showMedia {
                Button { model.newChat(); composerFocused = true } label: {
                    Label(T("Neuer Chat"),systemImage:"plus.message")
                        .font(.system(size:12,weight:.medium)).lineLimit(1)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .padding(.horizontal,11).padding(.vertical,10)
                        .foregroundStyle(HikTheme.mint)
                        .restrainedGlass(HikTheme.cyan,radius:12)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).keyboardShortcut("n")
                }
                Button { video.selected = false; audio.selected = false; images.selected = false; comfy.selected = true; layout.compactSidebar = false } label: {
                    Label("ComfyUI",systemImage:"point.3.connected.trianglepath.dotted").font(.system(size:12,weight:.medium))
                }.buttonStyle(.borderless).disabled(model.active != nil || model.engineBusy || audio.busy || comfy.busy)
                Rectangle().fill(HikTheme.edge).frame(height:1)
                if showMedia { Spacer(minLength:0) } else {
                HStack {
                    Text(model.isCoding ? T("CODING-VERLAUF") : T("CHAT-VERLAUF")).font(.caption2.weight(.semibold)).tracking(2)
                    Spacer()
                    if let chat = model.selected, model.historyChats.contains(where:{ $0.id == chat.id }) {
                        Button { model.chatToDelete = chat } label: { Image(systemName:"trash") }
                            .buttonStyle(.borderless).accessibilityLabel(T("Unterhaltung löschen"))
                            .help(T("Unterhaltung löschen")).disabled(!model.canDeleteChat)
                    }
                }.foregroundStyle(.secondary).padding(.horizontal,5)
                HStack {
                    Image(systemName:"magnifyingglass")
                    TextField(T("Verlauf durchsuchen"),text:$model.historyQuery).textFieldStyle(.plain)
                    if !model.historyQuery.isEmpty {
                        Button { model.historyQuery = "" } label: { Image(systemName:"xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel(T("Suche löschen"))
                    }
                }.padding(8).background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:9))
                .onChange(of:model.area) { _,_ in model.historyQuery = "" }
                let results = model.historyChats.filter { $0.matchesHistory(model.historyQuery) || model.draftText($0.id).localizedStandardContains(model.historyQuery) }
                if results.isEmpty && !model.historyQuery.isEmpty { Text(T("Keine Treffer im Verlauf")).font(.caption).foregroundStyle(.secondary) }
                List {
                    ForEach(results) { chat in
                        let selected = model.selection == chat.id
                        Button { model.selection = chat.id; layout.compactSidebar = false } label: {
                            let draft = model.draftText(chat.id)
                            Label(chat.turns.isEmpty ? (draft.isEmpty ? T("Neuer Chat") : String(draft.prefix(55))) : chat.title,
                                  systemImage:!draft.isEmpty ? "pencil" : model.isCoding ? "chevron.left.forwardslash.chevron.right" : "bubble.left")
                                .lineLimit(1).frame(maxWidth:.infinity,alignment:.leading)
                                .padding(.horizontal,7).padding(.vertical,4)
                                .foregroundStyle(selected ? HikTheme.mint : HikTheme.text)
                                .background(selected ? HikTheme.mint.opacity(0.16) : .clear,in:RoundedRectangle(cornerRadius:7))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                            .contextMenu {
                                Button(T("Unterhaltung löschen"),systemImage:"trash",role:.destructive) { model.chatToDelete = chat }
                                    .disabled(!model.canDeleteChat)
                            }
                    }
                }.listStyle(.sidebar).scrollContentBackground(.hidden)
                }
                VStack(alignment:.leading,spacing:8) {
                    Label(T("Nur auf diesem Mac"),systemImage:"lock.shield")
                        .font(.system(size:11,weight:.semibold)).foregroundStyle(HikTheme.text)
                    Label(T(model.server),systemImage:model.online ? "circle.fill" : "circle")
                        .font(.system(size:10,weight:.medium))
                        .foregroundStyle(model.online ? HikTheme.cyan : HikTheme.muted)
                }.padding(11).frame(maxWidth:.infinity,alignment:.leading)
                 .restrainedGlass(HikTheme.cyan,radius:13)
            }.padding(15)
             .background(HikTheme.rail)
             .frame(minWidth:184,idealWidth:220,maxWidth:224,maxHeight:.infinity)
    }
    private var workspace: some View {
            VStack(spacing: 0) {
                header
                    .background {
                        LinearGradient(colors:[.white.opacity(0.052),.clear],startPoint:.top,endPoint:.bottom)
                    }
                Rectangle().fill(HikTheme.edge).frame(height:1).padding(.horizontal,25)
                if model.online, !model.engineBusy, case .cpu(let reason) = model.executionMode {
                    VStack(alignment:.leading,spacing:6) {
                        Label(reason.message,systemImage:"exclamationmark.triangle").font(.caption.weight(.medium)).fixedSize(horizontal:false,vertical:true)
                        Button(T("Auf GPU neu starten")) { Task { await model.start(retryGPU:true) } }
                            .buttonStyle(.bordered).disabled(model.active != nil || model.engineBusy)
                            .help(T("Andere llama-server-Prozesse werden nicht beendet. Bei einem Konflikt bleibt der CPU-Modus aktiv."))
                    }.foregroundStyle(.orange).frame(maxWidth:.infinity,alignment:.leading).padding(10)
                        .background(.orange.opacity(0.08),in:RoundedRectangle(cornerRadius:10)).padding(.horizontal,compact ? 12 : 22)
                }
                if let error = model.error {
                    HStack(alignment:.top) {
                        Label(error,systemImage:"exclamationmark.triangle").font(.callout)
                        Spacer()
                        Button { model.error = nil } label: { Image(systemName:"xmark") }
                            .buttonStyle(.plain).accessibilityLabel(T("Meldung schließen"))
                    }.foregroundStyle(.orange).padding(10)
                     .background(.orange.opacity(0.08),in:RoundedRectangle(cornerRadius:10)).padding(.horizontal,22)
                }
                if let turns = model.selected?.turns, !turns.isEmpty {
                    transcript(turns)
                    generationStatus
                    composer(expanded:false)
                        .frame(maxWidth:720).padding(.horizontal,27).padding(.top,8).padding(.bottom,17)
                        .frame(maxWidth:.infinity)
                } else {
                    WorkspaceWelcome(area:model.area,openModels:{ model.showingModels = true },
                                     seed:seedPrompt,composer:composer(expanded:true))
                        .id(model.area).transition(panelTransition)
                }

            }
            .background {
                if reduceTransparency { HikTheme.ink }
                else {
                    LinearGradient(colors:[accent.opacity(0.065),HikTheme.ink.opacity(0.055),HikTheme.ink.opacity(0.26)],
                                   startPoint:.topTrailing,endPoint:.bottomLeading)
                        .ignoresSafeArea(.container,edges:[.top,.bottom,.trailing])
                        .allowsHitTesting(false)
                }
            }
            .frame(minWidth:0,maxWidth:.infinity,maxHeight:.infinity)
    }
    private func seedPrompt(_ prompt: String) {
        if model.input.isEmpty { model.input = prompt }
        composerFocused = true
    }
    private var displayedDevice: MacDeviceEvidence { model.online && !model.engineBusy ? model.deviceEvidence : .unknown }
    private var header: some View {
        HStack(spacing:compact ? 5 : 8) {
            Menu {
                Button { model.use(nil) } label: {
                    if model.chosen == nil { Label("Qwen4 · 35B-A3B",systemImage:"checkmark") }
                    else { Text("Qwen4 · 35B-A3B") }
                }
                ForEach(model.hub.library) { item in
                    Button { model.use(item) } label: {
                        if model.chosen?.id == item.id { Label(item.title,systemImage:"checkmark") }
                        else { Text(item.title) }
                    }
                }
                Divider()
                Button(T("llama.cpp Engine …")) { layout.runtimeNotice = (try? LlamaRuntime.serverURL().path) ?? T("Keine ausführbare Engine gefunden"); layout.showRuntime = true }
                Button(T("Modelle entdecken"),systemImage:"square.stack.3d.up") { model.showingModels = true }
            } label: {
                Label(model.displayModel,systemImage:"cpu").font(.system(size:12,weight:.medium)).lineLimit(1)
            }.menuStyle(.borderlessButton).fixedSize(horizontal:false,vertical:true)
             .padding(.horizontal,10).padding(.vertical,6)
             .background(HikTheme.ink.opacity(0.45),in:Capsule())
             .overlay { Capsule().strokeBorder(HikTheme.edge).allowsHitTesting(false) }
             .accessibilityLabel(T("Modell wählen") + ": " + model.displayModel)
             .help(T("Modell wählen"))
             .disabled(model.engineBusy || model.active != nil)
             .layoutPriority(1)
            Text(displayedDevice.compactLabel)
                .font(.system(size:11,weight:.semibold)).lineLimit(1).fixedSize()
                .foregroundStyle(displayedDevice.isGPU ? HikTheme.mint : displayedDevice.usesCPU ? .orange : HikTheme.muted)
                .accessibilityLabel(displayedDevice.compactLabel).help(displayedDevice.label)
                .layoutPriority(2)
            Spacer(minLength:compact ? 0 : 5)
            Button { hardwarePopover.visible.toggle() } label: {
                Image(systemName:"gauge.with.dots.needle.67percent").foregroundStyle(HikTheme.cyan)
            }.buttonStyle(.borderless)
                .help(T("Hardware-Monitor")).accessibilityLabel(T("Hardware-Monitor"))
                .popover(isPresented:$hardwarePopover.visible,arrowEdge:.bottom) { HardwareMonitor(model:model) }
            if !railVisible {
                Image(systemName:model.online ? "circle.fill" : "circle")
                    .font(.system(size:8)).foregroundStyle(model.online ? HikTheme.cyan : HikTheme.muted)
                    .help(T(model.server)).accessibilityLabel(T(model.server))
            }
            HStack(spacing:8) {
                if model.engineBusy {
                    ProgressView().controlSize(.small).accessibilityLabel(T(model.server))
                } else {
                    Image(systemName:"power").foregroundStyle(model.online ? accent : HikTheme.muted)
                        .accessibilityHidden(true)
                }
                Text(T(model.engineBusy ? model.server : (model.online ? "An" : "Aus")))
                    .font(.system(size:12,weight:.medium)).foregroundStyle(model.online ? accent : HikTheme.muted)
                    .lineLimit(1)
                Toggle(isOn:Binding(
                    get:{ model.starting || (model.online && !model.stopping) },
                    set:{ enabled in
                        guard !model.engineBusy else { return }
                        Task {
                            if enabled { await model.start() }
                            else { await model.stopModel() }
                        }
                    }
                )) { Text(T(model.online ? "Modell stoppen" : "Modell starten")) }
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
                    .tint(accent).disabled(model.engineBusy || model.active != nil)
                    .accessibilityLabel(T(model.online ? "Modell stoppen" : "Modell starten"))
                    .help(model.online ? T("Lokalen Server beenden und Arbeitsspeicher freigeben") : T("Modell starten"))
            }.padding(.horizontal,compact ? 4 : 10).padding(.vertical,4)
        }.padding(.horizontal,compact ? 10 : 23).padding(.vertical,14)
    }
    private var inferenceSettings: some View {
        VStack(alignment:.leading,spacing:12) {
            Label(T("Modelleinstellungen"),systemImage:"slider.horizontal.3").font(.headline)
            Text(model.displayModel).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Picker(T("Kontextgröße"),selection:Binding(get:{model.contextTokens},set:{ value in Task { await model.setContext(value) } })) {
                ForEach(model.contextOptions,id:\.self) { value in Text(T("%@ Tokens",value.formatted())).tag(value) }
            }.disabled(model.engineBusy || model.active != nil)
            Picker(T("Maximale Antwortlänge"),selection:Binding(get:{model.maxOutput},set:model.setMaxOutput)) {
                ForEach(InferenceLimits.responses,id:\.self) { value in Text(value == 0 ? T("Automatisch") : T("%@ Tokens",value.formatted())).tag(value) }
            }
            Text(T("Mehr Kontext braucht mehr RAM. Eine Änderung stoppt das laufende Modell und gilt ab dem nächsten Start."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.padding(16).frame(width:345)
    }
    private func transcript(_ turns: [Turn]) -> some View {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 23) {
                        ForEach(turns) { turn in message(turn) }
                        Color.clear.frame(height: 1).id("tail")
                    }.frame(maxWidth: 706).padding(.horizontal, 27).padding(.vertical, 29).frame(maxWidth: .infinity)
                }
                .onChange(of: turns.count) { _,_ in
                    Task { @MainActor in
                        await Task.yield()
                        reader.scrollTo("tail", anchor: .bottom)
                    }
                }
                .onChange(of: turns.last?.text.utf8.count) { _,_ in
                    reader.scrollTo("tail", anchor: .bottom)
                }
                .onAppear { reader.scrollTo("tail", anchor: .bottom) }
            }
    }
    private func message(_ turn: Turn) -> some View {
        let mine = turn.role == "user"
        return HStack(alignment: .top) {
            if mine { Spacer(minLength: 45) }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(mine ? T("Du") : "Hikmetgâh",systemImage:mine ? "person.crop.circle" : "sparkle")
                        .font(.system(size:11,weight:.semibold)).foregroundStyle(mine ? HikTheme.muted : accent)
                    if !mine { Spacer() }
                }
                if turn.text.isEmpty {
                    HStack { ProgressView().controlSize(.small); Text(T(model.generationPhase)).foregroundStyle(.secondary) }
                } else if !mine && !(model.active == model.selection && model.selected?.turns.last?.id == turn.id) {
                    ReplyBody(text:turn.text)
                } else {
                    Text(turn.text).textSelection(.enabled).foregroundStyle(HikTheme.text).font(.system(size:15)).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
                }
                if let id=turn.imageID {
                    if let generated=NSImage(contentsOf:ChatImageBridge.url(id)) {
                        Image(nsImage:generated).resizable().scaledToFit().frame(maxWidth:512,maxHeight:512).clipShape(RoundedRectangle(cornerRadius:12)).accessibilityLabel("Generiertes Bild")
                        Button("Bild herunterladen …") {
                            let panel=NSSavePanel();panel.allowedContentTypes=[.png];panel.nameFieldStringValue="Hikmetgah-Bild.png"
                            panel.begin { status in
                                if status == .OK,let destination=panel.url { do { try Data(contentsOf:ChatImageBridge.url(id)).write(to:destination,options:.atomic) } catch { model.error=error.localizedDescription } }
                            }
                        }.buttonStyle(.bordered)
                        Button { do {let png=try Data(contentsOf:ChatImageBridge.url(id));if !ImageClipboard.write(png:png,image:generated) { model.error="Kopieren fehlgeschlagen." }} catch {model.error=error.localizedDescription} } label: {Label("Bild kopieren",systemImage:"doc.on.doc")}.buttonStyle(.bordered)
                        if model.active == nil && !model.engineBusy && model.area == .chat {
                            VStack(alignment:.leading,spacing:6) {
                                Text("Weiter mit deinem Bild").font(.caption.weight(.semibold)).foregroundStyle(HikTheme.muted)
                                HStack {
                                    Button("Bild bearbeiten") {model.prepareImageAction(id,mode:.edit);composerFocused=true}
                                    Button("Anime-Stil") {model.prepareImageAction(id,mode:.styleTransfer,prompt:"Wandle Bild 1 in eine Anime-Illustration um. Erhalte Motiv, Pose und Bildaufbau.",immediately:true)}
                                    if PictureSuperResolution.available(),let png=try? Data(contentsOf:ChatImageBridge.url(id)),let (w,h)=PictureSuperResolution.dimensions(png),w<=1024,h<=1024 {
                                        Button("Upscale 4×") {model.prepareImageAction(id,mode:.upscale,immediately:true)}
                                    }
                                }.buttonStyle(.bordered)
                                Menu("Weitere Bildaktionen") {
                                    Button("Aquarell") {model.prepareImageAction(id,mode:.styleTransfer,prompt:"Wandle Bild 1 in ein Aquarell um, ohne das Motiv zu verändern.",immediately:true)}
                                    Button("Ölgemälde") {model.prepareImageAction(id,mode:.styleTransfer,prompt:"Male Bild 1 als Ölgemälde mit strukturierten Pinselstrichen.",immediately:true)}
                                    Button("Ausmalbild") {model.prepareImageAction(id,mode:.styleTransfer,prompt:"Erstelle aus Bild 1 ein klares Schwarzweiß-Ausmalbild ohne Schattierung oder Text.",immediately:true)}
                                    Button("Hintergrund wechseln …") {model.prepareImageAction(id,mode:.edit,prompt:"Ändere den Hintergrund zu ");composerFocused=true}
                                    Button("Objekt entfernen …") {model.prepareImageAction(id,mode:.edit,prompt:"Entferne aus Bild 1 folgendes Objekt: ");composerFocused=true}
                                    Divider()
                                    Button("A4-PDF (300 dpi) …") {exportChatPrint(id,.pdf)}
                                    Button("A4-PNG (300 dpi) …") {exportChatPrint(id,.png)}
                                }.menuStyle(.borderlessButton).fixedSize()
                            }
                        }
                    } else { Text("Gespeichertes Bild nicht verfügbar.").foregroundStyle(.secondary) }
                }
                ForEach(turn.imageWorkflow?.references ?? []) { reference in
                    if let url=reference.url,let image=NSImage(contentsOf:url) {
                        HStack(spacing:8) {Image(nsImage:image).resizable().scaledToFit().frame(width:64,height:64).clipShape(RoundedRectangle(cornerRadius:7));Text(reference.name).font(.caption).lineLimit(1)}
                    }
                }
                ForEach(turn.attachments ?? []) { file in
                    Label(file.name,systemImage:file.kind == .imageText ? "text.viewfinder" : "doc.text")
                        .font(.caption).foregroundStyle(accent).lineLimit(1)
                }
                if let metrics = turn.metrics { MetricsStrip(metrics:metrics,tint:accent) }
                if !turn.text.isEmpty {
                    let label = T(mine ? "Prompt kopieren" : "Antwort kopieren")
                    HStack(spacing:12) {
                        Button { copyReplyText(turn.text) } label: { Image(systemName:"doc.on.doc").font(.caption) }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help(label).accessibilityLabel(label)
                        if !mine && model.active == nil {
                            Button { exportReply(turn.text) } label: { Image(systemName:"square.and.arrow.down").font(.caption) }
                                .buttonStyle(.plain).foregroundStyle(.secondary).help(T("Antwort exportieren")).accessibilityLabel(T("Antwort exportieren"))
                            if model.canRegenerate(turn) {
                                Button { model.regenerate(turn) } label: { Image(systemName:"arrow.clockwise").font(.caption) }
                                    .buttonStyle(.plain).foregroundStyle(.secondary).help(T("Antwort neu generieren (Original bleibt erhalten)"))
                                    .accessibilityLabel(T("Antwort neu generieren (Original bleibt erhalten)"))
                            }
                        }
                    }
                }
            }
             .padding(.horizontal,mine ? 15 : 0).padding(.vertical,mine ? 12 : 4)
             .background(mine ? accent.opacity(0.10) : .clear,in:RoundedRectangle(cornerRadius:17))
             .overlay { RoundedRectangle(cornerRadius:17).strokeBorder(mine ? accent.opacity(0.13) : .clear).allowsHitTesting(false) }
            if !mine { Spacer(minLength: 30) }
        }
    }
    @ViewBuilder private var generationStatus: some View {
        if model.active == model.selection && model.active != nil {
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Label(T(model.generationPhase),systemImage:"waveform.path").font(.caption).foregroundStyle(accent)
                    if let started=model.imageRunStarted {
                        TimelineView(.periodic(from:.now,by:1)){_ in Label("Laufzeit: \(ImageRunTime.clock(ImageRunTime.seconds(since:started)))",systemImage:"stopwatch").font(.caption.monospacedDigit()).foregroundStyle(accent)}
                    }
                }
                if let m = model.liveMetrics { MetricsStrip(metrics:m,tint:accent) }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,22).padding(.top,5)
        }
    }
    private func exportChatPrint(_ id:UUID,_ format:PicturePrint.Format) {
        let panel=NSSavePanel();panel.allowedContentTypes=[format == .pdf ? .pdf : .png];panel.nameFieldStringValue=format == .pdf ? "Hikmetgah-A4.pdf" : "Hikmetgah-A4-300dpi.png"
        panel.begin { status in
            guard status == .OK,let destination=panel.url else {return}
            Task { @MainActor in
                do { let bytes=try Data(contentsOf:ChatImageBridge.url(id));let result=try await Task.detached(priority:.utility){try PicturePrint.export(png:bytes,format:format)}.value;try result.write(to:destination,options:.atomic) }
                catch {model.error=error.localizedDescription}
            }
        }
    }
    private func exportReply(_ text: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension:"md") ?? .plainText]
        panel.nameFieldStringValue = "Hikmetgah-Antwort.md"
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            do { try Data(text.utf8).write(to:url,options:.atomic) }
            catch { model.error = error.localizedDescription }
        }
    }
    private func composer(expanded: Bool) -> some View {
        VStack(alignment:.leading,spacing:10) {
            if !model.filesForDraft.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing:7) {
                        ForEach(model.filesForDraft) { file in
                            HStack(spacing:7) {
                                Label(file.name,systemImage:file.kind == .imageText ? "text.viewfinder" : "doc.text").lineLimit(1)
                                Button { model.removeDraftFile(file.id) } label: { Image(systemName:"xmark.circle.fill") }
                                    .buttonStyle(.plain).accessibilityLabel(T("Anhang entfernen"))
                            }.font(.caption).padding(.horizontal,9).padding(.vertical,6)
                             .background(HikTheme.panel,in:Capsule())
                             .help(file.kind == .imageText ? T("Das Modell erhält nur den erkannten Text, nicht das Bild.") : file.name)
                        }
                    }
                }.scrollIndicators(.hidden)
            }
            if !model.imageReferences.isEmpty {
                HStack(spacing:8) {
                    ForEach(Array(model.imageReferences.enumerated()),id:\.element) { index,url in
                        HStack(spacing:5) {
                            if let image=NSImage(contentsOf:url) {Image(nsImage:image).resizable().scaledToFit().frame(width:52,height:52).clipShape(RoundedRectangle(cornerRadius:6))}
                            Text("Bild \(index+1)").font(.caption)
                            Button {model.removeImageReference(url)} label: {Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).accessibilityLabel("Referenzbild \(index+1) entfernen")
                        }.help(url.lastPathComponent).padding(5).background(HikTheme.panel,in:RoundedRectangle(cornerRadius:8))
                    }
                }
            }
            if let hint=model.imageHint {Text(hint).font(.caption).foregroundStyle(HikTheme.muted)}
            HStack(alignment:.top,spacing:8) {
                if expanded {
                    Image(systemName:"sparkle").foregroundStyle(accent).padding(.top,3)
                }
                TextField(model.imageMode && model.area == .chat ? model.resolvedWorkflow.inputHint : model.area.composer,text:$model.input,axis:.vertical)
                    .textFieldStyle(.plain).font(.system(size:15)).foregroundStyle(HikTheme.text)
                    .lineLimit((expanded ? 3 : 1)...7).focused($composerFocused)
                    .onKeyPress(keys:[.return],phases:.down) { press in
                        if press.modifiers.contains(.shift) { return .ignored }
                        model.send(); return .handled
                    }
            }.padding(.horizontal,5).padding(.top,3)
            HStack(spacing:9) {
                Button { model.showingFiles = true } label: {
                    Label(T("Anhängen"),systemImage:"paperclip").labelStyle(.iconOnlyIfCompact(compact)).lineLimit(1)
                }.buttonStyle(.borderless).accessibilityLabel(T("Datei anhängen"))
                 .help(T("Datei anhängen: Text, Code, PDF oder Bildtext."))
                  .disabled(model.importing || model.active != nil || model.imageMode)
                if model.area == .chat {
                    Menu {
                        ForEach(ChatImageWorkflow.allCases) { mode in
                            Button {model.chooseWorkflow(mode)} label: {if model.imageWorkflow == mode {Label(mode.title,systemImage:"checkmark")} else {Text(mode.title)}}
                        }
                    } label: {Label(model.imageMode ? model.resolvedWorkflow.title : "Bild-Workflow",systemImage:model.imageMode ? "photo.fill" : "photo").labelStyle(.iconOnlyIfCompact(compact)).lineLimit(1).foregroundStyle(model.imageMode ? HikTheme.mint : HikTheme.muted)}
                    .menuStyle(.borderlessButton).accessibilityLabel("Bild-Workflow auswählen").disabled(model.active != nil || model.engineBusy || !model.filesForDraft.isEmpty)
                    Button {model.chooseImageReferences()} label: {Image(systemName:"photo.badge.plus")}.buttonStyle(.borderless).accessibilityLabel("Referenzbilder auswählen").help("Ein oder zwei visuelle Bilder lokal anhängen, ohne OCR.").disabled(model.active != nil || model.engineBusy || !model.filesForDraft.isEmpty || model.imageReferences.count >= 2)
                }
                Rectangle().fill(HikTheme.edge).frame(width:1,height:14).accessibilityHidden(true)
                Button { model.showingInference = true } label: {
                    Label(T("Einstellungen"),systemImage:"slider.horizontal.3").labelStyle(.iconOnlyIfCompact(compact)).lineLimit(1)
                }.buttonStyle(.borderless).accessibilityLabel(T("Modelleinstellungen"))
                 .help(T("Modelleinstellungen"))
                 .popover(isPresented:$model.showingInference,arrowEdge:.top) { inferenceSettings }
                Rectangle().fill(HikTheme.edge).frame(width:1,height:14).accessibilityHidden(true)
                if model.importing { ProgressView().controlSize(.small).accessibilityLabel(T("Dateien werden gelesen …")) }
                Menu {
                    ForEach(ReasoningMode.allCases) { mode in
                        Button { model.setReasoning(mode) } label: {
                            if model.reasoning == mode { Label(mode.title,systemImage:"checkmark") }
                            else { Text(mode.title) }
                        }
                    }
                } label: { Label(model.reasoning.title,systemImage:"brain.head.profile").labelStyle(.iconOnlyIfCompact(compact)).font(.caption.weight(.medium)) }
                    .fixedSize().menuStyle(.borderlessButton)
                    .accessibilityLabel(T("Reasoning"))
                    .help(T("Denkmodus für neue Anfragen. Die Unterstützung hängt vom Modell ab."))
                Spacer(minLength:10)
                if model.active == nil {
                    Button { model.send(); composerFocused = true } label: {
                        Image(systemName: "arrow.up").font(.body.bold()).frame(width: 24, height: 21)
                    }.systemGlassButton(accent,prominent:true).disabled(model.engineBusy || !model.canSend)
                        .accessibilityLabel(T("Nachricht senden"))
                } else {
                    Button { model.stop() } label: { Label(T("Stopp"), systemImage: "stop.fill") }.buttonStyle(ConsoleButtonStyle(accent:accent))
                }
            }
        }
        .padding(.horizontal,13).padding(.vertical,10)
        .restrainedGlass(accent,radius:19,clearSurface:true,underlayOpacity:0.04)
        .overlay {
            RoundedRectangle(cornerRadius:19).strokeBorder(accent.opacity(composerFocused ? 0.27 : 0.08))
                .allowsHitTesting(false)
        }
    }
}
private struct CompactLabelStyle: LabelStyle {
    let compact: Bool
    @ViewBuilder func makeBody(configuration:Configuration) -> some View {
        if compact { configuration.icon } else { HStack(spacing:4) { configuration.icon; configuration.title } }
    }
}
private extension LabelStyle where Self == CompactLabelStyle {
    static func iconOnlyIfCompact(_ value:Bool) -> Self { .init(compact:value) }
}
@main struct QwenLokalApp: App {
    @StateObject private var model = ChatModel()
    @StateObject private var updater = AppUpdater()
    @NSApplicationDelegateAdaptor(QwenAppDelegate.self) private var lifecycle
    var body: some Scene {
        Window("Hikmetgâh", id: "qwen-local") {
            ChatWindow(model: model, updater: updater)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1000, height: 700)
        Settings { AppUpdatePane(updater:updater) }
    }
}
