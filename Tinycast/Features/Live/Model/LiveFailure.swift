import Foundation

enum LiveFailure: LocalizedError {
    case scope, unavailable, stale, refused, noSpeech, noPlan, confidential, noChange
    case accessibility, permissionRequired, notFound, ambiguous

    var errorDescription: String? {
        switch self {
        case .scope: String(localized: "Choose an allowed running app in Live settings.")
        case .unavailable: String(localized: "The selected Live tool or mode is unavailable.")
        case .stale: String(localized: "The target changed. Check the window and try again.")
        case .refused: String(localized: "Action cancelled.")
        case .noSpeech: String(localized: "Select a streaming model in Speech Runtime.")
        case .noPlan: String(localized: "Try a document command or select an installed local planner in Live settings.")
        case .confidential: String(localized: "Live skipped potentially sensitive input.")
        case .noChange: String(localized: "The action ran, but Live could not verify a change.")
        case .permissionRequired: String(localized: "Accessibility permission required")
        case .accessibility:
            String(localized: "Allow Accessibility in Privacy & Security to highlight controls.")
        case .notFound: String(localized: "The control was not found in the window.")
        case .ambiguous: String(localized: "Several controls share this name, so Live will not guess.")
        }
    }
}
