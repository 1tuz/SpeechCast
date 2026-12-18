import Foundation

/// One Computer Use backend the main app found, named the way the preference stores it.
struct ComputerUseChoice: Identifiable, Codable, Equatable, Sendable {
    var name: String
    var title: String

    var id: String { name }
}
