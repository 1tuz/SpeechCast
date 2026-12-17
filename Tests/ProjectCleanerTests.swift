import Foundation

@main
struct ProjectCleanerTests {
    static func main() throws {
        precondition(ProjectCleanerPolicy.isArtifact("node_modules", siblingNames: []))
        precondition(ProjectCleanerPolicy.isArtifact("target", siblingNames: ["Cargo.toml"]))
        precondition(!ProjectCleanerPolicy.isArtifact("target", siblingNames: []))
        precondition(ProjectCleanerPolicy.isArtifact("build", siblingNames: ["build.gradle.kts"]))
        precondition(!ProjectCleanerPolicy.isArtifact("build", siblingNames: ["package.json"]))
        precondition(ProjectCleanerPolicy.isArtifact(".build", siblingNames: ["Package.swift"]))
        precondition(!ProjectCleanerPolicy.isArtifact(".git", siblingNames: []))
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = parent.appendingPathComponent("project")
        try FileManager.default.createDirectory(at: root.appendingPathComponent(".git"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        try Data().write(to: root.appendingPathComponent("Cargo.toml"))
        let target = root.appendingPathComponent("target")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 8192).write(to: target.appendingPathComponent("output"))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("node_modules"), withDestinationURL: parent)
        let derived = parent.appendingPathComponent("DerivedData")
        let output = derived.appendingPathComponent("Project-hash")
        let project = root.appendingPathComponent("Project.xcodeproj")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["WorkspacePath": project.path], format: .xml, options: 0)
        try info.write(to: output.appendingPathComponent("info.plist"))
        let found = ProjectCleanerScanner.scan(paths: [root.path], derivedDataRoot: derived)
        precondition(found.count == 2)
        let targetItem = found.first { $0.url.lastPathComponent == "target" }!
        let derivedItem = found.first { $0.url.lastPathComponent == "Project-hash" }!
        precondition(targetItem.bytes > 0 && targetItem.sizeIsComplete)
        precondition(ProjectCleanerScanner.canTrash(targetItem))
        precondition(ProjectCleanerScanner.canTrash(derivedItem))
        try FileManager.default.moveItem(at: target, to: root.appendingPathComponent("old-target"))
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        precondition(!ProjectCleanerScanner.canTrash(targetItem))
        try Data().write(to: output.appendingPathComponent("info.plist"))
        precondition(!ProjectCleanerScanner.canTrash(derivedItem))
        precondition(FileManager.default.fileExists(atPath: root.appendingPathComponent("Cargo.toml").path))
    }
}
