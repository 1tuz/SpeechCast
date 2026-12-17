import Foundation

struct ProjectCleanerCandidate: Identifiable, Equatable, Sendable {
    let url: URL
    let root: URL
    let boundary: URL
    let workspace: URL?
    let bytes: Int64
    let sizeIsComplete: Bool
    let device: UInt64
    let inode: UInt64
    var id: String { url.path }
}

enum ProjectCleanerPolicy {
    static func isArtifact(_ name: String, siblingNames: Set<String>) -> Bool {
        switch name {
        case "node_modules": return true
        case "DerivedData": return true
        case ".build": return siblingNames.contains("Package.swift")
        case ".next", "dist": return siblingNames.contains("package.json")
        case "target": return siblingNames.contains("Cargo.toml") || siblingNames.contains("pom.xml")
        case "build", ".gradle":
            return !siblingNames.isDisjoint(with: ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"])
        default: return false
        }
    }
}
