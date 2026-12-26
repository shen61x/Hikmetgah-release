import Foundation
@main struct DocumentWorkflowSmoke {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("document-workflow-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        let source = root.appendingPathComponent("meeting.txt")
        let bytes = Data("Meeting: Tuesday. Bring the agenda. Nina prepares the notes.".utf8)
        try bytes.write(to:source)
        let doc = try DocumentWorkflow.read(source)
        precondition(doc.text.contains("Tuesday"))
        precondition(DocumentWorkflow.analysis(doc).count == 1)
        precondition(DocumentWorkflow.summary.draft(doc,analysis:"Tuesday meeting").first?.attachments?.count == 2)
        let destination = root.appendingPathComponent("draft.txt")
        try DocumentWorkflow.export("Meeting notes",to:destination)
        let saved = try String(contentsOf:destination,encoding:.utf8)
        precondition(saved == "Meeting notes")
        do { try DocumentWorkflow.export("Overwrite",to:destination); fatalError("overwrite accepted") } catch {}
        let after = try Data(contentsOf:source)
        precondition(after == bytes)
        let link = root.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at:link,withDestinationURL:source)
        do { _ = try DocumentWorkflow.read(link); fatalError("symlink accepted") } catch {}
        let invalid = root.appendingPathComponent("file.sh")
        try bytes.write(to:invalid)
        do { _ = try DocumentWorkflow.read(invalid); fatalError("script type accepted") } catch {}
        let huge = root.appendingPathComponent("big.txt")
        try Data(repeating:65,count:16001).write(to:huge)
        do { _ = try DocumentWorkflow.read(huge); fatalError("large content accepted") } catch {}
        print("PASS: file reading, fixed workflow, safe export, no overwrite, original preserved, symlink rejection, type rejection, size limit")
    }
}
