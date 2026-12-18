import Foundation

@main
struct AgentWorkspaceTests {
    static func main() async throws {
        let current = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        let id = UUID(uuidString: "C5EE5042-0000-4000-8000-000000000001")!
        let root = URL(fileURLWithPath: "/example root", isDirectory: true)
        let folder = URL(fileURLWithPath: "/repo with spaces/project", isDirectory: true)
        let destination = AgentWorkspace.destination(folder: folder, id: id, root: root)
        precondition(destination.path == "/example root/\(id.uuidString)/project")
        precondition(AgentWorkspace.isManaged(destination, id: id, root: root))
        precondition(!AgentWorkspace.isManaged(folder, id: id, root: root))
        precondition(AgentWorkspace.arguments(folder: folder, destination: destination) == [
            "-C", "/repo with spaces/project", "worktree", "add", "--detach", destination.path, "HEAD"
        ])
        let unchanged = try await AgentWorkspace.prepare(folder: current, worktree: false, id: id)
        precondition(unchanged == current)
        do {
            let absent = current.appendingPathComponent(UUID().uuidString)
            _ = try await AgentWorkspace.prepare(folder: absent, worktree: false, id: id)
            preconditionFailure("missing folder accepted")
        } catch AgentWorkspace.Failure.invalidFolder {}
        do {
            _ = try await AgentWorkspace.prepare(folder: URL(string: "https://example.com")!, worktree: false, id: id)
            preconditionFailure("non-file URL accepted")
        } catch AgentWorkspace.Failure.invalidFolder {}
        let gitRoot = FileManager.default.temporaryDirectory
            .appending(path: "ws-git-\(UUID().uuidString)", directoryHint: .isDirectory)
        let child = gitRoot.appending(path: "child", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: gitRoot.appending(path: ".git"), withIntermediateDirectories: true)
        precondition(AgentWorkspace.isGitRepository(gitRoot))
        precondition(AgentWorkspace.isGitRepository(child))
        let plain = FileManager.default.temporaryDirectory
            .appending(path: "ws-plain-\(UUID().uuidString)/deeper", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        precondition(!AgentWorkspace.isGitRepository(plain))
        try? FileManager.default.removeItem(at: gitRoot)
        try? FileManager.default.removeItem(at: plain.deletingLastPathComponent())
        print("Agent workspace: passed")
    }
}
