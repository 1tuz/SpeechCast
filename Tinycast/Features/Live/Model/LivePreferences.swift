import Foundation

struct LivePreferences: Codable, Equatable, Sendable {
    /// An ACP adapter's id; empty keeps every phrase on this Mac.
    var agent = ""
    var folder = ""
    var toolServerIDs: [String] = []
    var agentComputerUse = false
    var localPlannerModel = ""
    var localModel = ""
    var backend = ""
    var controlMode = "ask"
    var language = ""
    var voice = ""
    var targetBundleID = ""
    var allowApps = ""
    var denyApps = ""
    var voiceResponses = true
    var bargeIn = true
    var speechSensitivity = 0.5
    var voiceRate = 1.0
    var inactivityTimeout = 300
}
