import Foundation

/// Pools of usage meters, from the agent-initiated `quota/status_update` notification (an unstable
/// extension consumed only when the agent advertised a `quota` capability).
struct ACPQuota: Equatable, Sendable, Codable {
    struct Pool: Equatable, Sendable, Codable {
        let id: String
        let label: String?
        let state: String?
        let meters: [Meter]
    }

    struct Meter: Equatable, Sendable, Codable {
        let id: String
        let label: String?
        let usedPercent: Double?
        let window: String?
        let resetsAt: Date?
    }

    private static let seconds = Date.ISO8601FormatStyle()
    private static let milliseconds = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    static func parse(_ params: JSONValue) -> [Pool]? {
        guard let object = params.objectValue, let rawPools = object["pools"]?.arrayValue else { return nil }
        var pools: [Pool] = []
        for raw in rawPools {
            guard let pool = raw.objectValue, let id = nonempty(pool["id"]?.stringValue) else { continue }
            var meters: [Meter] = []
            for rawMeter in pool["meters"]?.arrayValue ?? [] {
                guard let meter = rawMeter.objectValue,
                      let meterID = nonempty(meter["id"]?.stringValue) else { continue }
                meters.append(Meter(id: meterID, label: nonempty(meter["label"]?.stringValue),
                                    usedPercent: meter["usedPercent"]?.doubleValue,
                                    window: nonempty(meter["window"]?.stringValue),
                                    resetsAt: meter["resetsAt"]?.stringValue.flatMap(date)))
            }
            pools.append(Pool(id: id, label: nonempty(pool["label"]?.stringValue),
                              state: nonempty(pool["state"]?.stringValue), meters: meters))
        }
        return pools
    }

    private static func date(_ value: String) -> Date? {
        if let date = try? milliseconds.parse(value) { return date }
        return try? seconds.parse(value)
    }
}
