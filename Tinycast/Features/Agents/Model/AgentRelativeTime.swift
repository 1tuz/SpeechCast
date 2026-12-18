import Foundation

/// Compact relative timestamps for the sidebar: "Now", narrow units, then the date once it is old.
enum AgentRelativeTime {
    static func string(from date: Date?, now: Date, locale: Locale = .current) -> String {
        guard let date else { return "" }
        let elapsed = max(0, now.timeIntervalSince(date))
        if elapsed < 60 { return String(localized: "Now") }
        if elapsed < 3_600 {
            return units(elapsed, allowed: [.minutes], locale: locale)
        }
        if elapsed < 86_400 {
            return units(elapsed, allowed: [.hours], locale: locale)
        }
        if elapsed < 7 * 86_400 {
            return units(elapsed, allowed: [.days], locale: locale)
        }
        return date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale))
    }

    private static func units(
        _ seconds: TimeInterval, allowed: Set<Duration.UnitsFormatStyle.Unit>, locale: Locale
    ) -> String {
        Duration.seconds(seconds)
            .formatted(.units(allowed: allowed, width: .narrow, maximumUnitCount: 1).locale(locale))
    }
}
