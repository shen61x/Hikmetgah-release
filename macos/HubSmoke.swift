import Foundation

final class ProgressTracker: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int64
    private var seen = false
    init(limit: Int64) { self.limit = limit }
    func record(_ bytes: Int64) { lock.lock(); defer { lock.unlock() }; if bytes > 0 && bytes < limit { seen = true } }
    var hasIntermediate: Bool { lock.lock(); defer { lock.unlock() }; return seen }
}

@main struct HubSmoke {
    @MainActor static func main() async throws {
        assert(Hub.path("some/repo")?.count == 2 && Hub.path("some/../file") == nil)
        assert(!Hub.allowed(URL(string:"https://huggingface.co.example.com/file")!))
        let files = ["q4-00002-of-00002.gguf","q4-00001-of-00002.gguf","q8-00001-of-00002.gguf","mmproj.gguf","GLM-Flash-DFlash2-Q4_K_M.gguf","dspark-DeepSeek-Q8_0.gguf","dspark/flash.gguf","projector-Q8.gguf","plain.gguf"].map {
            HubFile(path:$0,size:10,type:"file",lfs:nil)
        }
        let grouped = Hub.group(repo:"a/b",revision:"abc",input:files)
        assert(grouped.count == 2 && grouped[1].files.first?.path == "q4-00001-of-00002.gguf")
        print("PASS: Pfade, GGUF-Filter und Split-Dateien")
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("hik-trash-test-" + UUID().uuidString)
        defer { try? fm.removeItem(at:staging) }
        let models = staging.appendingPathComponent("models")
        let fixture = SavedGGUF(id:UUID(),repo:"probe/split",revision:"local",label:"test.gguf",firstFile:"part-1.gguf",bytes:8)
        let fixtureFolder = models.appendingPathComponent(fixture.id.uuidString)
        try fm.createDirectory(at:fixtureFolder,withIntermediateDirectories:true)
        try JSONEncoder().encode(fixture).write(to:fixtureFolder.appendingPathComponent("model.json"))
        for file in ["part-1.gguf","part-2.gguf"] { try Data("GGUF".utf8).write(to:fixtureFolder.appendingPathComponent(file)) }
        let unrelated = staging.appendingPathComponent("unrelated")
        try fm.createDirectory(at:unrelated,withIntermediateDirectories:true)
        let marker = unrelated.appendingPathComponent("keep")
        try Data("keep".utf8).write(to:marker)
        try Hub.delete(fixture,in:models)
        assert(!fm.fileExists(atPath:fixtureFolder.path))
        assert(!fm.fileExists(atPath:fixtureFolder.appendingPathComponent("part-2.gguf").path))
        assert(fm.fileExists(atPath:marker.path))
        try fm.createSymbolicLink(at:fixtureFolder,withDestinationURL:unrelated)
        do {
            try Hub.delete(fixture,in:models)
            fatalError("Symlink accepted")
        } catch { assert(fm.fileExists(atPath:marker.path)) }
        print("PASS: Echtes direktes Löschen aller Modellteile; Fremddatei und Symlink-Ziel unverändert")
        let prefs=UserDefaults.standard
        let prior=prefs.object(forKey:Hub.downloadKey),priorHistory=prefs.object(forKey:Hub.historyKey)
        defer { if let prior {prefs.set(prior,forKey:Hub.downloadKey)} else {prefs.removeObject(forKey:Hub.downloadKey)}; if let priorHistory {prefs.set(priorHistory,forKey:Hub.historyKey)} else {prefs.removeObject(forKey:Hub.historyKey)} }
        let external=staging.appendingPathComponent("external")
        try fm.createDirectory(at:external,withIntermediateDirectories:true)
        try Hub.chooseDownloadRoot(external)
        precondition(Hub.downloadRoot?.resolvingSymlinksInPath() == external.resolvingSymlinksInPath())
        let externalFixture=external.appendingPathComponent(fixture.id.uuidString)
        try fm.createDirectory(at:externalFixture,withIntermediateDirectories:true)
        try JSONEncoder().encode(fixture).write(to:externalFixture.appendingPathComponent("model.json"))
        try Data("GGUF".utf8).write(to:externalFixture.appendingPathComponent(fixture.firstFile))
        let found=Hub.library().first(where:{$0.id == fixture.id})
        precondition(found?.folder.resolvingSymlinksInPath() == externalFixture.resolvingSymlinksInPath())
        prefs.removeObject(forKey:Hub.downloadKey)
        precondition(Hub.downloadRoot == Hub.root && Hub.library().contains(where:{$0.id == fixture.id}))
        try Hub.delete(found!)
        precondition(!fm.fileExists(atPath:externalFixture.path))
        print("PASS: persistent download folder, previous locations, scoped deletion")
        let sixteenGiB:UInt64=16*1024*1024*1024
        precondition(HubExecutionMode.initial(memoryBytes:sixteenGiB,anotherServer:true) == .cpu(.anotherServer))
        precondition(HubExecutionMode.initial(memoryBytes:sixteenGiB,anotherServer:false) == .gpu)
        precondition(HubExecutionMode.initial(memoryBytes:sixteenGiB*2,anotherServer:true) == .gpu)
        precondition(HubExecutionMode.gpu.extraArguments == ["-ngl","99","--flash-attn","on"])
        precondition(HubExecutionMode.cpu(.gpuStartFailed).extraArguments.prefix(2) == ["-ngl","0"])
        for lang in [HikLanguage.english,.turkish,.german] {
            precondition(!L10n.text("Auf GPU neu starten",language:lang).isEmpty)
            if lang != .german {precondition(L10n.text("Auf GPU neu starten",language:lang) != "Auf GPU neu starten")}
        }
        print("PASS: CPU fallback causes, GPU retry policy, CPU/GPU arguments and translations")
        precondition(MacDeviceEvidence.classify("using device MTL0; offloaded 6/6 layers to GPU") == .metal)
        precondition(MacDeviceEvidence.classify("using device MTL0") == .unknown)
        precondition(MacDeviceEvidence.classify("offloaded 0/6 layers to GPU; MTL0") == .cpu)
        precondition(MacDeviceEvidence.classify("offloaded 2/6 layers to GPU") == .hybrid(2,6))
        precondition(MacDeviceEvidence.classify("offloaded 6/6 layers to GPU") == .gpu)
        precondition(MacDeviceEvidence.classify("MTL0; offloaded 3/6 layers to GPU\noffloaded 99/6 layers to GPU") == .hybrid(3,6))
        for bad in ["7/6 layers to GPU","0/0 layers to GPU","999999999999999999999/6 layers to GPU","1/6 layers to GPUish","1/6 layers to CPU"] {precondition(MacDeviceEvidence.classify("MTL0 offloaded "+bad) == .unknown)}
        precondition(MacDeviceEvidence.hybrid(3,6).compactLabel == "GPU + CPU · 3/6" && !MacDeviceEvidence.hybrid(3,6).isGPU && MacDeviceEvidence.hybrid(3,6).usesCPU)
        let sizes="file size   = 2.35 MiB (32.00 BPW)\nn_embd                = 64\nn_vocab               = 312\n",full="MTL0\noffloaded 6/6 layers to GPU\n"
        precondition(MacDeviceEvidence.classify("tensor overrides to CPU are used with mmap enabled\n"+full) == .hybrid(6,6))
        precondition(MacDeviceEvidence.classify(sizes+full+"load_tensors: CPU model buffer size = 1.95 MiB") == .hybrid(6,6))
        precondition(MacDeviceEvidence.classify(sizes+full+"load_tensors: CPU_Mapped model buffer size = 0.08 MiB") == .metal)
        precondition(MacDeviceEvidence.hybrid(6,6).label != MacDeviceEvidence.hybrid(3,6).label && !MacDeviceEvidence.hybrid(6,6).isGPU)
        let split=StartupBackendCapture();for part in ["MTL0; offloa","ded 3/","6 layers to GPU"] {split.append(Data(part.utf8))}
        precondition(split.finish() == .hybrid(3,6))
        let long=StartupBackendCapture();long.append(Data("MTL0; offloaded 6/6 layers to GPU\n".utf8))
        for _ in 0..<40 {long.append(Data(repeating:120,count:65536))}
        precondition(long.finish() == .metal)
        precondition(MacDeviceEvidence.classify("",forcedCPU:true) == .cpu)
        precondition(MacDeviceEvidence.cpuRequested(["-ngl","99","-ngl","0"]))
        precondition(!MacDeviceEvidence.cpuRequested(["-ngl","99"]))
        let evidence=StartupBackendCapture();evidence.append(Data("MTL0; offloaded 6/6 layers to GPU".utf8))
        precondition(evidence.finish() == .metal);evidence.append(Data("PRIVATE_CHAT_SENTINEL".utf8));precondition(evidence.snapshot().isEmpty)
        precondition(MacDeviceEvidence.metal.compactLabel == "GPU · Metal")
        precondition(MacDeviceEvidence.cpu.compactLabel == "CPU")
        precondition(MacDeviceEvidence.unknown.compactLabel == MacDeviceEvidence.external.compactLabel)
        precondition(!MacDeviceEvidence.unknown.compactLabel.isEmpty)
        print("PASS: Metal/CPU/unknown evidence, no post-ready capture")
        let sixteen = RAMProfile(bytes:16 * 1024 * 1024 * 1024)
        let thirtyTwo = RAMProfile(bytes:32 * 1024 * 1024 * 1024)
        assert(sixteen.fit(2_900_000_000) == .light)
        assert(sixteen.fit(5_030_000_000) == .optimal)
        assert(sixteen.fit(11_600_000_000) == .tight)
        assert(sixteen.fit(17_500_000_000) == .oversized)
        assert(thirtyTwo.fit(17_500_000_000) == .optimal)
        assert(thirtyTwo.fit(5_030_000_000) == .light)
        print("PASS: RAM-Klassifizierung auf 16 und 32 GB")
        let json = Data(#"[{"id":"uploader/Model-GGUF","tags":["base_model:quantized:creator/model"]},{"id":"mirror/Model-GGUF","tags":["base_model:creator/model"]},{"id":"maker/Model-GGUF","tags":[]},{"id":"x/Model-abliterated-GGUF","tags":[]}]"#.utf8)
        let parsed = try JSONDecoder().decode([HubRepo].self,from:json)
        let short = Recommended.shortlist([parsed])
        assert(short.count == 3 && short[0].provider == "creator" && short[1].provider == "maker")
        print("PASS: Anbieter aus Live-Metadaten ableiten, Spiegelungen gruppieren und ungeeignete Treffer ausfiltern")
        if CommandLine.arguments.contains("--recommendations") {
            let catalog = await Recommended.catalog()
            let actual = Recommended.picks(catalog,profile:sixteen)
            let larger = Recommended.picks(catalog,profile:thirtyTwo)
            guard actual.count >= 5, larger.count >= 5,
                  Set(actual.map { $0.provider.lowercased() }).count == actual.count else { throw HubError.incompatible }
            for (p, items) in [(sixteen,actual),(thirtyTwo,larger)] {
                print(p.title + ": " + items.map { $0.provider + ": " + $0.name + " (" + p.fit($0.variant.bytes).title + ")" }.joined(separator:", "))
            }
        }
        let coders = try JSONDecoder().decode([HubRepo].self,from:Data(#"[{"id":"a/Useful-Coder-GGUF"},{"id":"a/General-GGUF"},{"id":"b/Model","tags":["code-generation"]}]"#.utf8))
        assert(coders.map(\.codingFocused) == [true,false,true])
        if CommandLine.arguments.contains("--coding") {
            let code = await Recommended.fetch(sixteen,coding:true)
            guard code.count >= 2, code.allSatisfy({ $0.source.codingFocused }) else { throw HubError.incompatible }
            print("Coding auf 16 GB: " + code.map { $0.provider + ": " + $0.name }.joined(separator:", "))
        }
        if CommandLine.arguments.contains("--integration") {
            let repo = "bartowski/SmolLM2-135M-Instruct-GGUF"
            let repos = try await Hub.search(repo)
            guard repos.first?.id == repo else { throw HubError.incompatible }
            let candidates = try await Hub.variants(repo)
            guard let choice = candidates.first(where:{ $0.label.lowercased().contains("q4_k_m") && $0.bytes < 200_000_000 }) else { throw HubError.incompatible }
            print("PASS: Hub-Suche und Dateiliste (\(choice.bytes) Bytes)")
            let tracker = ProgressTracker(limit: choice.bytes)
            let model = try await Hub.download(choice) { tracker.record($0) }
            defer { HubEngine.shared.stop(); try? FileManager.default.removeItem(at:model.folder) }
            guard Hub.library().contains(where:{ $0.id == model.id }) else { throw HubError.badFile }
            guard tracker.hasIntermediate else { throw HubError.badFile }
            print("PASS: Download, Zwischenfortschritt, GGUF-Validierung und lokale Bibliothek")
            try await HubEngine.shared.start(model)
            var answer = ""
            try await LocalQwen.stream([Turn(role:"user",text:"Say hello.")], at:HubEngine.base, model:HubEngine.alias) { answer += $0 }
            guard !answer.isEmpty else { throw HubError.startFailed }
            print("PASS: Antwort vom heruntergeladenen Modell")
            HubEngine.shared.stop()
            try await LocalQwen.start()
            print("PASS: Vorhandenes Qwen4 anschließend wieder erreichbar")
        }
    }
}
