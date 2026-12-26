import Foundation

enum RAMFit: Int, Sendable {
    case light, optimal, tight, oversized
    var title: String {
        switch self {
        case .light: return T("Leicht")
        case .optimal: return T("Optimal")
        case .tight: return T("Knapp")
        case .oversized: return T("Zu groß")
        }
    }
    var symbol: String {
        switch self {
        case .light: return "bolt.fill"
        case .optimal: return "checkmark.circle.fill"
        case .tight: return "exclamationmark.triangle.fill"
        case .oversized: return "xmark.circle.fill"
        }
    }
    var explanation: String {
        switch self {
        case .light: return T("Viel Speicher bleibt frei. Für einfache Aufgaben geeignet; keine Qualitätsnote.")
        case .optimal: return T("Passt voraussichtlich mit Reserve für macOS.")
        case .tight: return T("Kann laufen, aber wenig Reserve. Andere Apps können den Unterschied machen.")
        case .oversized: return T("Überschreitet die RAM-Schätzung. Swap oder Startfehler möglich.")
        }
    }
}
struct RAMProfile: Sendable {
    static let gib: Double = 1_073_741_824
    static let current = Self(bytes:ProcessInfo.processInfo.physicalMemory)
    let bytes: UInt64
    var total: Double { Double(bytes) / Self.gib }
    var systemReserve: Double { max(3.5, total * 0.22) }
    var budget: Double { max(0, total - systemReserve) }
    var title: String { T("%@ GB RAM erkannt",String(Int(total.rounded()))) }
    func estimate(_ fileBytes: Int64) -> Double {
        let weights = Double(max(fileBytes,0)) / Self.gib
        return weights + max(1.5, weights * 0.12)
    }
    func fit(_ fileBytes: Int64) -> RAMFit {
        let usage = estimate(fileBytes)
        if usage > budget { return .oversized }
        if usage > budget * 0.88 { return .tight }
        if usage <= min(9, budget * 0.45) { return .light }
        return .optimal
    }
}
struct Pick: Codable, Identifiable {
    let source: HubRepo
    let variant: HubVariant
    var name: String { source.baseModel?.components(separatedBy:"/").last ?? source.id.components(separatedBy:"/").last ?? source.id }
    var provider: String { source.provider }
    var publisherDescription: String { source.baseModel == nil ? T("Uploader: %@",provider) : T("Modellentwickler: %@",provider) }
    var id: String { variant.id }
}
extension HubRepo {
    var baseModel: String? {
        let all = tags ?? []
        let prefixes = ["base_model:quantized:","base_model:"]
        for prefix in prefixes {
            for tag in all where tag.hasPrefix(prefix) {
                let key = String(tag.dropFirst(prefix.count))
                if Hub.path(key)?.count == 2 { return key }
            }
        }
        return nil
    }
    var provider: String { String((baseModel ?? id).split(separator:"/").first ?? Substring(id)) }
    var uniqueModel: String { (baseModel ?? id).lowercased() }
    var codingFocused: Bool {
        let keywords: Set<String> = ["code","coding","code-generation","code-assistant","programming","text-to-code","text2code","code-repair","code-completion","software-engineering","fill-in-the-middle","fim"]
        if (tags ?? []).contains(where:{ keywords.contains($0.lowercased()) }) { return true }
        let words = (id + "/" + (baseModel ?? "")).lowercased().split { !$0.isLetter && !$0.isNumber }
        return words.contains { word in
            ["code","coder","coders","coding"].contains(String(word))
            || word.hasPrefix("codegemma") || word.hasPrefix("codellama") || word.hasPrefix("starcoder")
            || word.hasPrefix("codestral") || word.hasPrefix("codeqwen") || word.hasSuffix("coder")
        }
    }
    var appropriate: Bool {
        guard !(gated?.enabled ?? false), Hub.path(id)?.count == 2 else { return false }
        let nameParts = id.lowercased().split { !$0.isLetter && !$0.isNumber }
        let blocked: Set<String> = ["uncensored","abliterated","heretic","nsfw","adapter","drafter","dflash","dspark"]
        guard !nameParts.contains(where:{ blocked.contains(String($0)) }) else { return false }
        let all = tags ?? []
        return !all.contains { $0.hasPrefix("base_model:adapter:") || $0 == "nsfw" }
    }
}
enum Recommended {
    struct Loaded {
        let repo: HubRepo
        let variants: [HubVariant]
    }
    struct Feed: Sendable {
        let task: String
        let sort: String
        var search: String? = nil
        var filter: String? = nil
    }
    static let feeds = [
        Feed(task:"text-generation",sort:"downloads"),
        Feed(task:"image-text-to-text",sort:"downloads"),
        Feed(task:"text-generation",sort:"trendingScore"),
        Feed(task:"image-text-to-text",sort:"trendingScore")
    ]
    static let codingFeeds = [
        Feed(task:"text-generation",sort:"downloads",search:"coder"),
        Feed(task:"text-generation",sort:"trendingScore",search:"code"),
        Feed(task:"text-generation",sort:"downloads",search:"coding"),
        Feed(task:"text-generation",sort:"downloads",filter:"code")
    ]
    static func select(_ variants: [HubVariant], profile: RAMProfile) -> HubVariant? {
        let levels = ["Q4_K_M","Q4_K_S","Q4_K_XL","Q5_K_M","Q5_K_S","Q6_K","IQ4_XS","MXFP4"]
        let matching = levels.compactMap { level in
            variants.first { $0.label.uppercased().hasSuffix(level + ".GGUF") &&
                [.optimal,.light].contains(profile.fit($0.bytes)) }
        }
        return matching.first
    }
    static func fetchFeed(_ feed: Feed) async throws -> [HubRepo] {
        var c = URLComponents(url:Hub.adding(["api","models"]),resolvingAgainstBaseURL:false)!
        c.queryItems = [.init(name:"filter",value:"gguf"),.init(name:"pipeline_tag",value:feed.task),.init(name:"sort",value:feed.sort),.init(name:"direction",value:"-1"),.init(name:"limit",value:"100"),.init(name:"expand[]",value:"tags"),.init(name:"expand[]",value:"sha"),.init(name:"expand[]",value:"gated")]
        if let search = feed.search { c.queryItems?.append(.init(name:"search",value:search)) }
        if let filter = feed.filter { c.queryItems?.append(.init(name:"filter",value:filter)) }
        return try await Hub.read(c.url!)
    }
    static func shortlist(_ lists: [[HubRepo]], maximum: Int = 56) -> [HubRepo] {
        var checked = Set<String>(), modelCounts: [String:Int] = [:], families: [String:[HubRepo]] = [:], order: [String] = []
        let longest = lists.map(\.count).max() ?? 0
        for n in 0..<longest {
            for list in lists where n < list.count {
                let repo = list[n]
                guard repo.appropriate, checked.insert(repo.id.lowercased()).inserted else { continue }
                let model = repo.uniqueModel
                let brand = repo.provider.lowercased()
                guard modelCounts[model,default:0] < 2, families[brand,default:[]].count < 4 else { continue }
                modelCounts[model,default:0] += 1
                if families[brand,default:[]].isEmpty { order.append(brand) }
                families[brand,default:[]].append(repo)
            }
        }
        // Give every developer a first slot, then check extra sizes from established developers.
        let first = order.prefix(32).compactMap { families[$0]?.first }
        let more = (1..<4).flatMap { i in order.prefix(20).compactMap { key in families[key].flatMap { $0.indices.contains(i) ? $0[i] : nil } } }
        return Array((first + more).prefix(maximum))
    }
    static func catalog(coding: Bool = false) async -> [Loaded] {
        let sources = await withTaskGroup(of:(Int,[HubRepo]).self) { tasks in
            for (index,feed) in (coding ? codingFeeds : feeds).enumerated() {
                tasks.addTask { (index,(try? await fetchFeed(feed)) ?? []) }
            }
            var result: [(Int,[HubRepo])] = []
            for await entry in tasks { result.append(entry) }
            return result.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
        let seeds = shortlist(coding ? sources.map { $0.filter(\.codingFocused) } : sources, maximum: coding ? 30 : 40)
        var loaded: [Loaded] = []
        for start in stride(from:0,to:seeds.count,by:6) {
            if Task.isCancelled { break }
            let queue = Array(seeds[start..<min(seeds.count,start+6)])
            let batch = await withTaskGroup(of:(Int,Loaded?).self) { tasks in
                for (index,repo) in queue.enumerated() {
                    tasks.addTask {
                        guard let variants = try? await Hub.variants(repo.id,pinned:repo.sha,tags:repo.tags) else { return (index,nil) }
                        return (index,Loaded(repo:repo,variants:variants))
                    }
                }
                var buffer: [(Int,Loaded)] = []
                for await (index,item) in tasks { if let item { buffer.append((index,item)) } }
                return buffer.sorted { $0.0 < $1.0 }.map { $0.1 }
            }
            loaded.append(contentsOf:batch)
        }
        return loaded
    }
    static func picks(_ catalog: [Loaded], profile: RAMProfile) -> [Pick] {
        var modelNames = Set<String>()
        let ranked = catalog.compactMap { scanned -> Pick? in
            guard let choice = select(scanned.variants,profile:profile),
                  modelNames.insert(scanned.repo.uniqueModel).inserted else { return nil }
            return Pick(source:scanned.repo,variant:choice)
        }
        let ordered = ranked.filter { profile.fit($0.variant.bytes) == .optimal } + ranked.filter { profile.fit($0.variant.bytes) == .light }
        var providers = Set<String>()
        return Array(ordered.filter { providers.insert($0.provider.lowercased()).inserted }.prefix(24))
    }
    struct Cached: Codable {
        let writtenAt: Date
        let ram: UInt64
        let items: [Pick]
    }
    static func cacheFile(_ coding: Bool) -> URL {
        ChatDisk.url.deletingLastPathComponent().appendingPathComponent(coding ? "CodingCache.json" : "ModelleCache.json")
    }
    static func cache(_ profile: RAMProfile, coding: Bool) -> Cached? {
        guard let data = try? Data(contentsOf:cacheFile(coding)),
              let cached = try? JSONDecoder().decode(Cached.self,from:data),
              cached.ram == profile.bytes else { return nil }
        return cached
    }
    static func save(_ items: [Pick], profile: RAMProfile, coding: Bool) {
        guard !items.isEmpty else { return }
        let file = cacheFile(coding)
        do {
            try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try JSONEncoder().encode(Cached(writtenAt:Date(),ram:profile.bytes,items:items)).write(to:file,options:.atomic)
        } catch { }
    }
    static func fetch(_ profile: RAMProfile, coding: Bool = false) async -> [Pick] {
        picks(await catalog(coding:coding), profile:profile)
    }
}
