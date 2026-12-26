import Foundation

@main struct Smoke {
    static func main() async throws {
        assert(try! LocalQwen.parse(": heartbeat") == nil)
        let token = try LocalQwen.parse(#"data: {"choices":[{"delta":{"content":"Grüße"}}]}"#)
        assert(token?.text == "Grüße")
        assert(try! LocalQwen.parse("data: [DONE]")?.done == true)
        let thought = try LocalQwen.parse(#"data: {"choices":[{"delta":{"reasoning_content":"internal"}}]}"#)
        assert(thought?.thinking == true && thought?.text == "")
        let blocks = ReplyBlock.parse("Hallo\n```swift\nlet a = 1\n```\nEnde")
        assert(blocks == [.prose("Hallo"),.code(language:"swift",text:"let a = 1"),.prose("Ende")])
        assert(ReplyBlock.parse("```html\n<p>Hallo</p>") == [.code(language:"html",text:"<p>Hallo</p>")])
        let detailed = try LocalQwen.parse(#"data: {"choices":[],"usage":{"prompt_tokens":12,"completion_tokens":8,"completion_tokens_details":{"reasoning_tokens":3}}}"#)
        assert(detailed?.metrics?.promptTokens == 12 && detailed?.metrics?.answerTokens == 5 && detailed?.metrics?.reasoningTokens == 3)
        let estimate = InferenceMetrics(outputTokens:12).merging(InferenceMetrics(estimatedAnswerTokens:8,sawReasoning:true,firstVisibleMilliseconds:1230))
        assert(estimate.answerTokens == nil && estimate.estimatedRemainder == 4 && estimate.firstVisibleMilliseconds == 1230)
        assert(InferenceMetrics(outputTokens:1,estimatedAnswerTokens:2).estimatedRemainder == nil)
        assert(ReplyBlock.parse("<!DOCTYPE html>\n<html></html>\n```") == [.code(language:"html",text:"<!DOCTYPE html>\n<html></html>")])
        assert(ReplyBlock.parse("<svg></svg>") == [.code(language:"svg",text:"<svg></svg>")])
        print("PASS: Honest token estimates, first visible latency, raw HTML detection")
        let oldMetrics = try JSONDecoder().decode(InferenceMetrics.self,from:Data(#"{"outputTokens":12}"#.utf8))
        assert(oldMetrics.answerTokens == nil && oldMetrics.outputTokens == 12)
        print("PASS: Markdown blocks, reasoning phase, real token breakdown, legacy metrics")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qwen-smoke-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let testFile = dir.appendingPathComponent("Chats.json")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let example = dir.appendingPathComponent("demo.py")
        try Data("token = 17 \n".utf8).write(to:example)
        let attachment = try PromptAttachment.read(example)
        assert(attachment.name == "demo.py" && attachment.text == "token = 17")
        let withAttachment = Turn(role:"user",text:"Read this",attachments:[attachment])
        assert(withAttachment.requestText == "Read this\n\n[File: demo.py]\ntoken = 17\n[End of file]")
        let roundTrip = try JSONDecoder().decode(Turn.self,from:JSONEncoder().encode(withAttachment))
        assert(roundTrip.attachments?.first?.text == "token = 17")
        let binary = dir.appendingPathComponent("unsupported.bin")
        try Data([0,5,0,9]).write(to:binary)
        do { _ = try PromptAttachment.read(binary); fatalError("binary file accepted") } catch {}
        assert(InferenceLimits.contextArguments(["server","-c","24576"],tokens:8192) == ["server","-c","8192"])
        assert(InferenceLimits.contextArguments(["server","-c","oops"],tokens:8192) == nil)
        assert(try! InferenceLimits.budget(prompt:1200,context:4096,requested:4096) == 2880)
        do { _ = try InferenceLimits.budget(prompt:4040,context:4096,requested:4096); fatalError("oversized prompt accepted") } catch {}
        let request = try JSONSerialization.jsonObject(with:JSONEncoder().encode(LocalQwen.Request(model:"demo",messages:[],maxOutput:512))) as? [String:Any]
        assert(request?["max_tokens"] as? Int == 512)
        assert(InferenceLimits.responses.first == 0 && InferenceLimits.responses.last == 16384)
        let limited = try LocalQwen.parse(#"data: {"choices":[{"delta":{},"finish_reason":"length"}]}"#)
        assert(limited?.finishReason == "length")
        let finished = try LocalQwen.parse(#"data: {"choices":[{"delta":{},"finish_reason":"stop"}]}"#)
        assert(finished?.finishReason == "stop")
        assert(try! InferenceLimits.budget(prompt: 1200, context: 24576, requested: 16384) == 16384)
        assert(try! InferenceLimits.budget(prompt: 1200, context: 24576, requested: 8192) == 8192)
        assert(try! InferenceLimits.budget(prompt: 1200, context: 8192, requested: 8192) == 6976)
        let extendedRequest = try JSONSerialization.jsonObject(with:JSONEncoder().encode(LocalQwen.Request(model:"demo",messages:[],maxOutput:8192))) as? [String:Any]
        assert(extendedRequest?["max_tokens"] as? Int == 8192)
        print("PASS: Lokaler Textanhang, Verlauf, Binärschutz, Kontextargument und Ausgabelimit")

        let chat = Conversation(title: "Probe", turns: [Turn(role: "user", text: "Hallo")])
        try ChatDisk.save([chat], testFile)
        let loaded = try ChatDisk.load(testFile)
        assert(loaded.first?.id == chat.id && loaded.first?.turns.first?.text == "Hallo")
        let legacy = Data(#"{"id":"D2C6D28C-90EB-408D-A8E5-FE572BB520CE","title":"Alt","turns":[]}"#.utf8)
        let old = try JSONDecoder().decode(Conversation.self,from:legacy)
        let development = Conversation(title:"Coding",area:.coding)
        let history = [old,development]
        try ChatDisk.save(history,testFile)
        let restored = try ChatDisk.load(testFile)
        assert(Conversation.visible(restored,for:.chat).map(\.title) == ["Alt"])
        assert(Conversation.visible(restored,for:.coding).map(\.title) == ["Coding"])
        let codingWithText = Conversation(title:"Coding kept",turns:[Turn(role:"user",text:"Keep me")],area:.coding)
        _ = try ChatDisk.deleting(chat.id,from:[chat,codingWithText],file:testFile)
        let afterChatDeletion = try ChatDisk.load(testFile)
        assert(afterChatDeletion.map(\.id) == [codingWithText.id])
        assert(afterChatDeletion[0].turns.first?.text == "Keep me")
        print("PASS: Gezieltes Löschen wird gespeichert, anderer Verlauf bleibt")
        let migrationBase = dir.appendingPathComponent("migration",isDirectory:true)
        let previous = migrationBase.appendingPathComponent("Qwen Lokal",isDirectory:true)
        try FileManager.default.createDirectory(at:previous,withIntermediateDirectories:true)
        let marker = previous.appendingPathComponent("example.bin")
        try Data([1,2,3]).write(to:marker)
        let migrated = ChatDisk.selectDataFolder(migrationBase)
        assert(migrated.lastPathComponent == "Hikmetgâh")
        assert(try! Data(contentsOf:migrated.appendingPathComponent("example.bin")) == Data([1,2,3]))
        assert(!FileManager.default.fileExists(atPath:previous.path))
        print("PASS: Alter Verlauf und Coding-Verlauf bleiben getrennt")
        assert(L10n.text("Modell stoppen",language:.english) == "Stop model")
        assert(L10n.text("Modell stoppen",language:.turkish) == "Modeli durdur")
        assert(L10n.text("Modell stoppen",language:.german) == "Modell stoppen")
        assert(L10n.text("%@ GB RAM erkannt",language:.turkish,args:["16"]) == "16 GB RAM algılandı")
        print("PASS: DE, EN and TR interface translations")
        let live = try LocalQwen.parse(#"data: {"choices":[{"delta":{"content":"Hi"}}],"timings":{"predicted_n":12,"predicted_ms":600.0,"predicted_per_second":20.0}}"#)
        assert(live?.metrics?.tokensPerSecond == 20 && live?.metrics?.outputTokens == 12 && live?.text == "Hi")
        let usage = try LocalQwen.parse(#"data: {"choices":[],"usage":{"completion_tokens":12}}"#)
        assert(usage?.metrics?.outputTokens == 12 && usage?.metrics?.tokensPerSecond == nil)
        let plain = try LocalQwen.parse(#"data: {"choices":[{"delta":{"content":"yes"}}]}"#)
        assert(plain?.metrics == nil)
        let off = try JSONSerialization.jsonObject(with:JSONEncoder().encode(LocalQwen.Request(model:"smoke",messages:[],reasoning:.off))) as? [String:Any]
        let auto = try JSONSerialization.jsonObject(with:JSONEncoder().encode(LocalQwen.Request(model:"smoke",messages:[]))) as? [String:Any]
        assert((off?["chat_template_kwargs"] as? [String:Bool])?["enable_thinking"] == false && off?["reasoning_budget_tokens"] as? Int == 0)
        assert(auto?["chat_template_kwargs"] == nil && auto?["reasoning_budget_tokens"] == nil && auto?["reasoning_effort"] == nil)
        for (mode, budget) in [(ReasoningMode.low,2048),(.medium,4096),(.high,8192)] {
            let req = try JSONSerialization.jsonObject(with:JSONEncoder().encode(LocalQwen.Request(model:"smoke",messages:[],reasoning:mode))) as? [String:Any]
            assert((req?["chat_template_kwargs"] as? [String:Bool])?["enable_thinking"] == true)
            assert(req?["reasoning_budget_tokens"] as? Int == budget && req?["reasoning_effort"] as? String == mode.rawValue)
        }
        assert(ReplyDefaults.instruction(.turkish).contains("Türkçe"))
        assert(ReplyDefaults.instruction(.german).contains("Deutsch"))
        assert(ReplyDefaults.instruction(.english).contains("English"))
        print("PASS: SSE metrics, usage-only packets, no invented values and reasoning request modes")
        print("PASS: Streaming-Parser und lokaler Chatverlauf")
        if CommandLine.arguments.contains("--integration") {
            try await LocalQwen.start()
            var answer = ""
            var metricsOnMain = false
            try await LocalQwen.stream([Turn(role: "user", text: "Antworte ohne Nachdenken, nur mit diesem Wort: BEREIT. /no_think")], metrics: { _ in
                dispatchPrecondition(condition:.onQueue(.main))
                metricsOnMain = true
            }) { chunk in
                dispatchPrecondition(condition:.onQueue(.main))
                answer += chunk
            }
            guard metricsOnMain else { throw LocalError.empty }
            print("PASS: Echte Text- und Tempo-Updates auf dem Hauptthread")
            guard answer.localizedCaseInsensitiveContains("bereit") else { throw LocalError.empty }
            print("PASS: Echte Antwort von Qwen4 über localhost: \(answer.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }
}
