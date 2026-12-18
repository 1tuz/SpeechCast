import Foundation

enum AgentWorkspace {
    enum Failure: LocalizedError {
        case invalidFolder
        case gitUnavailable
        case gitFailed(Int32)
        case timedOut
        case removalFailed(Int32)
        case removalTimedOut
        case unsafeWorktree

        var errorDescription: String? {
            switch self {
            case .invalidFolder: String(localized: "The workspace folder is unavailable or inaccessible.")
            case .gitUnavailable: String(localized: "Git is unavailable.")
            case .gitFailed(let status): String(localized: "Git could not create the worktree (exit status \(status)).")
            case .timedOut: String(localized: "Creating the worktree timed out.")
            case .removalFailed(let status): String(localized: "Git could not remove the worktree (exit status \(status)).")
            case .removalTimedOut: String(localized: "Removing the worktree timed out.")
            case .unsafeWorktree: String(
                localized: "The worktree has changes, ignored files, or a different commit and was not removed.")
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
        let destination = destination(folder: folder, id: id, root: root())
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
        let commit = try await gitOutput(
            ["-C", destination.path, "rev-parse", "--verify", "HEAD"], in: destination.deletingLastPathComponent())
        guard !commit.isEmpty else { throw Failure.unsafeWorktree }
        try Data(commit.utf8).write(to: marker(destination), options: .withoutOverwriting)
        return destination
    }

    static func root() -> URL {
        AppPaths.applicationSupport().appendingPathComponent("Agent Worktrees", isDirectory: true)
    }

    /// A `.git` entry in the folder or an ancestor; for a folder under home the walk stops at home.
    /// String paths, because `URL.deletingLastPathComponent` climbs into `/..` at the root.
    static func isGitRepository(_ folder: URL) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        var current = folder.standardizedFileURL.path
        while true {
            if (try? FileManager.default.contentsOfDirectory(atPath: current))?.contains(".git") == true {
                return true
            }
            let parent = (current as NSString).deletingLastPathComponent
            if parent == current || current == home { return false }
            if current.hasPrefix(home), !parent.hasPrefix(home) { return false }
            current = parent
        }
    }

    static func destination(folder: URL, id: UUID, root: URL) -> URL {
        root
            .appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent(folder.standardizedFileURL.lastPathComponent, isDirectory: true)
    }

    static func isManaged(_ folder: URL, id: UUID, root: URL) -> Bool {
        guard folder.isFileURL, root.isFileURL else { return false }
        let parent = folder.standardizedFileURL.deletingLastPathComponent()
        return parent.lastPathComponent == id.uuidString
            && parent.deletingLastPathComponent() == root.standardizedFileURL
            && parent.resolvingSymlinksInPath() == parent
            && folder.standardizedFileURL.resolvingSymlinksInPath() == folder.standardizedFileURL
    }

    private static func marker(_ folder: URL) -> URL {
        folder.deletingLastPathComponent().appendingPathComponent("initial-commit")
    }

    @concurrent static func remove(folder: URL, id: UUID) async throws {
        guard isManaged(folder, id: id, root: root()) else { throw Failure.invalidFolder }
        let parent = folder.deletingLastPathComponent()
        let saved = try String(contentsOf: marker(folder), encoding: .utf8)
        let current = try await gitOutput(["-C", folder.path, "rev-parse", "--verify", "HEAD"], in: parent)
        let status = try await gitOutput(
            ["-C", folder.path, "status", "--porcelain", "--ignored", "--untracked-files=all"], in: parent)
        let reflog = try await gitOutput(["-C", folder.path, "reflog", "show", "--format=%H", "HEAD"], in: parent)
        let initial = saved.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !initial.isEmpty, saved == current, status.isEmpty,
              !reflog.isEmpty, reflog.split(whereSeparator: \.isNewline).allSatisfy({ $0 == initial })
        else { throw Failure.unsafeWorktree }
        _ = try await gitOutput(["-C", folder.path, "worktree", "remove", folder.path], in: parent)
        _ = unlink(marker(folder).path)
        _ = rmdir(parent.path)
    }

    @concurrent private static func gitOutput(_ arguments: [String], in parent: URL) async throws -> String {
        let output = parent.appendingPathComponent(UUID().uuidString)
        guard FileManager.default.createFile(atPath: output.path, contents: nil) else { throw Failure.invalidFolder }
        defer { _ = unlink(output.path) }
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        while process.isRunning {
            try Task.checkCancellation()
            if ProcessInfo.processInfo.systemUptime >= deadline { throw Failure.removalTimedOut }
            try await Task.sleep(for: .milliseconds(50))
        }
        guard process.terminationStatus == 0 else { throw Failure.removalFailed(process.terminationStatus) }
        let size = (try FileManager.default.attributesOfItem(atPath: output.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size <= 4096 else { throw Failure.unsafeWorktree }
        return try String(contentsOf: output, encoding: .utf8)
    }

    static func arguments(folder: URL, destination: URL) -> [String] {
        ["-C", folder.path, "worktree", "add", "--detach", destination.path, "HEAD"]
    }
}
