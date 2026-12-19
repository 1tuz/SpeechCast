import AppKit
import Foundation
import Darwin

@MainActor
final class FreefallLocalClient {
    enum Failure: Error { case invalidApp, invalidCommand, busy, failed, timeout }

    private let executable: URL
    private var process: Process?
    private var timeoutTask: Task<Void, Never>?

    init(executable: URL) { self.executable = executable }

    func elements(app: String) async throws -> String {
        try validate(app: app)
        return try await run(["elements", "--app", app])
    }

    func perform(_ line: String, app: String, dryRun: Bool) async throws -> String {
        try validate(app: app)
        guard line.utf8.count <= 4096, !line.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              !line.hasPrefix("-"),
              let verb = line.split(separator: " ", maxSplits: 1).first,
              ["type", "press", "focus", "point"].contains(String(verb)),
              line.split(separator: " ", maxSplits: 1).count == 2 else { throw Failure.invalidCommand }
        guard line.range(of: #"^(press|focus|point) #[1-9][0-9]{0,5}$|^type #[1-9][0-9]{0,5} "[^"\\]*"$"#, options: .regularExpression) != nil else {
            throw Failure.invalidCommand
        }
        let mode = dryRun ? "dry-run" : "background"
        return try await run(["elements", "--mode", mode, "--app", app, line])
    }

    func stop() {
        timeoutTask?.cancel()
        timeoutTask = nil
        if let process, process.isRunning { _ = kill(process.processIdentifier, SIGKILL) }
    }

    private func validate(app: String) throws {
        guard app.utf8.count <= 255, app.contains("."), !app.hasPrefix("-"),
              app.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-").contains($0) }) else {
            throw Failure.invalidApp
        }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: app).isEmpty else { throw Failure.invalidApp }
    }

    private func run(_ arguments: [String]) async throws -> String {
        guard process == nil else { throw Failure.busy }
        let child = Process()
        let output = Pipe()
        child.executableURL = executable
        child.arguments = arguments
        child.standardOutput = output
        child.standardError = output
        let exit = try child.runObservingExit()
        process = child
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
        defer { timeoutTask?.cancel(); timeoutTask = nil; process = nil }
        return try await withTaskCancellationHandler {
            let (data, status) = await Task.detached {
                let data = output.fileHandleForReading.readDataToEndOfFile()
                exit.wait()
                return (data, child.terminationStatus)
            }.value
            try Task.checkCancellation()
            guard status == 0 else { throw Failure.failed }
            let result = String(decoding: data, as: UTF8.self)
            guard !result.contains("  FAIL "), !result.contains("  REJECT ") else { throw Failure.failed }
            return result
        } onCancel: {
            Task { @MainActor [weak self] in self?.stop() }
        }
    }
}
