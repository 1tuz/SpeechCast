import Foundation

@main
struct WidgetGitProbeTests {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try git(directory, ["init", "-q"])
        try git(directory, ["-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                            "commit", "--allow-empty", "-qm", "Initial"])
        // Exceed a pipe buffer: waiting for git before draining stdout used to deadlock here.
        for index in 0..<4_000 {
            let name = String(format: "untracked-%05d-file-for-status.txt", index)
            try Data().write(to: directory.appendingPathComponent(name))
        }
        let snapshots = GitProbe.status(paths: [directory.path])
        precondition(snapshots.count == 1 && snapshots[0].dirty)
        precondition(snapshots[0].summary == String(localized: "Changes"))
        for index in 4_000..<8_000 {
            let name = String(format: "untracked-%05d-file-for-status.txt", index)
            try Data().write(to: directory.appendingPathComponent(name))
        }
        let oversized = GitProbe.status(paths: [directory.path])
        precondition(oversized.count == 1 && oversized[0].summary == String(localized: "Unavailable"),
                     "an oversized status must not be reported as clean")
        print("Large Git status: passed")
    }

    private static func git(_ directory: URL, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", directory.path] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        precondition(process.terminationStatus == 0)
    }
}
