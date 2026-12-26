import Foundation

// A single narrowly bounded read-only capability, no model-selected filesystem path.
enum DownloadsInventory {
    static func requested(_ question: String) -> Bool {
        let q = question.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:.current)
        let hasFolder = q.contains("download") || q.contains("downlaod") || q.contains("dowlonad") || q.contains("downlod") || q.contains("indirilenler")
        let verbs = ["was ist","was befindet","was liegt","was habe","was gibt","was in","was im","was alles","guck","schau","zeige","zeig","liste","inhalt","welche dateien","welche ordner","was steht","what is","what's","what files","show","list","contents","which files","neler var","ne var","goster","listele","icerik","hangi dosya"]
        let mutations = ["losch","entfern","delete","remove","ausfuhr","execute","verschieb","move","umbenenn","rename","hochlad","upload","versend","send","kopier","copy","offne","open","sil","tasi","calistir"]
        return hasFolder && verbs.contains(where:{q.contains($0)}) && !mutations.contains(where:{q.contains($0)})
    }
    static func readDownloads() throws -> String { try snapshot().text }
    static func snapshot() throws -> (text:String,paths:[URL]) {
        guard let url = FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask).first else {
            throw LocalError.file(T("Downloads-Ordner nicht verfügbar."))
        }
        let (paths,more) = try visiblePaths(in:url)
        let names = displayNames(paths)
        if names.isEmpty { return (T("Der Downloads-Ordner enthält keine sichtbaren Einträge."),[]) }
        let text = T("Downloads · nur sichtbare Einträge der obersten Ebene") + "\n" + names.map{"• "+$0}.joined(separator:"\n") + (more ? "\n"+T("Weitere Einträge vorhanden (Anzeige auf 100 begrenzt).") : "")
        return (text,paths)
    }
    // Path is internal and used in production only with the OS-provided Downloads URL.
    static func visibleNames(in directory: URL) throws -> ([String],Bool) {
        let (paths,more) = try visiblePaths(in:directory)
        return (displayNames(paths),more)
    }
    static func visiblePaths(in directory: URL) throws -> ([URL],Bool) {
        let meta = try directory.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard meta.isDirectory == true, meta.isSymbolicLink != true else { throw LocalError.file(T("Downloads-Ordner nicht verfügbar.")) }
        let fm = FileManager.default
        let paths = try fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:[],options:[.skipsHiddenFiles,.skipsSubdirectoryDescendants])
        return (Array(paths.prefix(100)),paths.count > 100)
    }
    static func displayNames(_ paths:[URL]) -> [String] {
        paths.map { url in
            String(url.lastPathComponent.unicodeScalars.map { scalar in
                CharacterSet.controlCharacters.contains(scalar) ? " " : String(scalar)
            }.joined().prefix(240))
        }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

// Only fixed, OS-provided personal folders; never arbitrary paths or commands.
enum PersonalFolder: CaseIterable {
    case downloads, documents, desktop, pictures, music, movies
    var directory: FileManager.SearchPathDirectory {
        switch self {
        case .downloads: return .downloadsDirectory
        case .documents: return .documentDirectory
        case .desktop: return .desktopDirectory
        case .pictures: return .picturesDirectory
        case .music: return .musicDirectory
        case .movies: return .moviesDirectory
        }
    }
    var label: String {
        switch self {
        case .downloads: return "Downloads"
        case .documents: return T("Dokumente")
        case .desktop: return T("Schreibtisch")
        case .pictures: return T("Bilder")
        case .music: return T("Musik")
        case .movies: return T("Filme")
        }
    }
    private var names: [String] {
        switch self {
        case .downloads: return ["downloads", "download", "downlaods", "dowlonads", "indirilenler"]
        case .documents: return ["dokumente", "documents"]
        case .desktop: return ["desktop", "schreibtisch"]
        case .pictures: return ["bilder", "pictures"]
        case .music: return ["musik", "music"]
        case .movies: return ["filme", "movies", "videos"]
        }
    }
    static func parse(_ raw: String, opening: Bool) -> Self? {
        let normalized=raw.folding(options:[.caseInsensitive,.diacriticInsensitive],locale:.current)
            .trimmingCharacters(in:.whitespacesAndNewlines.union(CharacterSet(charactersIn:"!?.")))
            .replacingOccurrences(of:"-",with:" ")
        let q=normalized.split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
        let verbs = opening ? ["offne", "offne bitte", "bitte offne", "open", "open my", "offne mir", "offne meinen", "offne meine", "offne den", "offne den ordner", "offne mir den", "offne bitte den", "offne nochmal", "zeige im finder", "offne im finder"] : ["zeige", "zeige mir", "zeige den", "zeige mir den", "liste", "liste meinen", "liste den", "zeige meine", "was ist in", "was ist im", "inhalt von", "list", "show"]
        for folder in allCases {
            for name in folder.names {
                for verb in verbs {
                    if [verb+" "+name,verb+" "+name+" ordner",verb+" "+name+" auf",verb+" "+name+" an",verb+" "+name+" im finder"].contains(q) {return folder}
                }
            }
        }
        return nil
    }
    func url() throws -> URL {
        guard let url=FileManager.default.urls(for:directory,in:.userDomainMask).first else {throw LocalError.file(T("Ordner nicht verfügbar."))}
        let normalized=url.standardizedFileURL
        let meta=try normalized.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        guard meta.isDirectory == true, meta.isSymbolicLink != true, normalized.resolvingSymlinksInPath() == normalized else {throw LocalError.file(T("Ordner nicht verfügbar."))}
        return normalized
    }
    func snapshot() throws -> (text:String,paths:[URL]) {
        let (paths,more)=try DownloadsInventory.visiblePaths(in:url())
        let names=DownloadsInventory.displayNames(paths)
        return (label+" · "+T("sichtbare Einträge der obersten Ebene")+"\n"+(names.isEmpty ? T("Keine sichtbaren Einträge.") : names.map{"• "+$0}.joined(separator:"\n"))+(more ? "\n"+T("Weitere Einträge vorhanden (Anzeige auf 100 begrenzt).") : ""),paths)
    }
}
