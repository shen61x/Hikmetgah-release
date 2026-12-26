import Foundation
import AppKit
@main struct AppLaunchSmoke {
 @MainActor static func main() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:dir) }
    let file = dir.appendingPathComponent("Agenten.json")
    let desk = AgentDesk(file:file)
    desk.persist()
    let old = try JSONDecoder().decode([LocalPersona].self,from:Data(contentsOf:file))
    precondition(!old[0].allows(.terminal))
    for app in MacTarget.allCases {
        precondition(FileManager.default.fileExists(atPath:app.path))
        precondition(MacTarget.parse("Bitte öffne " + app.rawValue + "!") == app)
    }
    for q in ["öffne Terminal; echo test","öffne Terminal und Safari","open https://example.com","öffne nicht Terminal","öffne Terminal -c test","[[TERMINAL]]"] { precondition(MacTarget.parse(q) == nil) }
    let model = ChatModel()
    desk.input = "öffne den terminal"
    desk.send(model)
    precondition(desk.pending == .terminal && desk.phase.isEmpty)
    desk.pending = nil
    desk.openApp(.terminal,model:model)
    precondition(desk.phase.isEmpty && desk.chat.turns.isEmpty)
    desk.send(model)
    desk.openApp(.terminal,model:model,remember:true)
    for _ in 0..<100 {
      if desk.phase.isEmpty { break }
      try await Task.sleep(for:.milliseconds(100))
    }
    print("result:",desk.failure,desk.chat.turns.last?.text ?? "-")
    guard desk.chat.turns.last?.text == "Terminal geöffnet.", !NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Terminal").isEmpty else { exit(2) }
    let saved = AgentDesk(file:file)
    precondition(saved.person.allows(.terminal) && !saved.people[1].allows(.terminal))
    var p = saved.person; p.grant(.terminal,false); saved.commit(p)
    precondition(!AgentDesk(file:file).person.allows(.terminal))
    saved.revokeAll()
    precondition(!AgentDesk(file:file).hasGrants)
    saved.input = "öffne den terminal"
    saved.send(model)
    precondition(saved.pending == .terminal && saved.phase.isEmpty)
    print("PASS global revocation and renewed confirmation")
    print("PASS launch, cancel, permissions, revocation, strict input")
 }
}
