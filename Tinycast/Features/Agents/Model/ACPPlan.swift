import Foundation

struct ACPPlan: Identifiable, Equatable, Sendable, Codable {
    enum Source: Equatable, Sendable, Codable {
        case items([Entry])
        case markdown(content: String, path: String?)
    }

    struct Entry: Equatable, Sendable, Codable {
        enum Priority: String, Sendable, Codable {
            case high, medium, low
        }

        enum Status: String, Sendable, Codable {
            case pending
            case inProgress = "in_progress"
            case completed
        }

        let content: String
        let priority: Priority
        let status: Status
    }

    let id: String
    let source: Source

    // The unversioned `plan` update carries a checklist without an id.
    static let legacyID = "plan"

    var entries: [Entry]? {
        guard case .items(let entries) = source else { return nil }
        return entries
    }

    var completedCount: Int {
        entries?.filter { $0.status == .completed }.count ?? 0
    }
}
