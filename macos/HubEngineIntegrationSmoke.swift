import Foundation

// Optional integration test: use a verified tiny model in a temporary directory, never a user's library.
@main struct HubEngineIntegrationSmoke {
    @MainActor static func main() async throws {
        guard ProcessInfo.processInfo.physicalMemory <= 16*1024*1024*1024 else { print("SKIP: competing-server CPU policy requires at most 16 GiB RAM"); return }
        guard CommandLine.arguments.count == 4 else {throw HubError.badFile}
        let root=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        let realEngine=CommandLine.arguments[2]
        let otherPort=CommandLine.arguments[3]
        guard let id=UUID(uuidString:"F7A51F9D-A1D5-4486-B97E-90059CA9CF2F") else {throw HubError.badFile}
        let model=SavedGGUF(id:id,repo:"ggml-org/models",revision:"fixture",label:"stories260K.gguf",firstFile:"stories260K.gguf",bytes:1185376,storageRoot:root)
        try Hub.verify(model.url,expectedBytes:model.bytes,sha:"270cba1bd5109f42d03350f60406024560464db173c0e387d91f0426d3bd256d")
        guard !(await LocalQwen.ready(HubEngine.base)) else {throw LocalError.startup("Test port is occupied; no process was stopped.")}
        let otherURL=URL(string:"http://127.0.0.1:"+otherPort)!
        guard !(await LocalQwen.ready(otherURL)) else {throw HubError.startFailed}
        let other=Process()
        other.executableURL=URL(fileURLWithPath:realEngine)
        other.arguments=["-m",model.url.path,"-ngl","0","-c","128","--parallel","1","--cache-ram","0","--host","127.0.0.1","--port",otherPort,"--offline","--no-webui-mcp-proxy","--no-agent"]
        let otherLog=root.appendingPathComponent("other-fixture.log")
        FileManager.default.createFile(atPath:otherLog.path,contents:nil,attributes:[.posixPermissions:0o600])
        let output=try FileHandle(forWritingTo:otherLog);defer {try? output.close()}
        other.standardOutput=output;other.standardError=output
        try other.run();defer {if other.isRunning {other.terminate()}}
        for _ in 0..<60 {if await LocalQwen.ready(otherURL){break};try await Task.sleep(for:.milliseconds(200))}
        guard await LocalQwen.ready(otherURL) else {throw LocalError.startup("External test fixture did not become ready; see other-fixture.log.")}
        defer {HubEngine.shared.stop()}
        FileHandle.standardError.write(Data("external fixture ready\n".utf8))
        try await HubEngine.shared.start(model,contextTokens:128)
        precondition(HubEngine.shared.executionMode(model) == .cpu(.anotherServer))
        precondition(HubEngine.shared.deviceEvidence(model) == .cpu)
        precondition(other.isRunning)
        print("PASS CPU fallback with another llama-server; external fixture unaffected")
        try await HubEngine.shared.start(model,contextTokens:128,retryGPU:true)
        precondition(HubEngine.shared.executionMode(model) == .cpu(.anotherServer) && other.isRunning)
        print("PASS GPU retry preserves other server and CPU safety")
        other.terminate()
        for _ in 0..<50 {if !other.isRunning {break};try await Task.sleep(for:.milliseconds(100))}
        guard !other.isRunning else {throw HubError.startFailed}
        try await HubEngine.shared.start(model,contextTokens:128,retryGPU:true)
        precondition(HubEngine.shared.executionMode(model) == .gpu)
        precondition(HubEngine.shared.deviceEvidence(model) == .metal)
        print("PASS observed GPU · Metal badge from real startup output")
        var req=URLRequest(url:HubEngine.base.appendingPathComponent("completion"))
        req.httpMethod="POST";req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        req.httpBody=try JSONSerialization.data(withJSONObject:["prompt":"Once upon a time","n_predict":4,"temperature":0])
        let (data,response)=try await LocalQwen.session.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200,let obj=try JSONSerialization.jsonObject(with:data) as? [String:Any],let answer=obj["content"] as? String,!answer.isEmpty else {throw HubError.startFailed}
        print("PASS actual local completion on GPU-configured runtime")
        try await HubEngine.shared.stopAndWait()
        // The optional test wrapper deliberately fails one GPU launch, then allows CPU and the retry.
        if ProcessInfo.processInfo.environment["HIKMETGAH_TEST_GPU_FAILURE"] == "1" {
            let marker=root.appendingPathComponent("fail-gpu-start")
            precondition(FileManager.default.createFile(atPath:marker.path,contents:nil,attributes:[.posixPermissions:0o600]))
            try await HubEngine.shared.start(model,contextTokens:128)
            precondition(HubEngine.shared.executionMode(model) == .cpu(.gpuStartFailed))
            precondition(HubEngine.shared.deviceEvidence(model) == .cpu)
            print("PASS simulated GPU startup failure reports CPU reason")
            try await HubEngine.shared.start(model,contextTokens:128,retryGPU:true)
            precondition(HubEngine.shared.executionMode(model) == .gpu)
            precondition(HubEngine.shared.deviceEvidence(model) == .metal)
            print("PASS GPU restart after simulated startup failure")
            try await HubEngine.shared.stopAndWait()
        }
        precondition(HubEngine.shared.executionMode(model) == nil)
        precondition(HubEngine.shared.deviceEvidence(model) == .unknown)
        print("PASS clearing mode after owned server stopped")
    }
}
