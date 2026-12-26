import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor final class DocumentAssistant: ObservableObject {
    @Published var selected = false
    @Published private(set) var busy = false
    @Published private(set) var source: PromptAttachment?
    @Published private(set) var analysis = ""
    @Published private(set) var output = ""
    @Published private(set) var status = ""
    @Published var error: String?
    @Published var workflow: DocumentWorkflow = .summary {
        didSet { if oldValue != workflow { output = ""; reviewed = false; complete = false } }
    }
    @Published var reviewed = false
    @Published private(set) var complete = false
    private var task: Task<Void,Never>?
    func choose() {
        guard !busy else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText,.pdf,.commaSeparatedText,UTType(filenameExtension:"md") ?? .plainText]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = true
        error = nil
        task = Task {
            defer { busy = false }
            do {
                let file = try await Task.detached(priority:.userInitiated) { try DocumentWorkflow.read(url) }.value
                try Task.checkCancellation()
                source = file; analysis = ""; output = ""; reviewed = false; complete = false; status = T("Dokument bereit")
            } catch is CancellationError { status = T("Abgebrochen") }
            catch { self.error = error.localizedDescription }
        }
    }
    func clear() {
        guard !busy else { return }
        source = nil; analysis = ""; output = ""; status = ""; error = nil; complete = false; reviewed = false
    }
    func run(drafting: Bool, model: ChatModel) {
        guard !busy, let source, model.active == nil, !model.engineBusy, !drafting || !analysis.isEmpty else { return }
        let previous = (analysis,output,complete,reviewed)
        busy = true; error = nil; complete = false; reviewed = false
        if drafting { output = "" } else { analysis = ""; output = "" }
        status = drafting ? T("Entwurf wird erstellt …") : T("Dokument wird analysiert …")
        let turns = drafting ? workflow.draft(source,analysis:analysis) : DocumentWorkflow.analysis(source)
        task = Task {
            var succeeded = false
            defer {
                if !succeeded { (analysis,output,complete,reviewed) = previous }
                busy = false
            }
            do {
                if !model.online { await model.start() }
                try Task.checkCancellation()
                guard model.online else { throw LocalError.startup(model.error ?? T("Qwen ist noch nicht erreichbar.")) }
                let endpoint = model.target
                guard endpoint.scheme == "http", endpoint.host == "127.0.0.1" else { throw LocalError.file(T("Nur ein lokaler Modellserver ist zulässig.")) }
                try await LocalQwen.stream(turns,at:endpoint,model:model.chosen == nil ? "qwen4-mac" : HubEngine.alias,reasoning:.off,replyLanguage:HikLanguage.selected.resolved,contextTokens:model.contextTokens,maxOutput:1024) { part in
                    if drafting { self.output += part } else { self.analysis += part }
                }
                try Task.checkCancellation()
                succeeded = true
                complete = drafting
                status = drafting ? T("Entwurf bereit zur Prüfung") : T("Analyse fertig")
            } catch is CancellationError {
                if drafting { output = "" } else { analysis = "" }
                status = T("Abgebrochen")
            } catch {
                if drafting { output = "" } else { analysis = "" }
                self.error = error.localizedDescription
                status = ""
            }
        }
    }
    func cancel() { task?.cancel() }
    func save() {
        guard !busy, complete, reviewed, !output.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "Hikmetgah-Entwurf.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try DocumentWorkflow.export(output,to:url); status = T("Entwurf gespeichert") }
        catch { self.error = error.localizedDescription }
    }
}

struct AgentStudio: View {
    @ObservedObject var desk: AgentDesk
    @ObservedObject var studio: DocumentAssistant
    @ObservedObject var model: ChatModel
    @ObservedObject var personal: PersonalAssistantModel
    var body: some View {
        VStack(spacing:12) {
            Picker("Bereich",selection:$desk.tab) {
                Text("Meine Agenten").tag(0)
                Text("Mac-Assistent & Dokumente").tag(1)
            }.pickerStyle(.segmented).disabled(studio.busy || personal.busy || model.active != nil || model.engineBusy)
            if desk.tab == 0 { AgentWorkspace(desk:desk,model:model) }
            else { classic }
        }.padding(18).frame(minWidth:480,maxWidth:.infinity,maxHeight:.infinity)
    }
    private var classic: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                Label(T("Lokaler Agent"),systemImage:"person.text.rectangle").font(.system(size:26,weight:.semibold)).foregroundStyle(HikTheme.text)
                HStack {
                    ConsolePill(title:model.displayModel,icon:"cpu",color:HikTheme.cyan)
                    Spacer()
                    Toggle(T("Lokaler Zugriff"),isOn:Binding(get:{personal.readAccess},set:{personal.setReadAccess($0)}))
                        .toggleStyle(.switch).controlSize(.small)
                        .disabled(studio.busy || personal.busy)
                        .help(T("Persönliche Ordner öffnen oder anzeigen, Dateiname suchen und Systemstatus in dieser Chat-Sitzung. Feste lokale Diagnosen benötigen eine separate Freigabe. Eindeutige Löschaufträge verschieben nur bekannte einzelne Dateien in den Papierkorb."))
                    Menu {
                        Button(T("Chat")) { personal.documentTab = false; personal.showPreferences = false }
                        Button(T("Gedächtnis und Werkzeuge")) { personal.documentTab = false; personal.showPreferences.toggle() }
                        Button(T("Dokumente")) { personal.documentTab = true }
                    } label: { Label(T("Optionen"),systemImage:"slider.horizontal.3") }
                    .menuStyle(.borderlessButton).disabled(studio.busy || personal.busy)
                }
                if !personal.documentTab {
                    PersonalAssistantPane(assistant:personal,model:model)
                } else {
                VStack(alignment:.leading,spacing:10) {
                    Label(T("1. Dokument auswählen"),systemImage:"doc").foregroundStyle(HikTheme.cyan)
                    HStack {
                        Button(T("Datei auswählen")) { studio.choose() }.buttonStyle(ConsoleButtonStyle(accent:HikTheme.cyan))
                        if let source = studio.source {
                            Text(source.name).lineLimit(1).foregroundStyle(HikTheme.text)
                            Button(T("Entfernen")) { studio.clear() }.buttonStyle(.borderless)
                        }
                    }.disabled(studio.busy)
                    Text(T("TXT, MD, CSV, PDF · ein Dokument · maximal 16 KB Text")).font(.caption).foregroundStyle(HikTheme.muted)
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading).restrainedGlass(HikTheme.cyan,radius:14)
                VStack(alignment:.leading,spacing:10) {
                    Label(T("2. Analyse"),systemImage:"doc.text.magnifyingglass").foregroundStyle(HikTheme.cyan)
                    Button(T("Dokument analysieren")) { studio.run(drafting:false,model:model) }
                        .buttonStyle(ConsoleButtonStyle(accent:HikTheme.cyan,solid:true))
                        .disabled(studio.source == nil || studio.busy || model.active != nil || model.engineBusy)
                    if !studio.analysis.isEmpty { Text(studio.analysis).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading).restrainedGlass(HikTheme.cyan,radius:14)
                VStack(alignment:.leading,spacing:10) {
                    Label(T("3. Entwurf erstellen"),systemImage:"list.clipboard").foregroundStyle(HikTheme.cyan)
                    Picker(T("Ausgabe"),selection:$studio.workflow) { ForEach(DocumentWorkflow.allCases) { Text($0.title).tag($0) } }
                        .pickerStyle(.menu).disabled(studio.busy)
                    Button(T("Entwurf erstellen")) { studio.run(drafting:true,model:model) }
                        .buttonStyle(ConsoleButtonStyle(accent:HikTheme.cyan,solid:true))
                        .disabled(studio.analysis.isEmpty || studio.busy || model.active != nil || model.engineBusy)
                    if !studio.output.isEmpty { Text(studio.output).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                    if studio.complete {
                        Toggle(T("Ich habe den Entwurf geprüft"),isOn:$studio.reviewed)
                        Button(T("Als neue TXT-Datei speichern")) { studio.save() }
                            .buttonStyle(ConsoleButtonStyle(accent:HikTheme.cyan)).disabled(!studio.reviewed || studio.busy)
                    }
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading).restrainedGlass(HikTheme.cyan,radius:14)
                if studio.busy {
                    HStack { ProgressView().controlSize(.small); Text(studio.status); Spacer(); Button(T("Stopp")) { studio.cancel() } }
                } else if !studio.status.isEmpty { Text(studio.status).foregroundStyle(HikTheme.mint) }
                if let error = studio.error { Label(error,systemImage:"exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled) }
                }
            }.padding(26).frame(maxWidth:740).frame(maxWidth:.infinity,alignment:.top)
        }.frame(minWidth:480,maxWidth:.infinity,maxHeight:.infinity)
    }
}
