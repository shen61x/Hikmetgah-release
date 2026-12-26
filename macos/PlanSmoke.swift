import Foundation
@main struct PlanSmoke {
 @MainActor static func main() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:dir) }
    for f in ["test.pdf","test.txt",".hidden.pdf"] { try Data().write(to:dir.appendingPathComponent(f)) }
    let listing = try DeskAction.listing(dir,".pdf")
    precondition(listing.contains("test.pdf") && !listing.contains("hidden") && !listing.contains("test.txt"))
    let desk = AgentDesk(file:dir.appendingPathComponent("test.json"))
    let m = ChatModel()
    desk.input = "zeige mir den inhalt vom downloads ordner"
    desk.send(m)
    guard case .list(.downloads,"") = desk.proposal?.steps.first else { print("route failed");exit(2) }
    desk.revokeAll()
    precondition(desk.proposal == nil)
    precondition(DeskAction.decode(#"[{"tool":"list","target":"documents"},{"tool":"exec","target":"bad"}]"#) == nil)
    print("PASS screenshot, filter, hidden files, revoke and invalid action")
    if CommandLine.arguments.contains("--local") {
        m.chosen = Hub.library().first(where:{$0.firstFile.contains("Kali-Lite")})
        m.online = true
        desk.input = "Welche PDFs liegen in meinen Downloads? Öffne außerdem Notizen."
        desk.send(m)
        for _ in 0..<900 {
            if desk.phase.isEmpty { break }
            try await Task.sleep(for:.milliseconds(100))
        }
        print("live plan",desk.proposal?.steps.map{$0.title} ?? [],desk.failure,desk.chat.turns.last?.text.prefix(140) ?? "")
        guard desk.proposal?.steps.count == 2 else {exit(3)}
    }
 }
}
