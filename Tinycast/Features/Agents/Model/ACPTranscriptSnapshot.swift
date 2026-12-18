import Foundation

/// The persisted copy of a session's live state: a bounded transcript, the plans and the session
/// options, saved beside the history index so a resumed session keeps its conversation.
struct ACPTranscriptSnapshot: Codable, Equatable, Sendable {
    var transcript: ACPTranscript
    var plans: ACPPlans
    var usage: ACPUsage?
    var options: ACPSessionOptions?
    var savedAt: Date

    init(transcript: ACPTranscript, plans: ACPPlans, usage: ACPUsage?, options: ACPSessionOptions?,
         savedAt: Date) {
        self.transcript = transcript
        self.plans = plans
        self.usage = usage
        self.options = options
        self.savedAt = savedAt
    }

    mutating func trimmed() {
        transcript = transcript.bounded(itemCount: Self.itemCount, textLimit: Self.textLimit,
                                        mediaLimit: Self.mediaLimit)
    }

    private static let itemCount = 400
    private static let textLimit = 16 * 1024
    private static let mediaLimit = 32 * 1024
}
