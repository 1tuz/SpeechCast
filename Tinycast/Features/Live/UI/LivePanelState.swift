import Foundation
import Observation

@MainActor
@Observable
final class LivePanelState {
    var status: LivePanelStatus = .listening
    var transcription = ""
    var action = ""
    var agent = ""
    var backend = ""
    var model = ""
    var mode = ""
    var level: Float = 0
    var progress: Double?
    var isMicrophoneActive = false
    var isMuted = false
    var isPaused = false
    var isExpanded = true
    var onMute: () -> Void = {}
    var onPause: () -> Void = {}
    var onStop: () -> Void = {}
    var onOpenAgents: () -> Void = {}
    var onOpenSettings: () -> Void = {}
    var onDelegate: () -> Void = {}
    var onSubmit: (String) -> Void = { _ in }
}
