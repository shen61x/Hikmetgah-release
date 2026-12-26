import Foundation
import Darwin

// The model is never allowed to supply filesystem paths or execute commands.
// A narrowly scoped filename search and a user-selected, single-file Trash action.
enum PersonalFiles {
    static var roots: [URL] {
        let fm = FileManager.default
        let directories: [FileManager.SearchPathDirectory] = [.downloadsDirectory,.documentDirectory,.desktopDirectory,.picturesDirectory,.musicDirectory,.moviesDirectory]
        return directories.compactMap { fm.urls(for:$0,in:.userDomainMask).first }
    }
    static func searchQuery(_ question: String) -> String? {
        let prefixes = ["suche nach ", "suche datei ", "finde die datei ", "finde datei ", "such nach ", "find file ", "search for ", "find the file "]
        let q = question.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let prefix = prefixes.first(where:{ q.lowercased().hasPrefix($0) }) else { return nil }
        let name = String(q.dropFirst(prefix.count)).trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"?\"'")))
        guard (2...128).contains(name.count), !name.contains("/"), !name.contains("\\"), !name.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) else { return nil }
        return name
    }
    static func trashRequested(_ question: String) -> Bool {
        let q = question.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:.current).trimmingCharacters(in:.whitespacesAndNewlines)
        let prefixes = ["losche ","losch ","datei loschen","verschiebe in den papierkorb","in den papierkorb ","delete file ","trash file ","move to trash "]
        return prefixes.contains(where:{ q.hasPrefix($0) })
    }
    static func search(_ needle: String, in approvedRoots: [URL] = roots) -> (matches:[String],limited:Bool,skipped:Int,candidates:[TrashSelection]) {
        let fm = FileManager.default
        var matches: [String] = [], scanned = 0, skipped = 0
        var candidates:[TrashSelection] = []
        let folded = needle.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:.current)
        for root in approvedRoots {
            guard let meta = try? root.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]), meta.isDirectory == true, meta.isSymbolicLink != true else { skipped += 1; continue }
            let base = root.standardizedFileURL
            let keys: [URLResourceKey] = [.isRegularFileKey,.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey,.isHiddenKey]
            guard let items = fm.enumerator(at:base,includingPropertiesForKeys:keys,options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{ _,_ in skipped += 1; return true }) else { skipped += 1; continue }
            for case let file as URL in items {
                if Task.isCancelled || scanned >= 10_000 || matches.count >= 50 { return (matches,true,skipped,candidates) }
                scanned += 1
                guard let info = try? file.resourceValues(forKeys:Set(keys)) else { items.skipDescendants(); skipped += 1; continue }
                if info.isSymbolicLink == true || info.isHidden == true || info.isPackage == true {
                    items.skipDescendants(); continue
                }
                if items.level >= 4 { items.skipDescendants() }
                guard info.isRegularFile == true, file.lastPathComponent.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:.current).contains(folded) else { continue }
                let relative = String(file.standardizedFileURL.path.dropFirst(base.path.count+1))
                let display = (base.lastPathComponent + "/" + relative).unicodeScalars.map{CharacterSet.controlCharacters.contains($0) ? " " : String($0)}.joined()
                matches.append(String(display.prefix(512)))
                if let candidate = try? validateTrashSelection(file,allowedRoots:approvedRoots) { candidates.append(candidate) }
            }
        }
        return (matches.sorted(),false,skipped,candidates)
    }
    struct TrashSelection: Equatable, Sendable {
        let url: URL
        let device: UInt64
        let inode: UInt64
        let size: Int64
        let modifiedSeconds: Int64
        let modifiedNanos: Int64
    }
    static func validateTrashSelection(_ selected: URL, allowedRoots: [URL] = roots) throws -> TrashSelection {
        let file = selected.standardizedFileURL
        guard file.isFileURL,
              !file.pathComponents.contains(where:{ $0.hasPrefix(".") }),
              file.resolvingSymlinksInPath() == file,
              allowedRoots.contains(where:{ root in
                  let base = root.standardizedFileURL
                  return base.resolvingSymlinksInPath() == base && file.path.hasPrefix(base.path + "/")
              }) else { throw LocalError.file(T("Wähle eine einzelne sichtbare Datei in einem persönlichen Ordner.")) }
        let meta = try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.isPackageKey])
        guard meta.isRegularFile == true, meta.isSymbolicLink != true, meta.isPackage != true else {
            throw LocalError.file(T("Ordner, Pakete und symbolische Links können hier nicht entfernt werden."))
        }
        var st = stat()
        guard lstat(file.path,&st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { throw LocalError.file(T("Die ausgewählte Datei ist nicht mehr verfügbar.")) }
        return TrashSelection(url:file,device:UInt64(st.st_dev),inode:UInt64(st.st_ino),size:Int64(st.st_size),modifiedSeconds:Int64(st.st_mtimespec.tv_sec),modifiedNanos:Int64(st.st_mtimespec.tv_nsec))
    }
    // Exact basename from the user's own message, bound to an already displayed,
    // individually identified regular file. No fuzzy matches or paths.
    static func namedTrashCandidate(_ question:String, in candidates:[TrashSelection]) -> TrashSelection? {
        let trimmed=question.trimmingCharacters(in:.whitespacesAndNewlines)
        let prefixes=["lösche ","lösch ","losche ","losch ","delete file ","trash file "]
        guard let prefix=prefixes.first(where:{trimmed.lowercased().hasPrefix($0)}) else {return nil}
        let name=String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"\"'")))
        guard !name.isEmpty,!name.hasPrefix("."),!name.contains("/"),!name.contains("\\"),!name.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) else {return nil}
        let found=candidates.filter{$0.url.lastPathComponent == name}
        return found.count == 1 ? found.first : nil
    }
    // Two explicit visible basenames are allowed in a single owner message.
    // No model-supplied paths, wildcards, bulk actions or fuzzy file deletion.
    static func namedTrashCandidates(_ question:String, in candidates:[TrashSelection]) -> [TrashSelection]? {
        if let one=namedTrashCandidate(question,in:candidates) { return [one] }
        let trimmed=question.trimmingCharacters(in:.whitespacesAndNewlines)
        let prefixes=["lösche die beiden dateien ","lösche beide dateien ","lösche die zwei dateien ","lösche die dateien ","lösche ","lösch ","losche "]
        guard let prefix=prefixes.first(where:{trimmed.lowercased().hasPrefix($0)}) else {return nil}
        let remainder=String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in:.whitespacesAndNewlines)
        guard !remainder.contains("/"),!remainder.contains("\\"),!remainder.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) else {return nil}
        let eligible=candidates.filter { candidate in
            let name=candidate.url.lastPathComponent
            return !name.hasPrefix(".") && candidates.filter{$0.url.lastPathComponent==name}.count==1
        }
        var result:[TrashSelection]? = nil
        for first in eligible {
            for second in eligible where second != first {
                let left=first.url.lastPathComponent, right=second.url.lastPathComponent
                let alternatives=[left+" und "+right, left+", "+right, "\""+left+"\" und \""+right+"\""]
                if alternatives.contains(remainder) {
                    if result != nil {return nil}
                    result=[first,second]
                }
            }
        }
        return result
    }
    // Caller must be a directly submitted owner command matching a unique cached
    // file identity, or a separately confirmed native selection.
    static func sendToTrash(_ selection: TrashSelection) throws {
        guard try validateTrashSelection(selection.url) == selection else { throw LocalError.file(T("Die Datei hat sich geändert. Bitte wähle sie erneut aus.")) }
        try FileManager.default.trashItem(at:selection.url,resultingItemURL:nil)
    }
}
