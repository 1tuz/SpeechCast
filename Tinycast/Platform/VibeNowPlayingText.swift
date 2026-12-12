import Foundation

struct VibeNowPlayingFields: Equatable, Sendable {
    var title: String
    var artist: String
}

enum VibeNowPlayingText {
    static func parse(_ labels: [String]) -> VibeNowPlayingFields? {
        let timePattern = #"^\d{1,3}:\d{2}(?::\d{2})?$"#
        let trailingTimePattern = #"\s+\d{1,3}:\d{2}(?::\d{2})?$"#
        var names: [String] = []
        var times = 0
        for label in labels {
            var value = label.trimmingCharacters(in: .whitespacesAndNewlines)
            if value.range(of: timePattern, options: .regularExpression) != nil {
                times += 1
                continue
            }
            while let range = value.range(of: trailingTimePattern, options: .regularExpression) {
                value.removeSubrange(range)
                times += 1
            }
            if !value.isEmpty { names.append(value) }
        }
        guard times >= 2, !names.isEmpty else { return nil }
        if names.count == 1 { return VibeNowPlayingFields(title: names[0], artist: "") }
        return VibeNowPlayingFields(title: names[1], artist: names[0])
    }
}
