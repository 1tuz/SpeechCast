import Foundation

/// What the composer may show for one target — a live session or the new task — decided in one
/// place from what the harness advertised, so no view re-derives a capability.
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

    /// `report` and `options`/`capabilities` are the new task's and the session's answers
    /// respectively: a session reads its own handshake, the new task the preflight report.
    /// `hasComputerServers` is the target's own fact: the session carries a Computer Use backend,
    /// or an eligible one exists for the new task.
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
            // A choice made here has to be applicable when the session opens, so the report must
            // advertise `sessionCapabilities.options` and still list the choice.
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
