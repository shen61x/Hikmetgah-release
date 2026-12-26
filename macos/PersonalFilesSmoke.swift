import Foundation
@main struct PersonalFilesSmoke {
    static func main() throws {
        precondition(PersonalFiles.searchQuery("suche nach Foto.jpg") == "Foto.jpg")
        precondition(PersonalFiles.searchQuery("suche nach /etc/passwd") == nil)
        precondition(PersonalFiles.trashRequested("Lösche eine Datei"))
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("file-tools-"+UUID().uuidString).resolvingSymlinksInPath()
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:root) }
        let file = root.appendingPathComponent("Foto.jpg")
        try Data("fixture".utf8).write(to:file)
        try Data("fixture".utf8).write(to:root.appendingPathComponent(".Foto.jpg"))
        let sub = root.appendingPathComponent("Fotos")
        try fm.createDirectory(at:sub,withIntermediateDirectories:false)
        let link = root.appendingPathComponent("Foto-link.jpg")
        try fm.createSymbolicLink(at:link,withDestinationURL:file)
        let (found,_,_,candidates) = PersonalFiles.search("foto",in:[root])
        precondition(found.count == 1 && found[0].hasSuffix("/Foto.jpg"))
        precondition(PersonalFiles.namedTrashCandidate("Lösche Foto.jpg",in:candidates) != nil)
        precondition(PersonalFiles.namedTrashCandidate("Lösche Foto",in:candidates) == nil)
        precondition(PersonalFiles.namedTrashCandidate("Lösche /etc/passwd",in:candidates) == nil)
        precondition(PersonalFiles.namedTrashCandidate("Lösche Foto.jpg",in:candidates+candidates) == nil)
        let first = try PersonalFiles.validateTrashSelection(file,allowedRoots:[root])
        precondition(first.size == 7)
        let other=root.appendingPathComponent("Bericht.pdf")
        try Data("fixture2".utf8).write(to:other)
        let second=try PersonalFiles.validateTrashSelection(other,allowedRoots:[root])
        let two=[first,second]
        precondition(PersonalFiles.namedTrashCandidates("lösche die beiden Dateien Foto.jpg und Bericht.pdf",in:two) == two)
        precondition(PersonalFiles.namedTrashCandidates("Lösche Foto.jpg und Bericht.pdf",in:two) == two)
        precondition(PersonalFiles.namedTrashCandidates("Lösche alle Dateien",in:two) == nil)
        precondition(PersonalFiles.namedTrashCandidates("Lösche Foto.jpg und fremd.txt",in:two) == nil)
        precondition(PersonalFiles.namedTrashCandidates("Lösche Foto.jpg und Bericht.pdf",in:two+[second]) == nil)

        do { _ = try PersonalFiles.validateTrashSelection(link,allowedRoots:[root]); fatalError("symlink accepted") } catch {}
        do { _ = try PersonalFiles.validateTrashSelection(sub,allowedRoots:[root]); fatalError("directory accepted") } catch {}
        do { _ = try PersonalFiles.validateTrashSelection(file,allowedRoots:[sub]); fatalError("outside root accepted") } catch {}
        do { _ = try PersonalFiles.validateTrashSelection(root.appendingPathComponent(".Foto.jpg"),allowedRoots:[root]); fatalError("hidden file accepted") } catch {}
        try Data("changed".utf8).write(to:file,options:.atomic)
        let next = try PersonalFiles.validateTrashSelection(file,allowedRoots:[root])
        precondition(next != first)
        precondition(fm.fileExists(atPath:file.path))
        print("PASS: bounded filename search, hidden/symlink exclusion, single-file validation, root restriction, changed-file rejection")
    }
}
