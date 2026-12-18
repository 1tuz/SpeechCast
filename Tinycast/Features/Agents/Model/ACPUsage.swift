import Foundation

struct ACPUsage: Equatable, Sendable, Codable {
    struct Cost: Equatable, Sendable, Codable {
        let amount: Double
        let currency: String
    }

    let used: Int
    let size: Int
    let cost: Cost?

    var fraction: Double? {
        guard size > 0 else { return nil }
        return Double(used) / Double(size)
    }
}
