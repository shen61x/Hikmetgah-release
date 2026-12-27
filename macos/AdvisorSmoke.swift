import SwiftUI
import AppKit

/// Swift side of the shared estimator, plus example cards: AdvisorSmoke [output folder]
@main struct AdvisorSmoke {
    static let gib = 1_073_741_824.0
    static func variant(_ repo: String, _ label: String, _ size: Double) -> HubVariant {
        HubVariant(repo:repo,revision:"fixture",label:label,files:[HubFile(path:label,size:Int64(size * gib),type:"file",lfs:nil)])
    }
    /// In memory only; the user's setting is never written.
    static func use(_ language: HikLanguage) {
        UserDefaults.standard.setVolatileDomain([HikLanguage.key:language.rawValue],forName:UserDefaults.argumentDomain)
    }
    @MainActor static func main() throws {
        use(.german)
        let m4 = AdvisorDevice.mac(chip:"Apple M4",ram:16,metalLimit:11.8,cores:10)
        let m4pro = AdvisorDevice.mac(chip:"Apple M4 Pro",ram:48,cores:20)
        let future = AdvisorDevice.mac(chip:"Apple M99",ram:32)
        let eight = variant("Qwen/Qwen3-8B-GGUF","Qwen3-8B-Q4_K_M.gguf",4.68)
        let moe = variant("unsloth/Qwen3-30B-A3B-GGUF","Qwen3-30B-A3B-Q4_K_M.gguf",17.3)
        let oss = variant("ggml-org/gpt-oss-20b-GGUF","gpt-oss-20b-mxfp4.gguf",11.27)
        let small = ModelAdvice(eight,device:m4,context:4096)
        precondition(small.verdict == "Auf deinem Gerät: flüssig" && small.speed != nil && !small.isMeasured && small.basis.hasPrefix("Hochrechnung"))
        precondition(small.measurements.first?.device.contains("Apple M4") == true && small.measurements.allSatisfy { $0.url?.scheme == "https" })
        precondition(ModelAdvice(moe,device:m4,context:4096).doesNotFit && ModelAdvice(moe,device:m4,context:4096).speed == nil)
        precondition(ModelAdvice(eight,device:m4,context:32768).raw.kv > small.raw.kv)
        let llama = variant("x/Llama-2-7B-GGUF","llama-2-7b.Q4_0.gguf",3.56)
        let m4ram32 = AdvisorDevice.mac(chip:"Apple M4",ram:32,cores:10)
        let measured = ModelAdvice(llama,device:m4ram32,context:4096)
        // Same chip is not enough: other RAM, other core count or an incomplete source must never read "measured".
        for other in [ModelAdvice(llama,device:m4,context:4096),ModelAdvice(llama,device:AdvisorDevice.mac(chip:"Apple M4",ram:32,cores:8),context:4096),
                      ModelAdvice(llama,device:AdvisorDevice.mac(chip:"Apple M4",ram:32),context:4096),ModelAdvice(oss,device:m4pro,context:4096)] {
            precondition(!other.isMeasured && other.basis.hasPrefix("Hochrechnung"))
        }
        precondition(ModelAdvice(llama,device:m4,context:4096).basis.contains("anderem oder unbekanntem RAM"))
        precondition(measured.isMeasured && measured.basis.contains("gemessen"))
        precondition(!ModelAdvice(llama,device:m4ram32,context:16384).isMeasured)
        let unknown = ModelAdvice(eight,device:future,context:4096)
        precondition(unknown.verdict == "Noch keine verlässliche Schätzung" && unknown.speed == nil && unknown.measurements.isEmpty)
        let search = try JSONDecoder().decode([HubRepo].self,from:Data(#"[{"id":"a/Neutral-GGUF","gguf":{"total":4000000000}},{"id":"a/Nothing-GGUF"},{"id":"a/Odd-GGUF","gguf":{"total":"broken"}}]"#.utf8))
        precondition(ModelAdvice(search[0],device:m4,context:4096).hasSpeed)
        precondition(!ModelAdvice(search[1],device:m4,context:4096).hasSpeed && !ModelAdvice(search[2],device:m4,context:4096).hasSpeed)
        precondition(AdvisorDevice.current.raw.ram > 0)
        // Every sentence of the card exists in all three languages.
        func texts() -> [String] {
            [small,measured,unknown,ModelAdvice(moe,device:m4,context:4096),ModelAdvice(search[0],device:m4,context:4096)]
                .flatMap { [$0.verdict,$0.basis,$0.memory] + $0.assumptions }
        }
        let german = texts()
        for language in [HikLanguage.english,.turkish] {
            use(language)
            for (a,b) in zip(german,texts()) { precondition(a != b && !b.isEmpty,"\(language): \(a)") }
        }
        print("PASS: Gemessen, hochgerechnet, unbekannt, passt nicht; Suche; DE/EN/TR")
        guard CommandLine.arguments.count > 1 else { return }
        let folder = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        func render(_ name: String, _ language: HikLanguage, _ cards: [(String, ModelAdvice, Bool)]) throws {
            use(language)
            let view = VStack(alignment:.leading,spacing:14) {
                ForEach(Array(cards.enumerated()),id:\.offset) { _, card in
                    VStack(alignment:.leading,spacing:6) {
                        Text(card.0).font(.headline)
                        AdvisorCard(advice:card.1,expanded:card.2)
                    }
                }
            }.padding(18).frame(width:640).background(Color(red:0.07,green:0.10,blue:0.15)).environment(\.colorScheme,.dark)
            let renderer = ImageRenderer(content:view)
            renderer.scale = 2
            guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data:tiff)?.representation(using:.png,properties:[:]) else { throw HubError.badFile }
            try png.write(to:folder.appendingPathComponent(name))
        }
        let q8 = variant("Qwen/Qwen3-8B-GGUF","Qwen3-8B-Q8_0.gguf",8.11)
        try render("mac-m4-16gb-de.png",.german,[
            ("Mac M4, 16 GB · Qwen3-8B · Q4_K_M",ModelAdvice(eight,device:m4,context:16384),true),
            ("Mac M4, 16 GB · Qwen3-8B · Q8_0",ModelAdvice(q8,device:m4,context:16384),false),
            ("Mac M4, 16 GB · Qwen3-30B-A3B · Q4_K_M",ModelAdvice(moe,device:m4,context:16384),false)])
        try render("mac-other-de.png",.german,[
            ("Mac M4, 32 GB · Llama 2 7B · Q4_0 · 4k",measured,false),
            ("Unbekannter Chip, 32 GB · Qwen3-8B · Q4_K_M",unknown,false)])
        try render("mac-m4-16gb-en.png",.english,[("Mac M4, 16 GB · Qwen3-8B · Q4_K_M",ModelAdvice(eight,device:m4,context:16384),true)])
        try render("mac-m4-16gb-tr.png",.turkish,[("Mac M4, 16 GB · Qwen3-8B · Q4_K_M",ModelAdvice(eight,device:m4,context:16384),true)])
        print("PASS: Beispielansichten geschrieben")
    }
}
