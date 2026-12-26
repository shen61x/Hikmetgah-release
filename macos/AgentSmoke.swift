import Foundation
@main struct AgentSmoke {
 @MainActor static func main() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    let file = dir.appendingPathComponent("Agenten.json")
    let desk = AgentDesk(file:file)
    precondition(desk.person.tool("[[STATUS]]") == nil && desk.person.tool("[[CLOCK]]") != nil)
    desk.input = "Alpha"
    desk.commit(LocalPersona(name:"Test",instructions:"Always answer with the single word LOKALTEST.",memory:"Testnotiz",clock:false))
    precondition(desk.input.isEmpty && desk.person.tool("[[CLOCK]]") == nil)
    desk.select(0,0)
    precondition(desk.input == "Alpha" && desk.person.memory.isEmpty)
    let other = AgentDesk(file:file)
    other.select(3,0)
    precondition(other.person.memory == "Testnotiz")
    print("PASS profiles, tool permissions, storage, draft isolation")
    guard CommandLine.arguments.contains("--local") else { return }
    let model = ChatModel()
    guard let local = Hub.library().first(where:{$0.firstFile.contains("Kali-Lite")}) else { fatalError("missing model") }
    model.chosen = local
    model.online = true
    other.input = "Please follow your role instruction."
    other.send(model)
    for _ in 0..<900 {
      if other.phase.isEmpty { break }
      try await Task.sleep(for:.milliseconds(100))
    }
    print("Local result:",other.failure,other.chat.turns.last?.text.prefix(160) ?? "")
    guard other.chat.turns.last?.role == "assistant",other.chat.turns.last!.text.contains("LOKALTEST") else { exit(2) }
    other.fresh()
    precondition(other.chat.turns.isEmpty)
    let saved = AgentDesk(file:file)
    saved.select(3,1)
    precondition(saved.chat.turns.count == 2 && saved.people[0].sessions[0].turns.isEmpty)
    print("PASS real local response and session recovery")
 }
}
