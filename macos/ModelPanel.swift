import SwiftUI
import UserNotifications
import AppKit

@MainActor final class HubModel: ObservableObject {
    let profile = RAMProfile.current
    @Published var picks: [Pick] = []
    @Published var codingPicks: [Pick] = []
    @Published var loadingPicks = false
    @Published var loadingCoding = false
    @Published var listNotice: String?
    @Published var codingNotice: String?
    private var refreshed: [Bool:Date] = [:]
    func recommend(refresh: Bool = false, coding: Bool = false) async {
        guard coding ? !loadingCoding : !loadingPicks else { return }
        func note(_ text: String?) { if coding { codingNotice = text } else { listNotice = text } }
        if let cache = Recommended.cache(profile,coding:coding) {
            if coding { codingPicks = cache.items } else { picks = cache.items }
            if !refresh && Date().timeIntervalSince(cache.writtenAt) < 600 {
                note(T("Letzte erfolgreiche Abfrage: %@.",cache.writtenAt.formatted(date:.omitted,time:.shortened)))
                return
            }
        }
        if let last = refreshed[coding], Date().timeIntervalSince(last) < 60 {
            if refresh { note(T("Die letzte Abfrage war gerade erst. Bitte warte kurz.")) }
            return
        }
        note(nil)
        if coding { loadingCoding = true } else { loadingPicks = true }
        defer { if coding { loadingCoding = false } else { loadingPicks = false } }
        let items = await Recommended.fetch(profile,coding:coding)
        if Task.isCancelled { return }
        refreshed[coding] = Date()
        if !items.isEmpty {
            if coding { codingPicks = items } else { picks = items }
            Recommended.save(items,profile:profile,coding:coding)
        } else {
            let seconds = await HubQuota.shared.remaining()
            if seconds > 0 { note(T("Hugging Face begrenzt Anfragen. Bitte in etwa %@ Sekunden erneut versuchen.",String(seconds))) }
            else { note(T("Hugging Face hat gerade keine passenden Modelle geliefert.")) }
        }
    }
    @Published var query = ""
    @Published var matches: [HubRepo] = []
    @Published var variants: [HubVariant] = []
    @Published var viewingRepo: String?
    @Published var library = Hub.library()
    @Published var downloadLocation = Hub.downloadRoot?.path ?? T("Ordner nicht verfügbar")
    func chooseDownloadLocation() {
        guard downloading == nil else { return }
        let panel=NSOpenPanel(); panel.canChooseDirectories=true; panel.canChooseFiles=false;panel.allowsMultipleSelection=false
        if panel.runModal() == .OK,let url=panel.url {
            do {try Hub.chooseDownloadRoot(url);downloadLocation=url.path;library=Hub.library();error=nil}
            catch {self.error=error.localizedDescription}
        }
    }
    func resetDownloadLocation() {
        guard downloading == nil else {return}
        UserDefaults.standard.removeObject(forKey:Hub.downloadKey);downloadLocation=Hub.root.path;library=Hub.library()
    }
    @Published private(set) var routings: [UUID:ModelTopology] = [:]
    @Published private(set) var defaultRouting: ModelTopology?
    @Published private(set) var defaultUsesLazy = false
    @Published private(set) var defaultBytes: Int64?
    func inspectRouting() async {
        let list = library
        let result = await Task.detached(priority:.utility) {
            var values: [UUID:ModelTopology] = [:]
            for item in list {
                if let profile = EmbeddedDraft.topology(item.url) { values[item.id] = profile }
            }
            var local: ModelTopology?
            var lazy = false
            var bytes: Int64?
            if let data = try? Data(contentsOf:LocalQwen.plist),
               let config = (try? PropertyListSerialization.propertyList(from:data,format:nil)) as? [String:Any],
               let args = config["ProgramArguments"] as? [String],
               let m = args.firstIndex(of:"-m"), args.indices.contains(m+1) {
                let url = URL(fileURLWithPath:args[m+1])
                local = EmbeddedDraft.topology(url)
                bytes = ModelTopology.fullWeightBytes(url)
                if let l = args.firstIndex(of:"--lazy-mode"), args.indices.contains(l+1) { lazy = args[l+1] == "on" }
            }
            return (values,local,lazy,bytes)
        }.value
        guard !Task.isCancelled else { return }
        (routings,defaultRouting,defaultUsesLazy,defaultBytes) = result
    }
    @Published var busy = false
    @Published var error: String?
    @Published var downloading: HubVariant?
    @Published var progress: Int64 = 0
    @Published var notice: String?
    private var lookup: Task<Void,Never>?
    private var ticket = UUID()
    private var transfer: Task<Void,Never>?
    func search() {
        let term = query
        guard !term.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
        viewingRepo = nil; matches = []; variants = []
        run { let found = try await Hub.search(term); try Task.checkCancellation(); self.matches = found
            if found.isEmpty { self.notice = T("Keine öffentlichen GGUF-Modelle gefunden.") } }
    }
    func open(_ repo: String) {
        viewingRepo = repo; variants = []
        run { let found = try await Hub.variants(repo); try Task.checkCancellation(); self.variants = found }
    }
    func back() {
        lookup?.cancel(); ticket = UUID()
        viewingRepo = nil; variants = []; busy = false; error = nil; notice = nil
    }
    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        lookup?.cancel()
        let current = UUID()
        ticket = current; busy = true; error = nil; notice = nil
        lookup = Task {
            defer { if self.ticket == current { self.busy = false } }
            do { try await action() }
            catch { if !Task.isCancelled && self.ticket == current { self.error = error.localizedDescription } }
        }
    }
    func fetch(_ v: HubVariant) {
        guard downloading == nil else { return }
        library = Hub.library()
        guard Hub.existing(v,library:library) == nil else { notice = T("Dieses Modell ist bereits vorhanden."); return }
        downloading = v; progress = 0; error = nil; notice = nil
        transfer = Task {
            defer { self.downloading = nil }
            do {
                let item = try await Hub.download(v) { count in
                    Task { @MainActor in
                        if self.downloading?.id == v.id { self.progress = max(self.progress,count) }
                    }
                }
                self.library = Hub.library()
                self.notice = T("%@ wurde heruntergeladen.",item.title)
            } catch {
                if Task.isCancelled { self.notice = T("Download abgebrochen.") }
                else { self.error = error.localizedDescription }
            }
        }
    }
    func cancel() { transfer?.cancel() }
}
struct ModelPanel: View {
    @ObservedObject var hub: HubModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let selected: UUID?
    let canSwitch: Bool
    let use: (SavedGGUF?) -> Void
    let remove: (SavedGGUF) -> Void
    let close: () -> Void
    @StateObject private var layout = PanelMode()
    @MainActor final class PanelMode: ObservableObject { @Published var index = 0; /* new downloads start with this context */ @Published var adviceContext = 16384; @Published var confirm: HubVariant?; @Published var modelToRemove: SavedGGUF? }
    private var index: Int { layout.index }
    private var panelAccent: Color { HikTheme.mint }
    private func modelTab(_ title: String,_ symbol: String,_ tab: Int) -> some View {
        Button { layout.index = tab } label: {
            Label(title,systemImage:symbol)
                .font(.system(size:11,weight:.semibold)).lineLimit(1)
                .frame(maxWidth:.infinity,minHeight:33)
                .foregroundStyle(index == tab ? panelAccent : HikTheme.muted)
                .background(index == tab ? HikTheme.soft : .clear,in:RoundedRectangle(cornerRadius:10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(index == tab ? .isSelected : [])
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:12) {
                Image(systemName:"square.stack.3d.up").font(.system(size:19,weight:.medium))
                    .foregroundStyle(panelAccent).frame(width:44,height:44)
                    .background(panelAccent.opacity(0.12),in:RoundedRectangle(cornerRadius:14))
                    .accessibilityHidden(true)
                VStack(alignment:.leading,spacing:4) {
                    Text(T("Modelle")).font(.system(size:25,weight:.semibold)).tracking(-0.7)
                    Text(T("Hugging Face durchsuchen. Lokal chatten.")).font(.caption).foregroundStyle(HikTheme.muted)
                }
                Spacer()
                Button(T("Fertig"),action:close).buttonStyle(ConsoleButtonStyle(accent:panelAccent)).keyboardShortcut(.cancelAction)
            }
            HStack(spacing:11) {
                Image(systemName:"memorychip").foregroundStyle(panelAccent).font(.system(size:17))
                VStack(alignment:.leading,spacing:4) {
                    Text(hub.profile.title).font(.callout.weight(.semibold))
                    Text(T("Einschätzung für %@. Berechnung nur auf diesem Mac.",AdvisorDevice.current.summary))
                        .font(.caption).foregroundStyle(HikTheme.muted).fixedSize(horizontal:false,vertical:true)
                    Text(T("MoE spart Rechenarbeit. Ob Gewichte nachgeladen werden, hängt von der Engine ab."))
                        .font(.caption2).foregroundStyle(HikTheme.muted)
                }
                Spacer(minLength:0)
                Picker(T("Kontext"),selection:$layout.adviceContext) {
                    ForEach(InferenceLimits.options(ram:hub.profile.bytes),id:\.self) { Text(String($0 / 1024) + "k").tag($0) }
                }.fixedSize().help(T("Kontextgröße für die Einschätzung. Neue Modelle starten mit 16k."))
            }.padding(11).background(HikTheme.panel,in:RoundedRectangle(cornerRadius:13))
             .overlay { RoundedRectangle(cornerRadius:13).strokeBorder(HikTheme.edge).allowsHitTesting(false) }
            HStack(spacing:4) {
                modelTab(T("Empfohlen"),"sparkles",0)
                modelTab(T("Coding"),"curlybraces",1)
                modelTab("Hugging Face","magnifyingglass",2)
                modelTab(T("Auf diesem Mac"),"internaldrive",3)
            }.padding(4).background(HikTheme.ink,in:RoundedRectangle(cornerRadius:14))
             .overlay { RoundedRectangle(cornerRadius:14).strokeBorder(HikTheme.edge).allowsHitTesting(false) }
            if let d = hub.downloading {
                VStack(alignment:.leading,spacing:5) {
                    HStack {
                        Text(hub.progress >= d.bytes ? T("Datei wird geprüft …") : (hub.progress == 0 ? T("Verbindung wird aufgebaut …") : T("Lädt: %@",d.label))).lineLimit(1)
                        Spacer()
                        Button(T("Abbrechen")) { hub.cancel() }
                    }
                    if hub.progress == 0 { ProgressView() }
                    else { ProgressView(value:min(1,Double(hub.progress)/Double(max(d.bytes,1)))) }
                    Text(T("%@ von %@",size(hub.progress),size(d.bytes))).font(.caption).foregroundStyle(.secondary)
                }.padding(11).background(HikTheme.panel.opacity(0.67),in:RoundedRectangle(cornerRadius:11))
                    .overlay { RoundedRectangle(cornerRadius:11).strokeBorder(HikTheme.edge).allowsHitTesting(false) }
            }
            if let error = hub.error { Label(error,systemImage:"exclamationmark.triangle").font(.callout).foregroundStyle(.orange).textSelection(.enabled) }
            if let notice = hub.notice { Text(notice).font(.callout).foregroundStyle(.secondary) }
            Group {
                if index < 2 { recommendations(coding:index == 1) } else if index == 2 { discover } else { local }
            }.id(index).transition(reduceMotion ? .identity : .opacity)
                .animation(reduceMotion ? nil : .easeInOut(duration:0.18),value:index)
            if !canSwitch { Text(T("Warte auf die laufende Antwort, bevor du das Modell wechselst.")).font(.caption).foregroundStyle(.secondary) }
        }.padding(23).frame(minWidth:620,idealWidth:700,minHeight:515,idealHeight:595)
            .background {
                NeuralBackdrop(tint:panelAccent,reading:true,desktopGlass:false).ignoresSafeArea()
            }
            .foregroundStyle(HikTheme.text)
            .tint(HikTheme.mint)
            .task(id:index) { if index < 2 { await hub.recommend(coding:index == 1) } }
            .task(id:hub.library.map(\.id)) { await hub.inspectRouting() }
            .alert(T("Modell entfernen?"),isPresented:Binding(get:{ layout.modelToRemove != nil },set:{ if !$0 { layout.modelToRemove = nil } }),presenting:layout.modelToRemove) { item in
                Button(T("Endgültig löschen"),role:.destructive) { remove(item) }
                Button(T("Abbrechen"),role:.cancel) {}
            } message: { item in
                Text(T("„%@“ (%@) wird mit allen Teilen endgültig gelöscht. Deine Chats bleiben erhalten.",item.title,size(item.bytes)))
            }
            .confirmationDialog(T("Großes Modell herunterladen?"),itemBinding:$layout.confirm) { choice in
                Button(T("%@ laden",size(choice.bytes))) { hub.fetch(choice) }
            }
    }
    @ViewBuilder private func recommendations(coding: Bool) -> some View {
        let picks = coding ? hub.codingPicks : hub.picks
        if coding {
            Text(T("Modelle für Code, Skripte und Fehlersuche. Läuft im Chat und ändert keine Dateien.")).font(.callout).foregroundStyle(.secondary)
        }
        if let status = coding ? hub.codingNotice : hub.listNotice {
            Text(status).font(.caption).foregroundStyle(.secondary)
        }
        if (coding ? hub.loadingCoding : hub.loadingPicks) && picks.isEmpty {
            ProgressView(T("Hugging-Face-Katalog wird geprüft …")).frame(maxWidth:.infinity,maxHeight:.infinity)
        } else if picks.isEmpty {
            VStack(spacing:8) {
                Text(coding ? T("Keine passenden Coding-Modelle geladen.") : T("Empfehlungen konnten nicht geladen werden.")).font(.headline)
                Button(T("Erneut versuchen")) { Task { await hub.recommend(coding:coding) } }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else {
            HStack {
                Text(T("%@ passende Anbieter bzw. Uploader",String(picks.count))).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { Task { await hub.recommend(refresh:true,coding:coding) } } label: { Label(T("Aktualisieren"),systemImage:"arrow.clockwise") }
            }
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    ForEach(picks) { pick in
                        let match = Hub.existing(pick.variant,library:hub.library)
                        VStack(alignment:.leading,spacing:8) {
                        HStack(alignment:.center,spacing:10) {
                            VStack(alignment:.leading,spacing:3) {
                                Text(pick.name).font(.headline)
                                Text(pick.publisherDescription).font(.caption).foregroundStyle(.secondary)
                                Text(URL(fileURLWithPath:pick.variant.label).lastPathComponent + " · " + size(pick.variant.bytes))
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                architectureInfo(pick.variant,match:match)
                            }
                            Spacer(minLength:5)
                            presenceBadge(match)
                            getButton(pick.variant,match:match)
                        }
                        AdvisorCard(advice:ModelAdvice(pick.variant,context:layout.adviceContext))
                        }
                        .padding(11).background(HikTheme.panel.opacity(0.67),in:RoundedRectangle(cornerRadius:11))
                    .overlay { RoundedRectangle(cornerRadius:11).strokeBorder(HikTheme.edge).allowsHitTesting(false) }
                    }
                }
            }.frame(maxHeight:.infinity)
            Text(coding ? T("Code-Fokus laut Hugging-Face-Metadaten oder Modellname. RAM-Passung ist kein Leistungstest.") : T("Live-Auswahl aus beliebten und gerade gefragten öffentlichen GGUF-Modellen. „Leicht“ beschreibt den Speicherbedarf, nicht die Qualität.")).font(.caption).foregroundStyle(.secondary)
        }
    }
    private func fitBadge(_ bytes: Int64) -> some View {
        let fit = hub.profile.fit(bytes)
        let tint: Color = fit == .optimal || fit == .light ? Color(red:0.52,green:0.94,blue:0.68) : fit == .tight ? Color(red:0.95,green:0.79,blue:0.47) : Color(red:1,green:0.59,blue:0.62)
        return Label(fit.title,systemImage:fit.symbol).font(.caption.weight(.medium))
            .padding(.horizontal,7).padding(.vertical,4)
            .foregroundStyle(tint).background(tint.opacity(0.12),in:Capsule())
            .help(fit.explanation + " " + T("Geschätzter Modellbedarf: %@ GiB.",hub.profile.estimate(bytes).formatted(.number.precision(.fractionLength(1)))))
    }
    @ViewBuilder private func architectureInfo(_ item: HubVariant, match: LocalModelPresence?) -> some View {
        let profile: ModelTopology? = {
            switch match {
            case .configured: return hub.defaultRouting
            case .managed(let model): return hub.routings[model.id]
            case nil: return nil
            }
        }()
        architectureBadge(profile ?? item.topology)
        if case .configured? = match, hub.defaultUsesLazy {
            Text(T("Nachladen bei Bedarf · aktiviert")).font(.caption2).foregroundStyle(HikTheme.muted)
        }
    }
    private func architectureBadge(_ topology: ModelTopology) -> some View {
        let tint: Color = topology.kind == .moe ? Color(red:0.44,green:0.91,blue:0.96) : topology.kind == .dense ? Color(red:0.77,green:0.64,blue:1) : .gray
        return HStack(spacing:5) {
            localBadge(topology.badge, symbol:topology.kind == .moe ? "square.stack.3d.up" :
                topology.kind == .dense ? "square.stack" : "questionmark.circle", tint:tint)
            Text(topology.explanation).font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal:false,vertical:true)
        }.help(topology.explanation)
    }
    private func localBadge(_ text: String, symbol: String, tint: Color) -> some View {
        Label(text,systemImage:symbol).font(.caption.weight(.medium))
            .padding(.horizontal,7).padding(.vertical,4)
            .foregroundStyle(tint).background(tint.opacity(0.12),in:Capsule())
    }
    @ViewBuilder private func presenceBadge(_ match: LocalModelPresence?) -> some View {
        if match != nil { localBadge(T("Bereits vorhanden"),symbol:"checkmark.circle",tint:.green) }
    }
    @ViewBuilder private func getButton(_ item: HubVariant, match: LocalModelPresence?) -> some View {
        if let match {
            let installed: SavedGGUF? = {
                if case .managed(let model) = match { return model }
                return nil
            }()
            if selected == installed?.id {
                Label(T("Ausgewählt"),systemImage:"checkmark").font(.caption.weight(.medium)).foregroundStyle(HikTheme.mint)
            } else {
                Button(T("Verwenden")) { use(installed) }.disabled(!canSwitch)
            }
        } else {
            Button(T("Laden")) {
                let advice = ModelAdvice(item,context:layout.adviceContext)
                if advice.doesNotFit || advice.isTight || [.tight,.oversized].contains(hub.profile.fit(item.bytes)) { layout.confirm = item } else { hub.fetch(item) }
            }.buttonStyle(ConsoleButtonStyle(accent:HikTheme.mint)).disabled(hub.downloading != nil)
        }
    }
    private var discover: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                TextField(T("Modellname, Besitzer/Repo oder Hugging-Face-Link"),text:$hub.query)
                    .textFieldStyle(.roundedBorder).onSubmit { hub.search() }
                Button(T("Suchen")) { hub.search() }.disabled(hub.query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
            if let repo = hub.viewingRepo {
                HStack {
                    Button { hub.back() } label: { Label(T("Ergebnisse"),systemImage:"chevron.left") }
                    Text(repo).lineLimit(1).font(.callout.weight(.medium))
                    Spacer()
                }
            }
            if hub.busy {
                ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if hub.viewingRepo != nil {
                List(hub.variants) { item in
                    let match = Hub.existing(item,library:hub.library)
                    VStack(alignment:.leading,spacing:7) {
                    HStack {
                        VStack(alignment:.leading,spacing:3) {
                            Text(item.label).lineLimit(2)
                            Text(size(item.bytes) + (item.files.count > 1 ? T(" · %@ Teile",String(item.files.count)) : "")).font(.caption).foregroundStyle(.secondary)
                            architectureInfo(item,match:match)
                        }
                        Spacer()
                        presenceBadge(match)
                        getButton(item,match:match)
                    }
                    AdvisorCard(advice:ModelAdvice(item,context:layout.adviceContext))
                    }.padding(.vertical,4)
                }
            } else if hub.matches.isEmpty {
                VStack(spacing:8) {
                    Image(systemName:"arrow.down.circle").font(.system(size:28)).foregroundStyle(.secondary)
                    Text(T("Suche z. B. nach DeepSeek oder SmolLM2.")).font(.headline)
                    Text(T("Öffentliche GGUF-Modelle, ohne Hugging-Face-Konto. Zusatzdateien werden ausgeblendet.")).font(.callout).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                List(hub.matches) { repo in
                    Button { hub.open(repo.id) } label: {
                        HStack {
                            VStack(alignment:.leading,spacing:4) {
                                Text(repo.id).lineLimit(1)
                                architectureBadge(.catalog(repo.id,tags:repo.tags))
                                AdvisorCard(advice:ModelAdvice(repo,context:layout.adviceContext),compact:true)
                            }
                            Spacer(); Image(systemName:"chevron.right").foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                }
            }
        }.frame(maxHeight:.infinity)
    }
    private var local: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:8) {
                Text(T("Downloadordner für neue Sprachmodelle")).font(.caption.weight(.semibold))
                Text(hub.downloadLocation).font(.caption2).foregroundStyle(HikTheme.muted).textSelection(.enabled)
                HStack {Button(T("Ordner wählen …")) {hub.chooseDownloadLocation()};Button(T("Standard")) {hub.resetDownloadLocation()}}.disabled(hub.downloading != nil)
                Text(T("Vorhandene Modelle bleiben an ihrem bisherigen Speicherort.")).font(.caption2).foregroundStyle(HikTheme.muted)
                row("Qwen4 · 35B-A3B", detail:T("Vorhandenes Modell"), id:nil)
                ForEach(hub.library) { item in row(item.title,detail:item.repo + " · " + size(item.bytes),id:item) }
            }.frame(maxWidth:.infinity,alignment:.leading)
        }.frame(maxHeight:.infinity)
    }
    private func row(_ title: String, detail: String, id: SavedGGUF?) -> some View {
        HStack {
            VStack(alignment:.leading,spacing:3) {
                Text(title).lineLimit(2)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                architectureBadge(id.flatMap { hub.routings[$0.id] } ??
                    (id == nil ? hub.defaultRouting : nil) ?? .catalog(id.map { $0.repo + "/" + $0.label } ?? title))
                if id == nil, hub.defaultUsesLazy {
                    Text(T("Nachladen bei Bedarf · aktiviert")).font(.caption2).foregroundStyle(HikTheme.muted)
                }
            }
            Spacer()
            VStack(alignment:.trailing,spacing:4) {
                localBadge(T("Bereits vorhanden"),symbol:"checkmark.circle",tint:.green)
                if let bytes = id?.bytes ?? hub.defaultBytes { fitBadge(bytes) }
                else { localBadge(T("RAM-Passung unbekannt"),symbol:"questionmark.circle",tint:.gray) }
            }
            if selected == id?.id { Label(T("Aktiv"),systemImage:"checkmark.circle.fill").foregroundStyle(.secondary) }
            else { Button(T("Verwenden")) { use(id) }.disabled(!canSwitch) }
            if let id {
                Button { layout.modelToRemove = id } label: { Image(systemName:"trash") }
                    .buttonStyle(.borderless).accessibilityLabel(T("Modell entfernen") + ": " + id.title)
                    .help(T("Modell entfernen")).disabled(!canSwitch)
            }
        }.padding(10).background(HikTheme.panel.opacity(0.67),in:RoundedRectangle(cornerRadius:11))
                    .overlay { RoundedRectangle(cornerRadius:11).strokeBorder(HikTheme.edge).allowsHitTesting(false) }
    }
    private func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file) }
}
extension View {
    fileprivate func confirmationDialog<Item: Identifiable, Actions: View>(_ title: String, itemBinding: Binding<Item?>, @ViewBuilder actions: @escaping (Item) -> Actions) -> some View {
        self.confirmationDialog(title,isPresented:Binding(get:{ itemBinding.wrappedValue != nil },set:{ if !$0 { itemBinding.wrappedValue = nil } }),presenting:itemBinding.wrappedValue,actions: actions,message:{ _ in Text(T("Laut RAM-Schätzung kann dieses Modell langsam sein oder nicht starten. Der Download startet das Modell nicht automatisch.")) })
    }
}
@MainActor final class QwenAppDelegate: NSObject, NSApplicationDelegate {
    private var legacyLifetime: ServerLifetime?
    func applicationDidFinishLaunching(_ notification: Notification) {
        legacyLifetime = try? ServerLifetime(command:["--legacy"])
        UNUserNotificationCenter.current().delegate = PersonalReminderPresentation.shared
    }
    func applicationWillTerminate(_ notification: Notification) { HubEngine.shared.stop() }
}
