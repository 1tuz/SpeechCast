import Foundation

enum AgentWorkspace {
    enum Failure: LocalizedError {
        case invalidFolder
        case gitUnavailable
        case gitFailed(Int32)
        case timedOut

        var errorDescription: String? {
            switch self {
            case .invalidFolder: String(localized: "The workspace folder is unavailable or inaccessible.")
            case .gitUnavailable: String(localized: "Git is unavailable.")
            case .gitFailed(let status): String(localized: "Git could not create the worktree (exit status \(status)).")
            case .timedOut: String(localized: "Creating the worktree timed out.")
            }
        }
    }

    @concurrent static func prepare(folder: URL, worktree: Bool, id: UUID) async throws -> URL {
        try Task.checkCancellation()
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard folder.isFileURL, fileManager.fileExists(atPath: folder.path, isDirectory: &isDirectory),
              isDirectory.boolValue, access(folder.path, R_OK | X_OK) == 0 else { throw Failure.invalidFolder }
        guard worktree else { return folder }
        guard fileManager.isExecutableFile(atPath: "/usr/bin/git") else { throw Failure.gitUnavailable }
        let destination = destination(folder: folder, id: id, home: fileManager.homeDirectoryForCurrentUser)
        let root = destination.deletingLastPathComponent().deletingLastPathComponent()
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: false)
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments(folder: folder, destination: destination)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        while process.isRunning {
            try Task.checkCancellation()
            if ProcessInfo.processInfo.systemUptime >= deadline { throw Failure.timedOut }
            try await Task.sleep(for: .milliseconds(50))
        }
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else { throw Failure.gitFailed(process.terminationStatus) }
        return destination
    }

    static func destination(folder: URL, id: UUID, home: URL) -> URL {
        home.appendingPathComponent(".codex/worktrees", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent(folder.standardizedFileURL.lastPathComponent, isDirectory: true)
    }

    static func arguments(folder: URL, destination: URL) -> [String] {
        ["-C", folder.path, "worktree", "add", "--detach", destination.path, "HEAD"]
    }
}
