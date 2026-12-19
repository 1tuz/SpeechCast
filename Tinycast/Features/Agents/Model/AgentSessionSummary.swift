import Foundation

/// What a widget says about a session, derived by the coordinator so cards never hold a session.
struct AgentSessionSummary: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    let project: String
    let harness: String
    let state: AgentSessionState
    let activity: AgentActivity?
    let usage: ACPUsage?
    let quota: [ACPQuota.Pool]
    let updatedAt: Date?
    let isConnected: Bool
}
