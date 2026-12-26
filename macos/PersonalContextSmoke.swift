import Foundation
@main struct PersonalContextSmoke {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("profile-test-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let local = root.appendingPathComponent("profile.txt")
        try PersonalContext.store("Mag kurze Besprechungen.",to:local)
        let read = try PersonalContext.load(local)
        precondition(read == "Mag kurze Besprechungen.")
        let mode = try FileManager.default.attributesOfItem(atPath:local.path)[.posixPermissions] as! NSNumber
        precondition(mode.intValue == 0o600)
        let hermes = root.appendingPathComponent("USER.md")
        try Data("Bevorzugt Deutsch.".utf8).write(to:hermes)
        let note = try PersonalContext.readHermesNotes(hermes)
        precondition(note == "Bevorzugt Deutsch.")
        precondition(try! PersonalContext.load(local) == read)
        do { try PersonalContext.store(String(repeating:"x",count:4097),to:local); fatalError("oversized profile") } catch {}
        precondition(try! PersonalContext.load(local) == read)
        let status = PersonalContext.status()
        precondition(!status.isEmpty)
        let noStatus = PersonalContext.prompt("Plan a family picnic",profile:read,status:"")
        precondition(noStatus.attachments?.count == 1)
        let withStatus = PersonalContext.prompt("Wie viel Speicher habe ich?",profile:read,status:status)
        precondition(withStatus.attachments?.count == 2)
        print("PASS: user-approved profile, private file permissions, explicit Hermes text import, size limit, approved status data only")
    }
}
