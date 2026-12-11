import Foundation

@main
struct OpenCodeCatalogTests {
    static func main() async throws {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appending(path: "opencode-catalog-\(UUID().uuidString)")
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: directory) }
        let executable = directory.appending(path: "opencode")
        try files.copyItem(at: URL(filePath: "Tests/ai-fixtures/opencode-server-stub.js"), to: executable)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let report = directory.appending(path: "report.txt")
        func models(_ mode: String, timeout: Duration = .seconds(5)) async throws -> [InstalledAIModel] {
            var environment = ProcessInfo.processInfo.environment
            environment["TC_OPENCODE_STUB_MODE"] = mode
            environment["TC_OPENCODE_STUB_REPORT"] = report.path
            return try await OpenCodeCatalogService.models(
                executable: executable, workspace: directory, environment: environment, timeout: timeout)
        }
        let ready = try await models("ready")
        precondition(ready.map(\.id) == ["zai/glm-4.6"])
        let signedOut = try await models("signedOut")
        precondition(signedOut.isEmpty)
        do {
            _ = try await models("stuck", timeout: .milliseconds(500))
            fatalError("A stalled plugin must time out")
        } catch let error as URLError {
            precondition(error.code == .timedOut)
        }
        print("OpenCode catalog tests passed")
    }
}
