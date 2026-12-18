import Foundation

/// One bounded handshake against an installed harness: initialize, then auth status and session
/// options when advertised. Never creates a session and never sends a prompt.
@MainActor
enum AgentHarnessProbe {
    static func inspect(harnessID: String, executable: URL, arguments: [String], folder: URL) async
        -> AgentHarnessReport {
        var report = AgentHarnessReport(harnessID: harnessID, executable: executable.path, checkedAt: Date())
        let transport = ACPTransport()
        do {
            try transport.start(executable: executable, arguments: arguments, directory: folder)
        } catch {
            report.failure = error.localizedDescription
            return report
        }
        var exited = false
        transport.onExit = { _ in exited = true }
        do {
            let response = try await transport.request("initialize", [
                "protocolVersion": 1, "clientCapabilities": [String: Any](),
                "clientInfo": [
                    "name": "speechcast",
                    "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1"
                ]
            ])
            guard let info = ACPInitializeResponse(response) else {
                throw ACPTransport.TransportError.invalidMessage
            }
            report.agent = info.agent
            report.capabilities = info.capabilities
            if info.capabilities.authStatus {
                let status = try await transport.request("auth/status", [:])
                report.auth = ACPAuthStatus(status)
            }
            if info.capabilities.sessionOptions {
                let options = try await transport.request("session/options", ["cwd": folder.path])
                report.options = ACPSessionOptions(options)
            }
        } catch {
            report.failure = error.localizedDescription
        }
        transport.close()
        // The probe owns its process: give the exit notice a bounded window before reporting.
        for _ in 0..<50 where !exited {
            try? await Task.sleep(for: .milliseconds(100))
        }
        return report
    }
}
