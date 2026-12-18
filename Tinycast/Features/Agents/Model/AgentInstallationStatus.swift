import Foundation

/// One adapter's installation fact, mirrored from the main app's discovery for Settings to show.
struct AgentInstallationStatus: Codable, Equatable, Sendable {
    var harnessID: String
    var isInstalled: Bool
    var executable: String?
    var requiresAdapter: Bool
}
