import Foundation
import CryptoKit

@main struct AppUpdaterSmoke {
    static func main() throws {
        let current=UpdateVersion("1.3.11")!
        let digest=String(repeating:"a",count:64)
        func release(_ tag:String,_ file:String,_ hash:String?, draft:Bool=false, size:Int=100, id:Int=1) -> [String:Any] {
            var asset:[String:Any]=["id":id,"name":file,"size":size,"state":"uploaded","browser_download_url":"https://github.com/shen61x/Hikmetgah-release/releases/download/\(tag)/\(file)"]
            if let hash { asset["digest"]=hash }
            return ["tag_name":tag,"draft":draft,"prerelease":tag.hasSuffix("preview"),"assets":[asset]]
        }
        let filename="Hikmetgah-Mac-1.3.12-AppleSilicon.zip"
        let valid=release("v1.3.12-preview",filename,"sha256:"+digest)
        let old=release("v1.3.10-preview","Hikmetgah-Mac-1.3.10-AppleSilicon.zip","sha256:"+digest)
        let linux=release("v1.3.99-linux-preview","Hikmetgah-Linux-1.3.99.tar.gz","sha256:"+digest)
        let duplicate=release("v1.3.11-preview","Hikmetgah-Mac-1.3.11-AppleSilicon.zip","sha256:"+digest)
        func check(_ input:[[String:Any]]) throws -> MacUpdate? { try MacUpdatePolicy.select(JSONSerialization.data(withJSONObject:input),current:current) }
        let selected=try check([old,linux,valid,duplicate]); precondition(selected?.version.text == "1.3.12")
        let invalid=try check([old,linux,duplicate,release("v1.3.12-preview",filename,nil),release("v1.3.12-preview",filename,"sha256:bad"),release("v1.3.12-preview",filename,"sha256:"+digest,draft:true),release("v1.3.12-preview",filename,"sha256:"+digest,size:MacUpdatePolicy.maxArchive+1)]); precondition(invalid == nil)
        let stable=try check([valid,release("v1.3.12",filename,"sha256:"+digest,id:2)]); precondition(stable?.assetID == 2)
        precondition(MacUpdateArchive.safeLink("Versions/Current/Resources",at:"Hikmetgâh.app/Contents/Frameworks/F.framework/Resources"))
        precondition(!MacUpdateArchive.safeLink("../../../../etc/passwd",at:"Hikmetgâh.app/Contents/Resources/link"))
        precondition(!MacUpdateArchive.safeLink("/tmp/anything",at:"Hikmetgâh.app/Contents/Resources/link"))
        let work=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:work,withIntermediateDirectories:false); defer { try? FileManager.default.removeItem(at:work) }
        let payload=work.appendingPathComponent("hash"); let bytes=Data("fixture".utf8); try bytes.write(to:payload)
        let realHash=SHA256.hash(data:bytes).map { String(format:"%02x",$0) }.joined()
        let fixture=MacUpdate(version:UpdateVersion("1.3.12")!,preview:true,assetID:1,size:bytes.count,digest:realHash,name:filename)
        try MacUpdatePolicy.verifyDigest(payload,candidate:fixture)
        try Data("corrupt".utf8).write(to:payload)
        do { try MacUpdatePolicy.verifyDigest(payload,candidate:fixture); fatalError("bad digest accepted") } catch UpdateFailure.invalid { }
        for path in CommandLine.arguments.dropFirst() {
            let archive=URL(fileURLWithPath:path)
            if archive.lastPathComponent == filename {
                let target=work.appendingPathComponent("real-package")
                try FileManager.default.createDirectory(at:target,withIntermediateDirectories:false)
                let app=try MacUpdateArchive.extract(archive,to:target)
                try MacUpdateInstall.verify(app,version:UpdateVersion("1.3.12")!)
                print("PASS actual release archive, version and deep signature")
                continue
            }
            let good=archive.lastPathComponent == "good.zip"
            do { let entries=try MacUpdateArchive.inspect(archive); precondition(!entries.isEmpty); let target=work.appendingPathComponent("extract-"+UUID().uuidString); try FileManager.default.createDirectory(at:target,withIntermediateDirectories:false); _=try MacUpdateArchive.extract(archive,to:target); precondition(good,"unsafe archive accepted") }
            catch { precondition(!good,"valid archive rejected: \(error)") }
        }
        print("PASS release selection, stable/preview, platform/downgrade/digest/bounds, symlink and ZIP policy fixtures")
    }
}
