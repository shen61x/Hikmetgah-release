import Foundation
@main struct UpdateSmoke {
 @MainActor static func main() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    let desk = AgentDesk(file:dir.appendingPathComponent("test.json"))
    let m = ChatModel()
    desk.input = "öffne terminal und aktualisiere brew"
    desk.send(m)
    precondition(desk.updateRequest?.terminal == true && desk.phase.isEmpty && m.active == nil)
    desk.updateRequest = nil
    precondition(desk.chat.turns.isEmpty)
    desk.send(m)
    desk.revokeAll()
    precondition(desk.updateRequest == nil && !desk.hasGrants)
    for q in ["brew upgrade","brew update; echo test","öffne terminal und aktualisiere brew und mehr","öffne Safari und brew update"] {
        precondition(AgentDesk.UpdateRequest.parse(q,id:desk.chat.id) == nil)
    }
    desk.input = "brew update"
    desk.send(m)
    precondition(desk.updateRequest?.terminal == false)
    desk.approveUpdate(m)
    desk.revokeAll()
    try await Task.sleep(for:.milliseconds(150))
    precondition(desk.phase.isEmpty && m.active == nil && desk.chat.turns.isEmpty && desk.failure.contains("Abbruch"))
    print("PASS exact screenshot input, confirmation, cancel before dispatch, revoke, no extra commands")
 }
}
