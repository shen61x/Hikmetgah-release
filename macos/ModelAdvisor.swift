import SwiftUI
import IOKit
import Metal

/// Swift view of shared/modeladvisor.h. The estimate itself lives only in that file.
struct AdvisorDevice {
    let raw: hik_device
    let summary: String
    /// Read once, locally; nothing is stored or sent.
    static let current: AdvisorDevice = {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string",nil,&size,nil,0)
        var buffer = [CChar](repeating:0,count:max(size,1))
        sysctlbyname("machdep.cpu.brand_string",&buffer,&size,nil,0)
        let limit = MTLCreateSystemDefaultDevice().map { Double($0.recommendedMaxWorkingSetSize) / RAMProfile.gib } ?? 0
        return mac(chip:String(cString:buffer),ram:RAMProfile.current.total,metalLimit:limit,cores:gpuCores())
    }()
    static func mac(chip: String, ram: Double, metalLimit: Double = 0, cores: Int = 0) -> AdvisorDevice {
        let raw = hik_device_resolve(Int32(HIK_APPLE),chip,"",0,ram,0,metalLimit,Int32(cores),Int32(HIK_ENGINE_GPU))
        return AdvisorDevice(raw:raw,summary:chip + (cores > 0 ? " · " + T("%@ GPU-Kerne",String(cores)) : "") + " · " + String(Int(ram.rounded())) + " GB RAM")
    }
    private static func gpuCores() -> Int {
        let service = IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AGXAccelerator"))
        guard service != 0 else { return 0 }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service,"gpu-core-count" as CFString,kCFAllocatorDefault,0)
        return (value?.takeRetainedValue() as? NSNumber)?.intValue ?? 0
    }
}
struct AdvisorMeasurement: Identifiable {
    let id: Int
    let device, model, backend, build, date: String
    let dateIsSourceState: Bool
    let tokensPerSecond: Double
    let url: URL?
}
struct ModelAdvice {
    let raw: hik_advice
    let device: AdvisorDevice
    let context: Int
    /// A downloadable variant with a known file size.
    init(_ item: HubVariant, device: AdvisorDevice = .current, context: Int) {
        let topology = item.topology
        self.init(repo:item.repo,file:item.label,bytes:item.bytes,topology:topology,metadataBillions:nil,device:device,context:context)
    }
    /// A search result before a file was chosen; the estimate assumes Q4_K_M.
    init(_ repo: HubRepo, device: AdvisorDevice = .current, context: Int) {
        self.init(repo:repo.id,file:"",bytes:0,topology:.catalog(repo.id,tags:repo.tags),metadataBillions:repo.gguf?.total.map { $0 / 1e9 },device:device,context:context)
    }
    init(repo: String, file: String, bytes: Int64, topology: ModelTopology, metadataBillions: Double?, device: AdvisorDevice, context: Int) {
        let kind = topology.kind == .moe ? HIK_TOPO_MOE : topology.kind == .dense ? HIK_TOPO_DENSE : HIK_TOPO_UNKNOWN
        var target = device.raw
        raw = hik_advise(&target,repo,file,bytes,Int32(kind),topology.totalBillions ?? metadataBillions ?? 0,topology.activeBillions ?? 0,Int32(context))
        self.device = device
        self.context = context
    }
    private func at<V: BinaryInteger, C: BinaryInteger>(_ value: V, _ code: C) -> Bool { Int(value) == Int(code) }
    func has<C: BinaryInteger>(_ note: C) -> Bool { Int(raw.notes) & Int(note) != 0 }
    var doesNotFit: Bool { at(raw.level,HIK_LEVEL_NOFIT) }
    var isTight: Bool { has(HIK_NOTE_TIGHT) }
    var isMeasured: Bool { at(raw.basis,HIK_BASIS_MEASURED) }
    var hasSpeed: Bool { raw.tps_high > 0 }
    private func word<V: BinaryInteger>(_ level: V) -> String? {
        if at(level,HIK_LEVEL_FLUENT) { return T("flüssig") }
        if at(level,HIK_LEVEL_USABLE) { return T("brauchbar") }
        if at(level,HIK_LEVEL_SLOW) { return T("langsam") }
        if at(level,HIK_LEVEL_NOFIT) { return T("passt voraussichtlich nicht") }
        return nil
    }
    var verdict: String { word(raw.level).map { T("Auf deinem Gerät: %@",$0) } ?? T("Noch keine verlässliche Schätzung") }
    var symbol: String {
        if at(raw.level,HIK_LEVEL_FLUENT) { return "checkmark.circle.fill" }
        if at(raw.level,HIK_LEVEL_USABLE) { return "circle.lefthalf.filled" }
        if at(raw.level,HIK_LEVEL_SLOW) { return "tortoise.fill" }
        return doesNotFit ? "xmark.circle.fill" : "questionmark.circle"
    }
    var tint: Color {
        if at(raw.level,HIK_LEVEL_FLUENT) { return Color(red:0.52,green:0.94,blue:0.68) }
        if at(raw.level,HIK_LEVEL_USABLE) { return Color(red:0.95,green:0.79,blue:0.47) }
        if at(raw.level,HIK_LEVEL_SLOW) { return Color(red:1,green:0.66,blue:0.40) }
        return doesNotFit ? Color(red:1,green:0.59,blue:0.62) : HikTheme.muted
    }
    static func number(_ value: Double) -> String {
        hik_round(value).formatted(.number.precision(.fractionLength(value < 3 ? 1 : 0)).locale(HikLanguage.selected.locale))
    }
    static func gib(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)).locale(HikLanguage.selected.locale))
    }
    var speed: String? {
        guard hasSpeed else { return nil }
        let low = Self.number(raw.tps_low), high = Self.number(raw.tps_high)
        return T("ca. %@ Tok/s",low == high ? low : low + "–" + high)
    }
    var basis: String {
        if doesNotFit { return T("Zu wenig Speicher; keine Geschwindigkeit berechnet.") }
        if isMeasured { return T("Genau dieses Modell wurde auf gleicher Hardware gemessen: %@ Tok/s.",Self.precise(raw.tps_measured)) }
        guard hasSpeed else {
            return word(raw.coarse).map { T("Keine passende Messung. Grobe Einordnung: eher %@.",$0) } ?? T("Keine passende Messung für diese Kombination.")
        }
        let source = at(raw.basis,HIK_BASIS_SAME_HARDWARE) ? (has(HIK_NOTE_MEMORY_DIFFERS) ? T("Hochrechnung: gleicher Chip, Messung mit anderem oder unbekanntem RAM") : T("Hochrechnung: gleicher Chip, gleicher RAM")) : T("Hochrechnung aus Messungen auf ähnlicher Hardware")
        return source + " · " + (at(raw.confidence,HIK_CONF_MEDIUM) ? T("mittlere Sicherheit") : T("geringe Sicherheit"))
    }
    static func precise(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1)).locale(HikLanguage.selected.locale)) }
    var contextLabel: String { String(context / 1024) + "k" }
    var memory: String {
        T("Speicher: ca. %@ von %@ GiB nutzbar · davon Kontext (%@) ca. %@ GiB",Self.gib(raw.need),Self.gib(raw.available),contextLabel,Self.gib(raw.kv))
    }
    var execution: String {
        if at(raw.mode,HIK_MODE_GPU) { return T("Läuft voraussichtlich auf: %@","GPU · Metal") }
        if at(raw.mode,HIK_MODE_CPU) { return T("Läuft voraussichtlich auf: %@","CPU") }
        return ""
    }
    var assumptions: [String] {
        var list: [String] = []
        if has(HIK_NOTE_ASSUMED_Q4) { list.append(T("Noch keine Variante gewählt; gerechnet mit Q4_K_M.")) }
        if has(HIK_NOTE_ASSUMED_DENSE) { list.append(T("Architektur unbekannt; als Dense gerechnet. Ein MoE-Modell wäre schneller.")) }
        if has(HIK_NOTE_PARAMS_FROM_SIZE) { list.append(T("Modellgröße aus Dateigröße und Quantisierung abgeleitet.")) }
        if has(HIK_NOTE_INCONSISTENT) { list.append(T("Name und Dateigröße widersprechen sich; die Dateigröße zählt.")) }
        if Int(raw.topology) == Int(HIK_TOPO_MOE) {
            list.append(has(HIK_NOTE_MOE_ACTIVE_UNKNOWN) ? T("MoE ohne Angabe der aktiven Gewichte; deshalb keine Tok/s.") :
                T("MoE: alle %@B Parameter belegen Speicher, etwa %@B sind je Token aktiv.",Self.gib(raw.params),Self.gib(raw.active)))
        }
        if has(HIK_NOTE_TIGHT) { list.append(T("Speicher wird knapp; andere Apps können das Modell ausbremsen.")) }
        if has(HIK_NOTE_METAL_LIMIT) { list.append(T("Übersteigt den GPU-Speicher von macOS; Start auf der CPU wahrscheinlich.")) }
        if has(HIK_NOTE_CONTEXT_SLOWDOWN) { list.append(T("Je voller der Kontext, desto langsamer. Der untere Wert gilt für vollen Kontext.")) }
        if has(HIK_NOTE_HARDWARE_UNKNOWN) { list.append(T("Für diese Hardware liegt keine Vergleichsmessung vor.")) }
        list.append(T("Kontextbedarf aus der Modellgröße geschätzt. Hitze, Akkubetrieb und andere Apps sind nicht eingerechnet."))
        return list
    }
    var measurements: [AdvisorMeasurement] {
        let ids = [raw.comparisons.0,raw.comparisons.1,raw.comparisons.2].prefix(Int(raw.comparison_count))
        return ids.compactMap { id in
            guard let row = hik_bench_at(id)?.pointee else { return nil }
            func text(_ value: UnsafePointer<CChar>?) -> String { value.map(String.init(cString:)) ?? "" }
            let memory = text(row.memory)
            return AdvisorMeasurement(id:Int(id),device:text(row.device) + (memory.isEmpty ? "" : ", " + memory),model:text(row.model) + " " + text(row.quant),
                backend:text(row.backend) + (Int(row.mode) == Int(HIK_MODE_HYBRID) ? " + CPU" : ""),build:text(row.build),date:text(row.date),
                dateIsSourceState:row.date_is_retrieval != 0,tokensPerSecond:row.tps,url:URL(string:text(row.url)))
        }
    }
}
struct AdvisorCard: View {
    let advice: ModelAdvice
    let compact: Bool
    @StateObject private var disclosure: Disclosure
    @MainActor final class Disclosure: ObservableObject {
        @Published var open: Bool
        init(open: Bool) { self.open = open }
    }
    private var expanded: Bool { disclosure.open }
    init(advice: ModelAdvice, compact: Bool = false, expanded: Bool = false) {
        self.advice = advice
        self.compact = compact
        _disclosure = StateObject(wrappedValue:Disclosure(open:expanded))
    }
    var body: some View {
        VStack(alignment:.leading,spacing:5) {
            HStack(spacing:8) {
                Label(advice.verdict,systemImage:advice.symbol).font(.callout.weight(.semibold)).foregroundStyle(advice.tint)
                Spacer(minLength:4)
                if let speed = advice.speed { Text(speed).font(.callout.weight(.semibold)).monospacedDigit() }
            }.accessibilityElement(children:.combine)
            line(advice.basis)
            if !compact {
                line(advice.memory + (advice.execution.isEmpty ? "" : "\n" + advice.execution))
                if let first = advice.measurements.first, !expanded, !advice.doesNotFit { line(T("Zum Vergleich gemessen: %@",summary(first))) }
                Button { disclosure.open.toggle() } label: {
                    Label(expanded ? T("Weniger anzeigen") : T("Vergleichsmessungen und Annahmen"),systemImage:expanded ? "chevron.up" : "chevron.down").font(.caption.weight(.medium))
                }.buttonStyle(.plain).foregroundStyle(HikTheme.mint)
                if expanded { details }
            }
        }
        .padding(10).frame(maxWidth:.infinity,alignment:.leading)
        .background(advice.tint.opacity(0.08),in:RoundedRectangle(cornerRadius:9))
        .overlay { RoundedRectangle(cornerRadius:9).strokeBorder(advice.tint.opacity(0.35)).allowsHitTesting(false) }
    }
    private func line(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(HikTheme.muted).fixedSize(horizontal:false,vertical:true)
    }
    private func summary(_ item: AdvisorMeasurement) -> String {
        item.device + " · " + item.model + " · " + ModelAdvice.precise(item.tokensPerSecond) + " Tok/s"
    }
    private var details: some View {
        VStack(alignment:.leading,spacing:6) {
            if advice.measurements.isEmpty { line(T("Keine Messung von vergleichbarer Hardware vorhanden.")) }
            else {
                Text(T("Echte Messungen auf vergleichbarer Hardware")).font(.caption.weight(.semibold))
                ForEach(advice.measurements) { item in
                    VStack(alignment:.leading,spacing:2) {
                        Text(summary(item)).font(.caption).fixedSize(horizontal:false,vertical:true)
                        HStack(spacing:6) {
                            Text(item.backend + " · " + T("128 Tokens erzeugt, kurzer Kontext") + (item.build.isEmpty ? "" : " · llama.cpp " + item.build) + " · " + (item.dateIsSourceState ? T("Quelle, Stand %@",item.date) : item.date))
                                .fixedSize(horizontal:false,vertical:true)
                            if let url = item.url { Button(T("Quelle öffnen")) { NSWorkspace.shared.open(url) }.buttonStyle(.plain).foregroundStyle(HikTheme.mint).help(url.absoluteString) }
                        }.font(.caption2).foregroundStyle(HikTheme.muted)
                    }
                }
            }
            Text(T("Annahmen und Grenzen")).font(.caption.weight(.semibold))
            ForEach(advice.assumptions,id:\.self) { line("• " + $0) }
        }.padding(.top,2)
    }
}
