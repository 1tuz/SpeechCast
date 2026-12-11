import Foundation

/// Built-in carousel cards. Raw values are the persisted slot ids.
enum WidgetKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case speech
    case clipboard
    case calendar
    case system
    case storage
    case notes
    case focus
    case nowPlaying
    case weather
    case git
    case quicklinks
    case snippets
    case favorites

    var id: String { rawValue }

    var title: String {
        switch self {
        case .speech: String(localized: "Speech")
        case .clipboard: String(localized: "Clipboard")
        case .calendar: String(localized: "Calendar")
        case .system: String(localized: "System")
        case .storage: String(localized: "Storage")
        case .notes: String(localized: "Notes")
        case .focus: String(localized: "Focus")
        case .nowPlaying: String(localized: "Now Playing")
        case .weather: String(localized: "Weather")
        case .git: String(localized: "Git")
        case .quicklinks: String(localized: "Quicklinks")
        case .snippets: String(localized: "Snippets")
        case .favorites: String(localized: "Favorites")
        }
    }

    var symbol: String {
        switch self {
        case .speech: "waveform"
        case .clipboard: "doc.on.clipboard"
        case .calendar: "calendar"
        case .system: "gauge.with.dots.needle.67percent"
        case .storage: "internaldrive"
        case .notes: "note.text"
        case .focus: "timer"
        case .nowPlaying: "music.note"
        case .weather: "cloud.sun"
        case .git: "arrow.triangle.branch"
        case .quicklinks: "link"
        case .snippets: "text.quote"
        case .favorites: "star"
        }
    }

    /// Shown under the search field until the person changes the strip.
    static let defaults: [WidgetKind] = [.speech, .clipboard, .calendar, .system]
}

enum WidgetSpan: String, Codable, CaseIterable, Sendable {
    case compact
    case wide

    var title: String {
        switch self {
        case .compact: String(localized: "Compact")
        case .wide: String(localized: "Wide")
        }
    }
}

enum WidgetScrollDirection: String, Codable, CaseIterable, Sendable {
    case horizontal, vertical
}

/// Per-card options. Empty fields mean "use the feature's own store".
struct WidgetSlotSettings: Codable, Equatable, Sendable {
    var gitPaths: [String]
    var weatherPlace: String
    var focusMinutes: Int
    /// Note ids pinned on this card. Notes itself has no pin field.
    var pinnedNoteIDs: [String]

    static let empty = WidgetSlotSettings(
        gitPaths: [], weatherPlace: "", focusMinutes: 25, pinnedNoteIDs: [])

    var clampedFocusMinutes: Int { min(240, max(5, focusMinutes)) }
}

struct WidgetSlot: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var span: WidgetSpan
    var settings: WidgetSlotSettings

    static func builtin(_ kind: WidgetKind, span: WidgetSpan = .compact) -> WidgetSlot {
        WidgetSlot(id: kind.rawValue, span: span, settings: .empty)
    }
}

struct WidgetBoard: Codable, Equatable, Sendable {
    var enabled: Bool
    var slots: [WidgetSlot]
    /// Horizontal content offset, restored when the strip comes back.
    var scrollOffset: Double
    /// Missing in older boards; horizontal remains the default.
    var scrollDirection: WidgetScrollDirection?

    static let standard = WidgetBoard(
        enabled: true,
        slots: WidgetKind.defaults.map { .builtin($0) },
        scrollOffset: 0)

    func slot(_ id: String) -> WidgetSlot? { slots.first { $0.id == id } }
}

enum WidgetID {
    static func builtin(_ id: String) -> WidgetKind? { WidgetKind(rawValue: id) }
    static func jsonName(_ id: String) -> String? { suffix(id, prefix: "json:") }
    static func scriptName(_ id: String) -> String? { suffix(id, prefix: "script:") }
    static func extensionWidget(_ id: String) -> (extensionName: String, widget: String)? {
        guard let rest = suffix(id, prefix: "ext:") else { return nil }
        let parts = rest.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        return (parts[0], parts[1])
    }

    private static func suffix(_ id: String, prefix: String) -> String? {
        guard id.hasPrefix(prefix) else { return nil }
        let name = String(id.dropFirst(prefix.count))
        return name.isEmpty ? nil : name
    }
}

/// Point snapping for the strip. The last legal offset may sit between cards when the tail is short.
enum WidgetLayout {
    static func snap(
        offset: CGFloat, widths: [CGFloat], gap: CGFloat, viewport: CGFloat, inset: CGFloat = 0
    ) -> CGFloat {
        guard !widths.isEmpty, viewport > 0 else { return 0 }
        var starts: [CGFloat] = []
        var cursor: CGFloat = 0
        for width in widths {
            starts.append(cursor)
            cursor += width + gap
        }
        let content = max(0, cursor - gap) + inset * 2
        let maxOffset = max(0, content - viewport)
        let clamped = min(max(0, offset), maxOffset)
        starts.append(maxOffset)
        let nearest = starts.min { abs($0 - clamped) < abs($1 - clamped) } ?? 0
        return min(nearest, maxOffset)
    }

    static func step(
        offset: CGFloat, widths: [CGFloat], gap: CGFloat, viewport: CGFloat, inset: CGFloat, forward: Bool
    ) -> CGFloat {
        guard !widths.isEmpty, viewport > 0 else { return 0 }
        let content = widths.reduce(0, +) + gap * CGFloat(max(0, widths.count - 1)) + inset * 2
        let limit = max(0, content - viewport)
        var cursor: CGFloat = 0
        var targets: [CGFloat] = [0]
        for width in widths.dropLast() {
            cursor += width + gap
            targets.append(min(cursor, limit))
        }
        targets.append(limit)
        if forward { return targets.first(where: { $0 > offset + 0.5 }) ?? limit }
        return targets.reversed().first(where: { $0 < offset - 0.5 }) ?? 0
    }

    static func cardWidth(span: WidgetSpan, unit: CGFloat, gap: CGFloat) -> CGFloat {
        span == .wide ? unit * 2 + gap : unit
    }
}

/// Declarative widget content; presentation is supplied by the host.
struct JSONWidgetDocument: Codable, Equatable, Sendable {
    var schemaVersion: Int
    var template: String
    var title: String
    var subtitle: String?
    /// Absent on a status card.
    var items: [JSONWidgetItem]?
    var symbol: String?
    var value: String?
    var unit: String?
    var progress: Double?
    var samples: [Double]?
    var image: String?
    var targetDate: String?
    var url: String?
    var appBundleID: String?
    var expanded: JSONWidgetDetails?

    static let supportedTemplates: Set<String> = [
        "status", "list", "stats", "chart", "media", "timer", "controls"
    ]

    var unsupportedReason: String? {
        guard schemaVersion == 1 else {
            return String(localized: "Unsupported widget schema \(schemaVersion). This host reads schema 1.")
        }
        guard Self.supportedTemplates.contains(template) else {
            return String(
                localized: "Unsupported widget template “\(template)”.")
        }
        if let detailTemplate = expanded?.template, !Self.supportedTemplates.contains(detailTemplate) {
            return String(localized: "Unsupported widget template “\(detailTemplate)”.")
        }
        return nil
    }
}

struct JSONWidgetDetails: Codable, Equatable, Sendable {
    var template: String?
    var subtitle: String?
    var items: [JSONWidgetItem]?
    var value: String?
    var unit: String?
    var progress: Double?
    var samples: [Double]?
    var image: String?
    var targetDate: String?
    var url: String?
    var appBundleID: String?
}

extension JSONWidgetDocument {
    var detailDocument: JSONWidgetDocument {
        guard let expanded else { return self }
        var result = self
        result.template = expanded.template ?? template
        result.subtitle = expanded.subtitle ?? subtitle
        result.items = expanded.items ?? items
        result.value = expanded.value ?? value
        result.unit = expanded.unit ?? unit
        result.progress = expanded.progress ?? progress
        result.samples = expanded.samples ?? samples
        result.image = expanded.image ?? image
        result.targetDate = expanded.targetDate ?? targetDate
        result.url = expanded.url ?? url
        result.appBundleID = expanded.appBundleID ?? appBundleID
        result.expanded = nil
        return result
    }
}

struct JSONWidgetItem: Codable, Equatable, Sendable {
    var id: String?
    var title: String
    var subtitle: String?
    var symbol: String?
    var url: String?
    var appBundleID: String?
    var isOn: Bool?
    var onURL: String?
    var offURL: String?
}

enum JSONWidgetAction {
    static func webURL(_ raw: String?) -> URL? {
        guard let raw, let url = URL(string: raw),
            ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil
        else { return nil }
        return url
    }
}
