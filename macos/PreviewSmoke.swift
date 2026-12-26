import Foundation
@main struct PreviewSmoke {
 @MainActor static func main() {
    precondition(!FileManager.default.fileExists(atPath:ChatDisk.url.path))
    let m = ChatModel()
    let a = m.selection!
    m.input = "Alpha"
    m.newChat()
    let b = m.selection!
    precondition(a != b && m.input.isEmpty)
    m.input = "Beta"
    m.selection = a
    precondition(m.input == "Alpha" && m.historyChats.count == 2)
    m.input = ""
    m.selection = b
    precondition(m.input == "Beta" && m.historyChats.count == 1)
    m.selection = a
    precondition(m.input.isEmpty)
    let c = Conversation(title:"Küche",turns:[Turn(role:"user",text:"Termin Dienstag")])
    precondition(c.matchesHistory("KÜCHE") && c.matchesHistory(" dienstag ") && !c.matchesHistory("Mittwoch"))
    print("Draft and history checks passed")
 }
}
