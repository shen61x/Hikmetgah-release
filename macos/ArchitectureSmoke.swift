import Foundation
@main struct ArchitectureSmoke {
    static func main() throws {
        assert(ModelTopology.catalog("neutral/Model-30B-A3B").kind == .moe)
        assert(ModelTopology.catalog("neutral/Model-30B-A3B").evidence == .name)
        assert(ModelTopology.catalog("neutral/Model-30B-A3B").activeBillions == 3)
        assert(ModelTopology.catalog("neutral/Model-3B-A30B").kind == .unknown)
        assert(ModelTopology.catalog("neutral/Model-A3B").kind == .unknown)
        assert(ModelTopology.catalog("neutral/Model-30B-A3B",tags:["dense"]).kind == .dense)
        assert(ModelTopology.catalog("neutral/Model-MoE",tags:["dense","moe"]).kind == .unknown)
        let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        func fixture(_ name: String, _ arch: String, _ total: UInt64?, _ active: UInt64?) throws -> URL {
            var data = Data("GGUF".utf8)
            func n(_ number: UInt64, _ count: Int) { for i in 0..<count { data.append(UInt8(truncatingIfNeeded:number >> (8*i))) } }
            func str(_ s: String) { n(UInt64(s.utf8.count),8); data.append(contentsOf:s.utf8) }
            n(3,4); n(0,8); n(1 + (total == nil ? 0:1) + (active == nil ? 0:1),8)
            str("general.architecture"); n(8,4); str(arch)
            if let total { str(arch + ".expert_count"); n(4,4); n(total,4) }
            if let active { str(arch + ".expert_used_count"); n(4,4); n(active,4) }
            let url = root.appendingPathComponent(name)
            try data.write(to:url); return url
        }
        let moe = try fixture("moe.gguf","neutral",8,nil)
        assert(EmbeddedDraft.topology(moe)?.kind == .moe && EmbeddedDraft.topology(moe)?.expertTotal == 8)
        assert(EmbeddedDraft.routing(moe) == nil)
        let full = try fixture("full.gguf","neutral",8,2)
        assert(EmbeddedDraft.topology(full)?.expertActive == 2 && EmbeddedDraft.routing(full)?.active == 2)
        let dense = try fixture("dense.gguf","neutral",0,nil)
        assert(EmbeddedDraft.topology(dense)?.kind == .dense)
        let unknown = try fixture("unknown.gguf","neutral",nil,nil)
        assert(EmbeddedDraft.topology(unknown) == nil)
        let first = try fixture("split-00001-of-00002.gguf","neutral",nil,nil)
        assert(ModelTopology.fullWeightBytes(first) == nil)
        let second = try fixture("split-00002-of-00002.gguf","neutral",nil,nil)
        let expected = Int64(try Data(contentsOf:first).count + Data(contentsOf:second).count)
        assert(ModelTopology.fullWeightBytes(first) == expected)
        print("PASS: named hints, conflicting metadata, local GGUF expert count, runtime routing unchanged, split sizes")
    }
}
