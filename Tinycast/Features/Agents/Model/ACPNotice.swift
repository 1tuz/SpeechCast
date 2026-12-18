import Foundation

struct ACPNotice: Identifiable, Equatable, Sendable, Codable {
    enum Severity: Equatable, Sendable, Codable {
        case info
        case warning
        case error
        case other(String)
    }

    let id: String
    let severity: Severity
    let title: String
    let description: String?

    // Notices carry no protocol id, so each occurrence gets its own.
    init(severity: Severity, title: String, description: String?) {
        id = UUID().uuidString
        self.severity = severity
        self.title = title
        self.description = description
    }
}
