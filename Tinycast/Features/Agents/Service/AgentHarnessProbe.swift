import Foundation

/// One bounded handshake against an installed harness: initialize, then auth status and session
/// options when advertised. Never creates a session and never sends a prompt.
@MainActor
enum AgentHarnessProbe {
    static func inspect(
        harnessID: String, executable: URL, arguments: [String], folder: URL,
        onStart: @MainActor (ACPTransport) -> Void = { _ in }
    ) async -> AgentHarnessReport {
        var report = AgentHarnessReport(harnessID: harnessID, executable: executable.path, checkedAt: Date())
        let transport = ACPTransport()
        onStart(transport)
        return await withTaskCancellationHandler {
            do {
                try transport.start(executable: executable, arguments: arguments, directory: folder)
            } catch {
                report.failure = error.localizedDescription
                return report
            }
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
            // The probe owns its process: return as soon as the exit fact lands, capped as a net.
            for _ in 0..<500 where !transport.hasExited && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(10))
            }
            return report
        } onCancel: {
            // A cancelled probe kills its harness instead of running to the exit-wait cap.
            Task { @MainActor in transport.close() }
        }
    }
}
