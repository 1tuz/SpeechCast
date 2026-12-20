import AppKit
import Foundation

@MainActor
final class LiveMCPClient {
    private var connection: MCPServerConnection?
    private var generation = UUID()
    private var inspecting = false

    var isReady: Bool { connection?.status.isReady == true }

    func connect(server: MCPServer) async throws {
        stop()
        guard server.isEnabled, server.trust == .always,
            case let .stdio(command, _, environmentKeys) = server.transport,
            !command.isEmpty, environmentKeys.isEmpty, server.oauth != true
        else { throw LiveFailure.unavailable }
        let token = generation
        let connection = MCPServerConnection(server: server, secrets: .init())
        self.connection = connection
        await withTaskCancellationHandler {
            await connection.start()
        } onCancel: { [weak self] in
            Task { @MainActor in self?.cancel(ifCurrent: token) }
        }
        guard token == generation, !Task.isCancelled else {
            connection.stop()
            throw CancellationError()
        }
        guard connection.status.isReady else {
            let label = connection.status.label
            stop()
            throw MCPTransportError.launchFailed(label)
        }
        guard connection.tools.contains(where: { tool in
            guard tool.name == "inspect_ui",
                let properties = tool.inputSchema.objectValue?["properties"]?.objectValue
            else { return false }
            return properties["app_target"] != nil && properties["fresh"] != nil
        }) else {
            stop()
            throw LiveFailure.unavailable
        }
    }

    func inspect(pid: Int32) async throws -> String {
        guard pid > 0, NSRunningApplication(processIdentifier: pid) != nil,
            let connection, connection.status.isReady else { throw LiveFailure.unavailable }
        guard !inspecting else { throw LiveFailure.unavailable }
        inspecting = true
        defer { inspecting = false }
        let token = generation
        let (output, failed) = try await withTaskCancellationHandler {
            try await connection.call("inspect_ui", arguments: .object([
                "app_target": .string("PID:\(pid)"), "fresh": .bool(true),
                "include_elements": .bool(false), "web_focus": .bool(false)
            ]))
        } onCancel: { [weak self] in
            Task { @MainActor in self?.cancel(ifCurrent: token) }
        }
        guard token == generation, !Task.isCancelled else { throw CancellationError() }
        guard !failed else { throw LiveFailure.unavailable }
        guard output.contains("Snapshot ID:") && output.contains("UI Elements:") else {
            throw LiveFailure.unavailable
        }
        return Self.safeSummary(output)
    }

    func stop() {
        generation = UUID()
        connection?.stop()
        connection = nil
    }

    private func cancel(ifCurrent token: UUID) {
        if token == generation { stop() }
    }

    private static func safeSummary(_ output: String) -> String {
        let allowed = ["button", "checkbox", "textField", "textArea", "staticText", "link", "menu", "other"]
        let lines = output.split(separator: "\n")
        let counts = allowed.compactMap { role -> String? in
            guard let line = lines.first(where: { $0.hasPrefix("\(role) (") }),
                let start = line.firstIndex(of: "("),
                let end = line[start...].firstIndex(of: " "),
                let count = Int(line[line.index(after: start)..<end]), count >= 0
            else { return nil }
            return "\(role): \(count)"
        }
        return counts.isEmpty ? String(localized: "No supported accessibility elements found.")
            : counts.joined(separator: "\n")
    }
}
