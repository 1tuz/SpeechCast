import Foundation

/// What the composer may show for one target, decided from what the harness advertised.
struct AgentComposerState: Equatable {
    var isSendEnabled = false
    var isStopEnabled = false
    var canAttachImages = false
    var showsModelMenu = false
    var showsModeMenu = false
    var showsComputerUse = false
    var showsWorktree = false
    /// A new task edits its server grants; a session only states what it received.
    var grantsAreEditable = false

    /// A session reads its own handshake, the new task the preflight report.
    static func make(
        report: AgentHarnessReport?, state: AgentSessionState?, options: ACPSessionOptions?,
        capabilities: ACPCapabilities?, hasComputerServers: Bool, isGitRepository: Bool,
        draft: String, isRecording: Bool, isConfirming: Bool
    ) -> AgentComposerState {
        var composer = AgentComposerState()
        let written = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !isRecording && !isConfirming
        if let state {
            composer.isStopEnabled = state == .running || state == .awaitingApproval
                || state == .controllingComputer
            composer.isSendEnabled = state == .ready && written
            composer.canAttachImages = capabilities?.promptImages == true
            composer.showsModelMenu = options?.model != nil
            composer.showsModeMenu = options?.modes.isEmpty == false || options?.modeOption != nil
        } else {
            composer.isSendEnabled = written
            composer.grantsAreEditable = true
            // A choice must apply when the session opens, so the options capability must hold.
            let applicable = report?.isReachable == true && report?.capabilities?.sessionOptions == true
            composer.canAttachImages = report?.capabilities?.promptImages == true
            composer.showsModelMenu = applicable && report?.options?.model != nil
            composer.showsModeMenu = applicable
                && (report?.options?.modes.isEmpty == false || report?.options?.modeOption != nil)
        }
        composer.showsComputerUse = hasComputerServers
        composer.showsWorktree = isGitRepository
        return composer
    }
}
