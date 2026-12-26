import Foundation
@main struct LocalDiagnosticSmoke {
    static func main() throws {
        precondition(LocalDiagnostic.parse("uptime") == .uptime)
        precondition(LocalDiagnostic.parse("df -h /") == .disk)
        precondition(LocalDiagnostic.parse("uptime; ls") == nil)
        precondition(LocalDiagnostic.parse("df -h /Users") == nil)
        precondition(LocalDiagnostic.parse("sh") == nil)
        for diagnostic in LocalDiagnostic.allCases {
            let output=try diagnostic.read()
            precondition(!output.isEmpty)
            print("PASS: "+diagnostic.label)
        }
    }
}
