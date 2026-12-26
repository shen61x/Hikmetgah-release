import Foundation
@main struct DownloadsInventorySmoke {
    static func main() throws {
        precondition(DownloadsInventory.requested("was ist im Downloads Ordner"))
        precondition(DownloadsInventory.requested("zeige mir den Dowlonads Ordner"))
        precondition(DownloadsInventory.requested("guck was alles im Downlaods Ordner ist"))
        precondition(DownloadsInventory.requested("welche Dateien sind in Downloads?"))
        precondition(DownloadsInventory.requested("What's in Downloads?"))
        precondition(DownloadsInventory.requested("İndirilenler klasöründe neler var?"))
        precondition(!DownloadsInventory.requested("Lösche alle Dateien im Downloads Ordner"))
        precondition(!DownloadsInventory.requested("Liste meinen Desktop auf"))
        precondition(PersonalFolder.parse("öffne Downloads Ordner",opening:true) == .downloads)
        precondition(PersonalFolder.parse("Öffne Dokumente",opening:true) == .documents)
        precondition(PersonalFolder.parse("zeige Bilder",opening:false) == .pictures)
        precondition(PersonalFolder.parse("öffne /etc",opening:true) == nil)
        precondition(PersonalFolder.parse("öffne Terminal",opening:true) == nil)
        precondition(PersonalFolder.parse("öffne Downloads und lösche alles",opening:true) == nil)
        precondition(PersonalFolder.parse("öffne Downloads; rm -rf /",opening:true) == nil)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("inventory-test-"+UUID().uuidString)
        let fm = FileManager.default
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? fm.removeItem(at:root) }
        try Data("fixture".utf8).write(to:root.appendingPathComponent("sample.txt"))
        try Data("private fixture".utf8).write(to:root.appendingPathComponent(".hidden"))
        let child = root.appendingPathComponent("subfolder")
        try fm.createDirectory(at:child,withIntermediateDirectories:false)
        try Data("fixture".utf8).write(to:child.appendingPathComponent("nested.txt"))
        let (entries,more) = try DownloadsInventory.visibleNames(in:root)
        precondition(entries == ["sample.txt","subfolder"] && !more)
        print("PASS: DE/EN/TR intent, no destructive routing, hidden entries excluded, no recursion")
    }
}
