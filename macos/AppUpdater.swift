import Foundation
import SwiftUI
import AppKit
import CryptoKit
import Compression
import Darwin

// GitHub is the only update source. A published asset ID, its GitHub-provided
// digest and exact platform filename are bound together before any download.
struct UpdateVersion: Comparable {
    let parts: [Int]
    init?(_ value: String) {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3, fields.allSatisfy({ !$0.isEmpty && $0.count <= 6 && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let a = Int(fields[0]), let b = Int(fields[1]), let c = Int(fields[2]), a <= 999999, b <= 999999, c <= 999999 else { return nil }
        parts = [a,b,c]
    }
    var text: String { parts.map(String.init).joined(separator: ".") }
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.parts.lexicographicallyPrecedes(rhs.parts) }
}
struct MacUpdate: Equatable {
    let version: UpdateVersion
    let preview: Bool
    let assetID: Int
    let size: Int
    let digest: String
    let name: String
    var url: URL { URL(string: "https://api.github.com/repos/shen61x/Hikmetgah-release/releases/assets/\(assetID)")! }
}
enum UpdateFailure: Error { case invalid, network, unavailable, install, signature, rollback }
enum MacUpdatePolicy {
    static let maxArchive = 512 * 1024 * 1024
    static let maxExpanded = 1024 * 1024 * 1024
    static let releases = URL(string: "https://api.github.com/repos/shen61x/Hikmetgah-release/releases?per_page=100")!
    static func select(_ data: Data, current: UpdateVersion) throws -> MacUpdate? {
        struct Release: Decodable {
            struct Asset: Decodable { let id: Int; let name: String; let size: Int; let digest: String?; let browser_download_url: String; let state: String }
            let tag_name: String; let draft: Bool; let prerelease: Bool; let assets: [Asset]
        }
        let releases = try JSONDecoder().decode([Release].self, from: data)
        var choices: [MacUpdate] = []
        for release in releases where !release.draft {
            var tag = release.tag_name
            guard tag.hasPrefix("v") else { continue }
            tag.removeFirst()
            if tag.hasSuffix("-preview") { tag.removeLast(8) }
            guard let version = UpdateVersion(tag), version > current else { continue }
            let filename = "Hikmetgah-Mac-\(version.text)-AppleSilicon.zip"
            let matches = release.assets.filter { $0.name == filename }
            guard matches.count == 1, let asset = matches.first, asset.id > 0, asset.state == "uploaded", asset.size > 0, asset.size <= maxArchive,
                  asset.browser_download_url == "https://github.com/shen61x/Hikmetgah-release/releases/download/\(release.tag_name)/\(filename)",
                  let digest = asset.digest, digest.hasPrefix("sha256:"), digest.count == 71,
                  digest.dropFirst(7).allSatisfy({ "0123456789abcdef".contains($0) }) else { continue }
            choices.append(MacUpdate(version: version, preview: release.prerelease, assetID: asset.id, size: asset.size, digest: String(digest.dropFirst(7)), name: filename))
        }
        return choices.sorted { a,b in a.version != b.version ? a.version > b.version : (!a.preview && b.preview) }.first
    }
    static func verifyDigest(_ file: URL, candidate: MacUpdate) throws {
        let h = try FileHandle(forReadingFrom: file); defer { try? h.close() }
        var hash = SHA256(); var size = 0
        while let chunk = try h.read(upToCount: 65536), !chunk.isEmpty {
            size += chunk.count; guard size <= candidate.size else { throw UpdateFailure.invalid }; hash.update(data: chunk)
        }
        guard size == candidate.size, hash.finalize().map({ String(format:"%02x", $0) }).joined() == candidate.digest else { throw UpdateFailure.invalid }
    }
}

private final class UpdateNetwork: NSObject, URLSessionTaskDelegate {
    static func trusted(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.user == nil, url.password == nil, url.port == nil, let host = url.host else { return false }
        return ["api.github.com", "github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(host)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(Self.trusted(request.url) ? request : nil)
    }
    func fetch(_ url: URL, accept: String, limit: Int, to destination: URL? = nil) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil; config.urlCache = nil; config.timeoutIntervalForResource = 900
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url:url); request.setValue(accept, forHTTPHeaderField:"Accept"); request.setValue("Hikmetgah-Updater", forHTTPHeaderField:"User-Agent")
        let (bytes,response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse, response.statusCode == 200, Self.trusted(response.url), response.expectedContentLength <= Int64(limit) else { throw UpdateFailure.network }
        var result = Data(), chunk = Data(); var count = 0
        let file: FileHandle?
        if let destination {
            guard FileManager.default.createFile(atPath: destination.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw UpdateFailure.install }
            file = try FileHandle(forWritingTo: destination)
        } else { file = nil }
        defer { try? file?.close() }
        for try await byte in bytes {
            count += 1; guard count <= limit else { throw UpdateFailure.invalid }
            chunk.append(byte)
            if chunk.count >= 65536 { if let file { try file.write(contentsOf: chunk) } else { result.append(chunk) }; chunk.removeAll(keepingCapacity:true) }
        }
        if let file { try file.write(contentsOf: chunk) } else { result.append(chunk) }
        return result
    }
}

// Validate ZIP metadata AND local headers before extraction. No ZIP64 or
// encryption, no traversal, no duplicate paths, no writes through symlinks.
// Symlinks within the app (e.g. framework Versions/Current) are permitted.
enum MacUpdateArchive {
    static let root = "Hikmetgâh.app"
    struct Entry { let name: String; let key: String; let size: Int; let link: Bool; let directory: Bool; let range: Range<Int>; let payload: Range<Int>; let method: Int }
    static func pathKey(_ p: String) -> String { p.precomposedStringWithCanonicalMapping.lowercased() }
    static func canonicalPath(_ path: String) throws -> String {
        guard let resolved = realpath(path, nil) else { throw UpdateFailure.invalid }
        defer { free(resolved) }
        return String(cString:resolved)
    }
    static func run(_ executable: String, _ arguments: [String], stdout: FileHandle? = nil) throws {
        let p = Process(); p.executableURL = URL(fileURLWithPath:executable); p.arguments = arguments
        p.standardOutput = stdout ?? FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); p.waitUntilExit(); guard p.terminationStatus == 0 else { throw UpdateFailure.invalid }
    }
    static func inspect(_ archive: URL) throws -> [Entry] {
        let d = try Data(contentsOf: archive, options: .mappedIfSafe)
        guard d.count >= 22, d.count <= MacUpdatePolicy.maxArchive else { throw UpdateFailure.invalid }
        func n(_ index:Int,_ length:Int) throws -> Int {
            guard index >= 0, index <= d.count - length else { throw UpdateFailure.invalid }
            var result = 0; for i in 0..<length { result |= Int(d[index+i]) << (8*i) }; return result
        }
        func bytes(_ index:Int,_ length:Int) throws -> Data {
            guard index >= 0, length >= 0, index <= d.count - length else { throw UpdateFailure.invalid }; return d.subdata(in:index..<index+length)
        }
        func safeExtra(_ start:Int,_ length:Int) throws {
            var p=start; let stop=start+length
            guard stop <= d.count else { throw UpdateFailure.invalid }
            while p < stop {
                guard stop-p >= 4 else { throw UpdateFailure.invalid }
                let kind=try n(p,2), count=try n(p+2,2)
                // Only timestamp and Unix UID/GID metadata; no alternate paths,
                // ZIP64, encryption, or legacy hardlink/device records.
                guard [0x5455,0x7875].contains(kind), count <= stop-p-4 else { throw UpdateFailure.invalid }
                p += 4+count
            }
        }
        var end: Int? = nil
        for i in stride(from:d.count-22, through:max(0,d.count-65557), by:-1) {
            if try n(i,4) == 0x06054b50, try n(i+20,2) == d.count-i-22 { end = i; break }
        }
        guard let e = end, try n(e+4,2) == 0, try n(e+6,2) == 0, try n(e+8,2) == n(e+10,2) else { throw UpdateFailure.invalid }
        let count = try n(e+10,2), offset = try n(e+16,4), length = try n(e+12,4)
        guard count > 0, count <= 20000, offset < e, length == e-offset else { throw UpdateFailure.invalid }
        var entries:[Entry] = [], occupied = Set<String>(), total = 0, cursor = offset
        for _ in 0..<count {
            guard try n(cursor,4) == 0x02014b50 else { throw UpdateFailure.invalid }
            let flags=try n(cursor+8,2), method=try n(cursor+10,2), crc=try n(cursor+16,4), packed=try n(cursor+20,4), size=try n(cursor+24,4)
            let nameLength=try n(cursor+28,2), extra=try n(cursor+30,2), comment=try n(cursor+32,2), disk=try n(cursor+34,2), mode=try n(cursor+38,4) >> 16, local=try n(cursor+42,4)
            let raw = try bytes(cursor+46,nameLength)
            guard let name=String(data:raw,encoding:.utf8), flags & ~0x80e == 0, method == 0 || method == 8, disk == 0,
                  nameLength > 0, nameLength < 4096, cursor+46+nameLength+extra+comment <= e,
                  !name.contains("\\"), !name.contains(":"), !name.contains("\0"), !name.contains("\n"), !name.contains("\r") else { throw UpdateFailure.invalid }
            try safeExtra(cursor+46+nameLength,extra)
            let directory = name.hasSuffix("/"), clean = directory ? String(name.dropLast()) : name
            let pieces = clean.split(separator:"/",omittingEmptySubsequences:false)
            guard pieces.first == Substring(root), pieces.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }), pieces.count > 1 || directory else { throw UpdateFailure.invalid }
            let key=pathKey(clean), link=(mode & 0xf000) == 0xa000, kind=mode & 0xf000
            guard occupied.insert(key).inserted, [0,0x4000,0x8000,0xa000].contains(kind), (kind != 0x4000 || directory), (!directory || size == 0), (!link || (!directory && size > 0 && size <= 4096 && packed <= 8192)), packed <= d.count, size <= MacUpdatePolicy.maxExpanded else { throw UpdateFailure.invalid }
            total += size; guard total <= MacUpdatePolicy.maxExpanded else { throw UpdateFailure.invalid }
            guard local < offset, try n(local,4) == 0x04034b50, try n(local+6,2) == flags, try n(local+8,2) == method, try n(local+26,2) == nameLength,
                  try bytes(local+30,nameLength) == raw else { throw UpdateFailure.invalid }
            if flags & 8 == 0 { guard try n(local+14,4) == crc, try n(local+18,4) == packed, try n(local+22,4) == size else { throw UpdateFailure.invalid } }
            let localExtra=try n(local+28,2); try safeExtra(local+30+nameLength,localExtra)
            let start=local+30+nameLength+localExtra; guard start <= offset, packed <= offset-start else { throw UpdateFailure.invalid }
            var stop=start+packed
            if flags & 8 != 0 {
                if try n(stop,4) == 0x08074b50 { stop += 4 }
                guard try n(stop,4) == crc, try n(stop+4,4) == packed, try n(stop+8,4) == size else { throw UpdateFailure.invalid }; stop += 12
            }
            guard stop <= offset else { throw UpdateFailure.invalid }
            entries.append(Entry(name:name,key:key,size:size,link:link,directory:directory,range:local..<stop,payload:start..<start+packed,method:method))
            cursor += 46+nameLength+extra+comment
        }
        guard cursor == e else { throw UpdateFailure.invalid }
        let sorted=entries.sorted { $0.range.lowerBound < $1.range.lowerBound }
        // ZIP members must be contiguous; no unlisted local file headers.
        guard sorted.first?.range.lowerBound == 0, sorted.last?.range.upperBound == offset else { throw UpdateFailure.invalid }
        for (a,b) in zip(sorted,sorted.dropFirst()) { guard a.range.upperBound == b.range.lowerBound else { throw UpdateFailure.invalid } }
        let nonDirectories=Set(entries.filter { !$0.directory }.map(\.key))
        for entry in entries {
            var parts=entry.key.split(separator:"/"); parts.removeLast()
            while !parts.isEmpty { guard !nonDirectories.contains(parts.joined(separator:"/")) else { throw UpdateFailure.invalid }; parts.removeLast() }
        }
        return entries
    }
    static func safeLink(_ destination:String, at path:String) -> Bool {
        guard !destination.isEmpty, !destination.hasPrefix("/"), !destination.contains("\\"), !destination.contains("\0"), !destination.contains(":") else { return false }
        var components=path.split(separator:"/").map(String.init); guard components.first == root else { return false }; components.removeLast()
        for part in destination.split(separator:"/",omittingEmptySubsequences:false) {
            if part == "." || part.isEmpty { continue }
            if part == ".." { guard components.count > 1 else { return false }; components.removeLast() }
            else { components.append(String(part)) }
        }
        return components.count > 1
    }
    static func extract(_ archive: URL, to staging: URL) throws -> URL {
        let entries = try inspect(archive)
        // Read symlink bytes from their already-validated ZIP payload rather than
        // passing a Unicode filename through macOS Process/unzip normalization.
        let bytes = try Data(contentsOf: archive, options: .mappedIfSafe)
        for entry in entries where entry.link {
            let packed = bytes.subdata(in:entry.payload)
            let data: Data
            if entry.method == 0 {
                data = packed
            } else {
                var decoded = Data(count:entry.size + 1)
                let size = decoded.withUnsafeMutableBytes { destination in
                    packed.withUnsafeBytes { source in
                        guard let dst = destination.bindMemory(to:UInt8.self).baseAddress, let src = source.bindMemory(to:UInt8.self).baseAddress else { return 0 }
                        return compression_decode_buffer(dst, destination.count, src, source.count, nil, COMPRESSION_ZLIB)
                    }
                }
                guard size == entry.size else { throw UpdateFailure.invalid }
                data = decoded.prefix(size)
            }
            guard data.count == entry.size, let target = String(data:data,encoding:.utf8), safeLink(target,at:entry.name) else { throw UpdateFailure.invalid }
        }
        try run("/usr/bin/unzip",["-q",archive.path,"-d",staging.path])
        let app=URL(fileURLWithPath:try canonicalPath(staging.appendingPathComponent(root).path),isDirectory:true)
        let prefix=(try canonicalPath(app.path)).precomposedStringWithCanonicalMapping+"/"
        let fm=FileManager.default
        guard try fm.contentsOfDirectory(atPath:staging.path).map({pathKey($0)}) == [pathKey(root)],
              let iterator=fm.enumerator(at:app,includingPropertiesForKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey],options:[]) else { throw UpdateFailure.invalid }
        let expected=Dictionary(uniqueKeysWithValues:entries.filter{ !$0.directory }.map{ ($0.key,$0) })
        var seen=Set<String>(), actualTotal=0
        for case let file as URL in iterator {
            let values=try file.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey])
            let actualPath=file.path.precomposedStringWithCanonicalMapping
            guard actualPath.hasPrefix(prefix) else { throw UpdateFailure.invalid }
            let relative=pathKey(root+"/"+String(actualPath.dropFirst(prefix.count)))
            if values.isRegularFile == true || values.isSymbolicLink == true {
                guard let entry=expected[relative], seen.insert(relative).inserted, entry.link == (values.isSymbolicLink == true) else { throw UpdateFailure.invalid }
                if !entry.link { guard values.fileSize == entry.size else { throw UpdateFailure.invalid }; actualTotal += entry.size }
            }
            if values.isSymbolicLink == true {
                let resolved=(try canonicalPath(file.path)).precomposedStringWithCanonicalMapping
                guard resolved.hasPrefix(prefix) else { throw UpdateFailure.invalid } // FileManager enumerator does not descend into symlinks.
            }
        }
        guard seen.count == expected.count, actualTotal <= MacUpdatePolicy.maxExpanded else { throw UpdateFailure.invalid }
        return app
    }
}


enum MacUpdateInstall {
    static func directChild(_ child: URL, of parent: URL, relative: String) -> Bool {
        guard let actual=try? MacUpdateArchive.canonicalPath(child.path),
              let base=try? MacUpdateArchive.canonicalPath(parent.path) else { return false }
        return actual.precomposedStringWithCanonicalMapping == (base+"/"+relative).precomposedStringWithCanonicalMapping
    }
    static func verify(_ app: URL, version: UpdateVersion) throws {
        let fm=FileManager.default
        let plist=app.appendingPathComponent("Contents/Info.plist")
        let executable=app.appendingPathComponent("Contents/MacOS/QwenLokal")
        guard let info=try PropertyListSerialization.propertyList(from:Data(contentsOf:plist),format:nil) as? [String:Any],
              info["CFBundleIdentifier"] as? String == "de.sercan.qwenlokal",
              info["CFBundleExecutable"] as? String == "QwenLokal", info["CFBundlePackageType"] as? String == "APPL",
              info["CFBundleShortVersionString"] as? String == version.text,
              fm.isExecutableFile(atPath:executable.path),
              directChild(executable,of:app,relative:"Contents/MacOS/QwenLokal"), directChild(plist,of:app,relative:"Contents/Info.plist") else { throw UpdateFailure.invalid }
        do {
            try MacUpdateArchive.run("/usr/bin/lipo",["-verify_arch","arm64",executable.path])
            try MacUpdateArchive.run("/usr/bin/codesign",["--verify","--deep","--strict",app.path])
        } catch { throw UpdateFailure.signature }
    }
    static func install(_ fresh: URL, version: UpdateVersion, current: URL) throws {
        let fm=FileManager.default
        let target=current.standardizedFileURL, parent=target.deletingLastPathComponent()
        guard target.pathExtension == "app", directChild(target,of:parent,relative:target.lastPathComponent),
              fm.isWritableFile(atPath:parent.path), fm.isWritableFile(atPath:target.path),
              Bundle(url:target)?.bundleIdentifier == "de.sercan.qwenlokal" else { throw UpdateFailure.install }
        let sibling=parent.appendingPathComponent(".hikmetgah-update-\(UUID().uuidString)",isDirectory:true)
        try fm.createDirectory(at:sibling,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        let staged=sibling.appendingPathComponent(MacUpdateArchive.root,isDirectory:true)
        // Both bundle names are on the same filesystem for an atomic exchange.
        do { try fm.copyItem(at:fresh,to:staged); try verify(staged,version:version) } catch { try? fm.removeItem(at:sibling); throw error }
        guard renamex_np(staged.path,target.path,UInt32(RENAME_SWAP)) == 0 else { try? fm.removeItem(at:sibling); throw UpdateFailure.install }
        do { try verify(target,version:version) }
        catch {
            // Never remove either copy if rollback fails. The private sibling
            // contains the intact old application and can be restored manually.
            guard renamex_np(staged.path,target.path,UInt32(RENAME_SWAP)) == 0 else { throw UpdateFailure.rollback }
            try? fm.removeItem(at:sibling); throw UpdateFailure.install
        }
        // Successful swap: the previous app is retained until the next launch.
        // No model, conversation, or preference file is touched.
        UserDefaults.standard.set(sibling.path,forKey:"hikmetgah.updatePreviousBundle")
    }
    static func cleanupBackup(current: URL) {
        let key="hikmetgah.updatePreviousBundle"
        guard let path=UserDefaults.standard.string(forKey:key) else { return }
        let backup=URL(fileURLWithPath:path).standardizedFileURL
        guard backup.deletingLastPathComponent() == current.standardizedFileURL.deletingLastPathComponent(),
              backup.lastPathComponent.hasPrefix(".hikmetgah-update-"),
              UUID(uuidString:String(backup.lastPathComponent.dropFirst(".hikmetgah-update-".count))) != nil,
              directChild(backup,of:backup.deletingLastPathComponent(),relative:backup.lastPathComponent),
              Bundle(url:backup.appendingPathComponent(MacUpdateArchive.root))?.bundleIdentifier == "de.sercan.qwenlokal" else { return }
        if (try? FileManager.default.removeItem(at:backup)) != nil { UserDefaults.standard.removeObject(forKey:key) }
    }
}

@MainActor final class AppUpdater: ObservableObject {
    static let autoKey="hikmetgah.automaticUpdateChecks"
    @Published var open=false
    @Published private(set) var candidate:MacUpdate?
    @Published private(set) var message=""
    @Published private(set) var busy=false
    @Published private(set) var installed=false
    private var started=false
    func startup() async {
        guard !started else { return }; started=true
        MacUpdateInstall.cleanupBackup(current:Bundle.main.bundleURL)
        if UserDefaults.standard.object(forKey:Self.autoKey) as? Bool ?? true { await check(automatic:true) }
    }
    func check(automatic:Bool=false) async {
        guard !busy,!installed else { return }; busy=true; defer { busy=false }
        candidate=nil; message=T("Suche nach App-Updates …")
        do {
            guard let raw=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String, let current=UpdateVersion(raw) else { throw UpdateFailure.invalid }
            let data=try await UpdateNetwork().fetch(MacUpdatePolicy.releases,accept:"application/vnd.github+json",limit:4*1024*1024)
            candidate=try MacUpdatePolicy.select(data,current:current)
            message=candidate == nil ? T("Du verwendest die neueste verfügbare Mac-Version.") : T("Ein App-Update ist verfügbar.")
            if candidate != nil && automatic { open=true }
        } catch { message=T("App-Update konnte nicht geprüft werden.") }
    }
    func install() async {
        guard let candidate,!busy,!installed else { return }; busy=true; defer { busy=false }
        message=T("Update wird geladen und geprüft …")
        let current=Bundle.main.bundleURL
        do {
            try await Task.detached(priority:.utility) {
                let fm=FileManager.default
                let temp=fm.temporaryDirectory.appendingPathComponent("hikmetgah-update-\(UUID().uuidString)",isDirectory:true)
                try fm.createDirectory(at:temp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700]); defer { try? fm.removeItem(at:temp) }
                let archive=temp.appendingPathComponent(candidate.name)
                _ = try await UpdateNetwork().fetch(candidate.url,accept:"application/octet-stream",limit:candidate.size,to:archive)
                try MacUpdatePolicy.verifyDigest(archive,candidate:candidate)
                let output=temp.appendingPathComponent("unpacked",isDirectory:true); try fm.createDirectory(at:output,withIntermediateDirectories:false)
                let app=try MacUpdateArchive.extract(archive,to:output)
                try MacUpdateInstall.verify(app,version:candidate.version)
                try MacUpdateInstall.install(app,version:candidate.version,current:current)
            }.value
            installed=true; message=T("Update installiert. Starte die App neu, um es zu verwenden.")
        } catch UpdateFailure.rollback { message=T("Update fehlgeschlagen. Die vorherige App liegt im Sicherungsordner neben der App.") }
        catch { message=T("Update fehlgeschlagen. Die bisherige App blieb erhalten oder wurde wiederhergestellt.") }
    }
    func restart() {
        guard installed else { return }
        let configuration=NSWorkspace.OpenConfiguration(); configuration.createsNewApplicationInstance=true
        NSWorkspace.shared.openApplication(at:Bundle.main.bundleURL,configuration:configuration) { _,error in
            Task { @MainActor in
                if error == nil { NSApplication.shared.terminate(nil) }
                else { self.message=T("Neustart fehlgeschlagen. Bitte beende und öffne Hikmetgâh manuell.") }
            }
        }
    }
}

struct AppUpdatePane: View {
    @ObservedObject var updater:AppUpdater
    @AppStorage(AppUpdater.autoKey) private var autoChecks=true
    @AppStorage(HikLanguage.key) private var language:HikLanguage = .system
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text(T("App-Updates")).font(.title2.bold())
            Toggle(T("Beim Start automatisch nach Updates suchen"),isOn:$autoChecks)
            Text(T("Aktuelle Version: %@",Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "?")) .font(.subheadline)
            if !updater.message.isEmpty { Text(updater.message).fixedSize(horizontal:false,vertical:true) }
            if let candidate=updater.candidate,!updater.installed {
                Text(T("Verfügbare Version: %@",candidate.version.text) + (candidate.preview ? " (Preview)" : "")).font(.headline)
                Text(T("Nur die App wird ersetzt. Modelle, Chats und Einstellungen bleiben erhalten." )).font(.caption)
            }
            HStack {
                if updater.busy { ProgressView().controlSize(.small) }
                Button(T("Nach Updates suchen")) { Task { await updater.check() } }.disabled(updater.busy || updater.installed)
                if updater.candidate != nil && !updater.installed { Button(T("Update installieren")) { Task { await updater.install() } }.buttonStyle(.borderedProminent).disabled(updater.busy) }
                if updater.installed { Button(T("Jetzt neu starten")) { updater.restart() }.buttonStyle(.borderedProminent) }
            }
        }.padding(24).frame(width:460).id(language)
    }
}
