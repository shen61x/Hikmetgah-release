import SwiftUI
import AppKit
import UniformTypeIdentifiers
import UserNotifications

@MainActor final class PersonalAssistantModel: ObservableObject {
    @Published var documentTab = false
    @Published var showPreferences = false
    // Session-scoped local permission for fixed folder listing/opening and hardware status.
    // Never permits arbitrary execution or model-selected actions.
    @Published private(set) var readAccess = false
    private var lastFileCandidates:[PersonalFiles.TrashSelection] = []
    func setReadAccess(_ enabled:Bool) {
        guard !busy,!pendingInventory,!pendingStatusQuestion else { return }
        readAccess=enabled
        if !enabled { lastFileCandidates=[]; forgetSample() }
    }
    private var pendingStatusQuestion = false
    @Published var noteDraft = ""
    @Published private(set) var notes = ""
    @Published private(set) var notesReadable = true
    @Published private(set) var saved = false
    @Published var question = ""
    @Published private(set) var turns: [Turn] = []
    @Published private(set) var sample = ""
    @Published var includeSample = false
    @Published var askingStatus = false
    @Published var askingDownloads = false
    private var inventoryTurns = Set<UUID>()
    private var pendingInventory = false
    private var pendingFolder:PersonalFolder = .downloads
    @Published var busy = false
    @Published var error: String?
    private var task: Task<Void,Never>?
    private var loaded = false
    func load() {
        guard !loaded else { return }; loaded = true
        do { notes = try PersonalContext.load(); noteDraft = notes }
        catch { notesReadable = false; self.error = error.localizedDescription }
    }
    func saveNotes() {
        guard !busy, notesReadable else { return }
        do { try PersonalContext.store(noteDraft); notes = noteDraft; saved = true; error = nil }
        catch { self.error = error.localizedDescription }
    }
    func importNotes() {
        guard !busy, notesReadable else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText,UTType(filenameExtension:"md") ?? .plainText]
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { noteDraft = try PersonalContext.readHermesNotes(url); saved = false; error = nil }
        catch { self.error = error.localizedDescription }
    }
    func requestStatus(_ q: String) {
        guard !busy,!pendingInventory,!pendingStatusQuestion else { return }
        question = ""
        let turn = Turn(role:"user",text:q)
        turns.append(turn); inventoryTurns.insert(turn.id)
        pendingStatusQuestion = true
        if readAccess { replyStatus(approved:true) } else { askingStatus = true }
    }
    func replyStatus(approved: Bool) {
        if approved { collectStatus() }
        guard pendingStatusQuestion else { return }
        pendingStatusQuestion = false
        let result = Turn(role:"assistant",text:approved ? sample : T("Keine Freigabe. Der Systemstatus wurde nicht gelesen."))
        turns.append(result); inventoryTurns.insert(result.id)
    }
    func collectStatus() {
        guard !busy else { return }
        sample = PersonalContext.status()
        includeSample = false // second, separate choice to send the snapshot to local inference
    }
    func forgetSample() { sample = ""; includeSample = false }
    func resetChat() { guard !busy, !pendingInventory, !pendingStatusQuestion else { return }; turns = []; inventoryTurns = []; lastFileCandidates=[]; question = ""; readAccess=false; forgetSample() }
    func requestDownloads(_ q: String, folder:PersonalFolder = .downloads) {
        guard !busy, !pendingInventory else { return }
        question = ""
        let turn = Turn(role:"user",text:q)
        turns.append(turn); inventoryTurns.insert(turn.id)
        pendingFolder = folder
        pendingInventory = true
        if readAccess { replyDownloads(approved:true) } else { askingDownloads = true }
    }
    func replyDownloads(approved: Bool) {
        guard pendingInventory else { return }
        pendingInventory = false
        let result: String
        if approved {
            do {
                let snapshot=try pendingFolder.snapshot()
                lastFileCandidates=snapshot.paths.compactMap{try? PersonalFiles.validateTrashSelection($0)}
                result=snapshot.text
            }
            catch { result = T("Ordner konnte nicht gelesen werden: %@.",error.localizedDescription) }
        } else { result = T("Keine Freigabe. Der Ordner wurde nicht gelesen.") }
        let response = Turn(role:"assistant",text:result)
        turns.append(response); inventoryTurns.insert(response.id)
    }
    func openFolder(_ q:String, folder:PersonalFolder) {
        guard !busy,!pendingInventory,!pendingStatusQuestion else {return}
        question="";localTurn("user",q)
        do {
            let url=try folder.url()
            if !readAccess {
                let alert=NSAlert();alert.messageText=T("Ordner im Finder öffnen?")
                alert.informativeText=url.path
                alert.addButton(withTitle:T("Öffnen"));alert.addButton(withTitle:T("Abbrechen"))
                guard alert.runModal() == .alertFirstButtonReturn else {localTurn("assistant",T("Abgebrochen"));return}
            }
            guard NSWorkspace.shared.open(url) else {throw LocalError.file(T("Finder konnte den Ordner nicht öffnen."))}
            localTurn("assistant",T("Im Finder geöffnet: %@.",folder.label))
        } catch {localTurn("assistant",T("Ordner nicht geöffnet: %@.",error.localizedDescription))}
    }
    func runDiagnostic(_ q:String, diagnostic:LocalDiagnostic) {
        guard !busy,!pendingInventory,!pendingStatusQuestion else {return}
        question="";localTurn("user",q)
        let alert=NSAlert()
        alert.messageText=T("Lokale Diagnose einmalig erlauben?")
        alert.informativeText=diagnostic.label+"\n"+diagnostic.preview+"\n"+T("Nur lesen. Keine Dateien ändern, kein Netzwerk. Diese Freigabe endet nach diesem Vorgang.")
        alert.addButton(withTitle:T("Erlauben"));alert.addButton(withTitle:T("Abbrechen"))
        guard alert.runModal() == .alertFirstButtonReturn else {localTurn("assistant",T("Abgebrochen"));return}
        busy=true
        task=Task {
            defer {busy=false}
            do {
                let output=try await Task.detached(priority:.utility) {try diagnostic.read()}.value
                try Task.checkCancellation()
                localTurn("assistant",diagnostic.preview+"\n"+output)
            } catch is CancellationError {localTurn("assistant",T("Abgebrochen"))}
            catch {localTurn("assistant",T("Diagnose fehlgeschlagen: %@.",error.localizedDescription))}
        }
    }
    private func localTurn(_ role: String,_ text: String) {
        let result = Turn(role:role,text:text)
        turns.append(result); inventoryTurns.insert(result.id)
    }
    func searchFiles(_ q: String, needle: String) {
        guard !busy,!pendingInventory,!pendingStatusQuestion else { return }
        question = ""; localTurn("user",q)
        if !readAccess {
        let alert = NSAlert()
        alert.messageText = T("Dateinamen einmalig suchen?")
        alert.informativeText = T("Suchbegriff: %@. Nur sichtbare Dateinamen in Downloads, Dokumente, Schreibtisch, Bilder, Musik und Filme; keine Dateiinhalte.",needle)
        alert.addButton(withTitle:T("Erlauben"))
        alert.addButton(withTitle:T("Abbrechen"))
        guard alert.runModal() == .alertFirstButtonReturn else { localTurn("assistant",T("Keine Freigabe. Es wurde nicht gesucht.")); return }
        }
        busy = true
        task = Task {
            defer { busy = false }
            let result = await Task.detached(priority:.utility) { PersonalFiles.search(needle) }.value
            guard !Task.isCancelled else { localTurn("assistant",T("Abgebrochen")); return }
            lastFileCandidates = result.candidates
            var output = result.matches.isEmpty ? T("Keine passenden sichtbaren Dateinamen gefunden.") : T("Gefundene Dateien") + "\n" + result.matches.map{"• "+$0}.joined(separator:"\n")
            if result.limited { output += "\n" + T("Suchlimit erreicht; Ergebnis ist möglicherweise unvollständig.") }
            if result.skipped > 0 { output += "\n" + T("Einige Ordner waren nicht lesbar.") }
            localTurn("assistant",output)
        }
    }
    func chooseTrash(_ q: String) {
        guard !busy,!pendingInventory,!pendingStatusQuestion else { return }
        question = ""; localTurn("user",q)
        if let matches = PersonalFiles.namedTrashCandidates(q,in:lastFileCandidates) {
            // Validate every named entry before moving any. The owner's exact
            // submitted request is the approval, not a model action.
            do {
                for match in matches {
                    guard try PersonalFiles.validateTrashSelection(match.url) == match else {throw LocalError.file(T("Die Datei hat sich geändert. Bitte wähle sie erneut aus."))}
                }
            } catch {
                localTurn("assistant",T("Keine Datei verschoben: %@.",error.localizedDescription)); return
            }
            var completed:[String]=[]
            for match in matches {
                do {
                    try PersonalFiles.sendToTrash(match)
                    lastFileCandidates.removeAll{$0.url == match.url}
                    completed.append(match.url.lastPathComponent)
                } catch {
                    if !completed.isEmpty {localTurn("assistant",T("In den Papierkorb verschoben: %@.",completed.joined(separator:", ")))}
                    localTurn("assistant",T("Datei nicht verschoben: %@.",match.url.lastPathComponent+" · "+error.localizedDescription))
                    return
                }
            }
            localTurn("assistant",T("In den Papierkorb verschoben: %@.",completed.joined(separator:", ")))
            return
        }
        let lowered=q.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:.current).trimmingCharacters(in:.whitespacesAndNewlines)
        let interactive=["losche eine datei","datei loschen","losch eine datei","delete file","trash file"]
        guard interactive.contains(lowered) else {
            localTurn("assistant",T("Keine Datei verschoben. Nenne einen oder zwei vollständige Dateinamen aus der zuletzt angezeigten Liste; bei Mehrdeutigkeit suche erneut."))
            return
        }
        let panel = NSOpenPanel()
        panel.title = T("Wähle eine Datei für den Papierkorb")
        panel.message = T("Nur eine von dir ausgewählte Datei aus Downloads, Dokumente, Schreibtisch, Bilder, Musik oder Filme.")
        panel.directoryURL = PersonalFiles.roots.first
        panel.canChooseDirectories = false; panel.canChooseFiles = true
        panel.allowsMultipleSelection = false; panel.resolvesAliases = false
        guard panel.runModal() == .OK, let url = panel.url else { localTurn("assistant",T("Abgebrochen")); return }
        do {
            let selection = try PersonalFiles.validateTrashSelection(url)
            confirmTrash(selection)
        } catch { localTurn("assistant",T("Datei nicht verschoben: %@.",error.localizedDescription)) }
    }
    private func confirmTrash(_ selection: PersonalFiles.TrashSelection) {
        do {
            guard try PersonalFiles.validateTrashSelection(selection.url) == selection else { throw LocalError.file(T("Die Datei hat sich geändert. Bitte wähle sie erneut aus.")) }
            let alert=NSAlert()
            alert.alertStyle = .warning
            alert.messageText=T("Diese Datei in den Papierkorb verschieben?")
            alert.informativeText=selection.url.path + "\n" + T("Die Datei kann aus dem Papierkorb wiederhergestellt werden.")
            alert.addButton(withTitle:T("Abbrechen"))
            alert.addButton(withTitle:T("In Papierkorb verschieben"))
            guard alert.runModal() == .alertSecondButtonReturn else {localTurn("assistant",T("Abgebrochen"));return}
            try PersonalFiles.sendToTrash(selection)
            lastFileCandidates.removeAll{$0.url == selection.url}
            localTurn("assistant",T("In den Papierkorb verschoben: %@.",selection.url.lastPathComponent))
        } catch {localTurn("assistant",T("Datei nicht verschoben: %@.",error.localizedDescription))}
    }
    func handleTaskIntent(_ intent: PersonalTaskIntent,_ q: String) {
        question = ""; localTurn("user",q)
        do {
            switch intent {
            case .invalidReminder:
                localTurn("assistant",T("Beispiel: Erinnere mich morgen um 09:00 an den Termin. Oder: Erinnere mich am 24.12.2026 um 15:00 an den Termin. Nur zukünftige Zeitpunkte."))
            case .list:
                let open = try PersonalTasks.load().filter{ !$0.done }
                let text = open.isEmpty ? T("Keine offenen Aufgaben.") : T("Offene Aufgaben") + "\n" + open.enumerated().map { index,item in
                    "\(index+1). \(item.title)" + (item.reminder.map {" · "+PersonalTasks.format($0)} ?? "")
                }.joined(separator:"\n")
                localTurn("assistant",text)
            case .add(let title):
                var items = try PersonalTasks.load()
                let alert = NSAlert()
                alert.messageText = T("Aufgabe lokal speichern?")
                alert.informativeText = title
                alert.addButton(withTitle:T("Speichern")); alert.addButton(withTitle:T("Abbrechen"))
                guard alert.runModal() == .alertFirstButtonReturn else { localTurn("assistant",T("Abgebrochen")); return }
                items.append(.init(title:title)); try PersonalTasks.save(items)
                localTurn("assistant",T("Aufgabe gespeichert: %@.",title))
            case .finish(let number):
                var items = try PersonalTasks.load()
                let open = items.indices.filter{!items[$0].done}
                guard (1...open.count).contains(number) else { localTurn("assistant",T("Diese Aufgabennummer gibt es nicht. Zeige zuerst deine Aufgaben.")); return }
                let index = open[number-1], entry = items[index]
                let alert = NSAlert(); alert.messageText = T("Aufgabe als erledigt markieren?"); alert.informativeText = entry.title
                alert.addButton(withTitle:T("Erledigt"));alert.addButton(withTitle:T("Abbrechen"))
                guard alert.runModal() == .alertFirstButtonReturn else { localTurn("assistant",T("Abgebrochen")); return }
                items[index].done = true; try PersonalTasks.save(items)
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:[entry.notificationID])
                localTurn("assistant",T("Aufgabe erledigt: %@.",entry.title))
            case .reminder(let title, let date):
                let alert = NSAlert(); alert.messageText = T("Erinnerung lokal planen?")
                alert.informativeText = title + "\n" + PersonalTasks.format(date) + "\n" + T("Nur eine lokale macOS-Benachrichtigung, keine automatische Ausführung.")
                alert.addButton(withTitle:T("Erlauben"));alert.addButton(withTitle:T("Abbrechen"))
                guard alert.runModal() == .alertFirstButtonReturn else { localTurn("assistant",T("Abgebrochen")); return }
                let entry = PersonalTask(title:title,reminder:date)
                guard let request = PersonalTasks.notification(entry) else { return }
                busy = true
                task = Task {
                    defer { busy = false }
                    let center = UNUserNotificationCenter.current()
                    do {
                        guard try await center.requestAuthorization(options:[.alert,.sound]) else {
                            localTurn("assistant",T("Keine macOS-Mitteilungsfreigabe. Erinnerung nicht geplant.")); return
                        }
                        try Task.checkCancellation()
                        guard date > Date() else { localTurn("assistant",T("Der Zeitpunkt liegt inzwischen in der Vergangenheit.")); return }
                        try await center.add(request)
                        do {
                            var items = try PersonalTasks.load();items.append(entry);try PersonalTasks.save(items)
                        } catch { center.removePendingNotificationRequests(withIdentifiers:[entry.notificationID]); throw error }
                        localTurn("assistant",T("Erinnerung geplant: %@ · %@.",title,PersonalTasks.format(date)))
                    } catch { localTurn("assistant",T("Erinnerung nicht geplant: %@.",error.localizedDescription)) }
                }
            }
        } catch { localTurn("assistant",T("Aufgabenliste nicht geändert: %@.",error.localizedDescription)) }
    }
    func cancel() { task?.cancel() }
    func ask(_ model: ChatModel) {
        let q = question.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty, q.utf8.count <= 4000, !busy, !pendingInventory, !pendingStatusQuestion, !model.engineBusy, model.active == nil else { return }
        if let diagnostic=LocalDiagnostic.parse(q) {runDiagnostic(q,diagnostic:diagnostic);return}
        if let intent = PersonalTasks.parse(q) { handleTaskIntent(intent,q); return }
        if PersonalFiles.trashRequested(q) {
            chooseTrash(q); return
        }
        if let needle = PersonalFiles.searchQuery(q) {
            searchFiles(q,needle:needle); return
        }
        if let folder=PersonalFolder.parse(q,opening:true) {
            openFolder(q,folder:folder); return
        }
        if let folder=PersonalFolder.parse(q,opening:false) {
            requestDownloads(q,folder:folder); return
        }
        if DownloadsInventory.requested(q) {
            requestDownloads(q)
            return
        }
        let normalized = q.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:.current)
        let statusQueries = ["systemstatus","wie viel ram","wieviel ram","wie viel speicherplatz","wieviel speicherplatz","freier speicherplatz","wie viele cpu-kerne","how much ram","system status","free disk space","ne kadar ram"]
        if statusQueries.contains(where:{normalized.contains($0)}) {
            requestStatus(q)
            return
        }
        busy = true; error = nil
        let previous = Array(turns.filter{!inventoryTurns.contains($0.id)}.suffix(4)).map { Turn(role:$0.role,text:String($0.text.prefix(2000))) }
        let request = PersonalContext.prompt(q,profile:notes,status:includeSample ? sample : "")
        includeSample = false
        question = ""
        turns.append(Turn(role:"user",text:q))
        let answer = Turn(role:"assistant",text:"")
        turns.append(answer)
        task = Task {
            defer { busy = false; turns.removeAll { $0.role == "assistant" && $0.text.isEmpty } }
            do {
                if !model.online { await model.start() }
                try Task.checkCancellation()
                guard model.online else { throw LocalError.startup(model.error ?? T("Qwen ist noch nicht erreichbar.")) }
                let endpoint = model.target
                guard endpoint.scheme == "http", endpoint.host == "127.0.0.1" else { throw LocalError.file(T("Nur ein lokaler Modellserver ist zulässig.")) }
                try await LocalQwen.stream(previous+[request],at:endpoint,model:model.chosen == nil ? "qwen4-mac" : HubEngine.alias,reasoning:model.reasoning,replyLanguage:HikLanguage.selected.resolved,contextTokens:model.contextTokens,maxOutput:1024) { part in
                    guard let i = self.turns.firstIndex(where:{$0.id == answer.id}) else { return }; self.turns[i].text += part
                }
            } catch is CancellationError { }
            catch { self.error = error.localizedDescription }
        }
    }
}

struct PersonalAssistantPane: View {
    @ObservedObject var assistant: PersonalAssistantModel
    @ObservedObject var model: ChatModel
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            if assistant.showPreferences {
            VStack(alignment:.leading,spacing:10) {
                Label(T("Persönliches Gedächtnis"),systemImage:"brain.head.profile").foregroundStyle(HikTheme.cyan)
                Text(T("Speichere freiwillig Vorlieben und Notizen. Sie bleiben lokal und können später geändert werden.")).font(.caption).foregroundStyle(HikTheme.muted)
                TextEditor(text:$assistant.noteDraft).font(.system(size:12)).frame(minHeight:65,maxHeight:100)
                    .scrollContentBackground(.hidden).background(HikTheme.ink,in:RoundedRectangle(cornerRadius:8))
                    .accessibilityLabel(T("Gedächtnisnotizen")).disabled(assistant.busy || !assistant.notesReadable)
                HStack {
                    Button(T("Gedächtnis speichern")) { assistant.saveNotes() }.buttonStyle(ConsoleButtonStyle(accent:HikTheme.cyan))
                    Button(T("Hermes-Notizen importieren")) { assistant.importNotes() }.buttonStyle(.borderless)
                    Spacer()
                    if assistant.saved && assistant.noteDraft == assistant.notes { Image(systemName:"checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel(T("Gespeichert")) }
                }.disabled(assistant.busy || !assistant.notesReadable)
                Text(T("Importiert nur USER.md oder MEMORY.md als Textentwurf. Kein Hermes-Laufzeitdienst.")).font(.caption2).foregroundStyle(HikTheme.muted)
            }.padding(16).frame(maxWidth:.infinity,alignment:.leading).restrainedGlass(HikTheme.cyan,radius:14)
            VStack(alignment:.leading,spacing:10) {
                Label(T("Lokaler Zugriff"),systemImage:"lock.shield").foregroundStyle(HikTheme.cyan)
                Text(T("An: persönliche Ordner anzeigen und öffnen, Dateinamen suchen, Hardwarestatus lesen. Aus: einmalige Nachfrage. Neuer Chat nimmt die Sitzungsfreigabe zurück.")).font(.caption).foregroundStyle(HikTheme.muted)
                Text(T("Der Systemstatus liest nur RAM, CPU, freien Speicher und thermischen Zustand.")).font(.caption).foregroundStyle(HikTheme.muted)
                HStack {
                    Button(T("Systemstatus prüfen")) { if assistant.readAccess { assistant.collectStatus() } else { assistant.askingStatus = true } }.buttonStyle(ConsoleButtonStyle(accent:HikTheme.cyan)).disabled(assistant.busy)
                    Button(T("Downloads anzeigen")) { assistant.requestDownloads(T("Was ist im Downloads-Ordner?")) }.buttonStyle(ConsoleButtonStyle(accent:HikTheme.cyan)).disabled(assistant.busy)
                }
                Menu(T("Ordner öffnen")) { ForEach(PersonalFolder.allCases,id:\.self) { folder in Button(folder.label) { assistant.openFolder(T("Öffne %@",folder.label),folder:folder) } } }.disabled(assistant.busy)
                Menu(T("Systemdiagnose (Einzelfreigabe)")) { ForEach(LocalDiagnostic.allCases,id:\.self) { diagnostic in Button(diagnostic.label) { assistant.runDiagnostic(diagnostic.label,diagnostic:diagnostic) } } }.disabled(assistant.busy)
                Text(T("Nur feste Systemdiagnosen, keine frei ausführbaren Terminalbefehle. Löschen nur auf deinen konkreten Auftrag in den Papierkorb.")).font(.caption).foregroundStyle(HikTheme.muted)
                if !assistant.sample.isEmpty {
                    Text(assistant.sample).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                    Toggle(T("Status für nächste Antwort verwenden"),isOn:$assistant.includeSample).disabled(assistant.busy)
                    Button(T("Entfernen")) { assistant.forgetSample() }.buttonStyle(.borderless).disabled(assistant.busy)
                }
            }.padding(16).frame(maxWidth:.infinity,alignment:.leading).restrainedGlass(HikTheme.cyan,radius:14)
            }
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    Label(T("Persönlicher Assistent"),systemImage:"bubble.left.and.bubble.right").foregroundStyle(HikTheme.cyan)
                    Spacer()
                    Button(T("Neuer Chat")) { assistant.resetChat() }.buttonStyle(.borderless).disabled(assistant.busy)
                }
                ForEach(assistant.turns) { turn in
                    VStack(alignment:.leading,spacing:4) {
                        Text(turn.role == "user" ? T("Du") : T("Assistent")).font(.caption.weight(.semibold)).foregroundStyle(HikTheme.muted)
                        Text(turn.text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    }.padding(9).background(HikTheme.ink.opacity(0.5),in:RoundedRectangle(cornerRadius:9))
                }
                TextEditor(text:$assistant.question).frame(minHeight:55,maxHeight:100)
                    .scrollContentBackground(.hidden).background(HikTheme.ink,in:RoundedRectangle(cornerRadius:8))
                    .accessibilityLabel(T("Deine Aufgabe")).disabled(assistant.busy)
                HStack {
                    Button(T("Nachricht senden")) { assistant.ask(model) }.buttonStyle(ConsoleButtonStyle(accent:HikTheme.cyan,solid:true))
                        .disabled(assistant.busy || assistant.question.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || model.active != nil || model.engineBusy)
                    if assistant.busy { ProgressView().controlSize(.small); Button(T("Stopp")) { assistant.cancel() } }
                }
                Text(T("Dateien zuerst anzeigen oder suchen; du kannst eine oder zwei genaue Dateinamen in einem Auftrag nennen. Dateien kommen in den Papierkorb.")).font(.caption).foregroundStyle(HikTheme.muted)
                Text(T("Frag zum Beispiel: Öffne Downloads Ordner · Diagnose: Laufzeit · Suche nach Foto.jpg · Aufgabe: Einkauf planen.")).font(.caption).foregroundStyle(HikTheme.muted)
            }.padding(16).frame(maxWidth:.infinity,alignment:.leading).restrainedGlass(HikTheme.cyan,radius:14)
            .alert(T("Ordner einmalig anzeigen?"),isPresented:$assistant.askingDownloads) {
                Button(T("Abbrechen"),role:.cancel) { assistant.replyDownloads(approved:false) }
                Button(T("Erlauben")) { assistant.replyDownloads(approved:true) }
            } message: { Text(T("Nur sichtbare Namen im angefragten persönlichen Ordner lesen. Kein Inhalt, keine Änderungen, kein Netzwerk.")) }
            if let error = assistant.error { Label(error,systemImage:"exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled) }
        }.onAppear { assistant.load() }
        .alert(T("Systemstatus einmalig lesen?"),isPresented:$assistant.askingStatus) {
            Button(T("Abbrechen"),role:.cancel) { assistant.replyStatus(approved:false) }
            Button(T("Erlauben")) { assistant.replyStatus(approved:true) }
        } message: { Text(T("Nur lokale Hardware- und Speicherwerte. Keine Dateien oder Netzwerkverbindungen.")) }
    }
}
