enum SettingsTab: CaseIterable, Identifiable {
    case general, applications, systemSettings, systemActions, commands, quicklinks, appleShortcuts,
        fallbacks, clipboard, snippets, fileSearch, fileShelf, windowManagement, navigation, notes, calendar, focus,
        widgets, emoji, voice, ai, agents, live, quickActions, extensions, permissions, backup, about
    /// The case, never an index: a selectable `List` flattens section and row IDs together.
    var id: Self { self }

    init?(slug: String) {
        guard let tab = Self.allCases.first(where: { $0.slug == slug }) else { return nil }
        self = tab
    }

    /// `tinycast://settings/<slug>`; spelled out, so renaming a case never breaks a saved link.
    var slug: String {
        switch self {
        case .general: "general"
        case .applications: "applications"
        case .systemSettings: "system-settings"
        case .systemActions: "system-actions"
        case .commands: "commands"
        case .quicklinks: "quicklinks"
        case .appleShortcuts: "apple-shortcuts"
        case .fallbacks: "fallbacks"
        case .clipboard: "clipboard"
        case .snippets: "snippets"
        case .fileSearch: "file-search"
        case .fileShelf: "file-shelf"
        case .windowManagement: "window-management"
        case .navigation: "navigation"
        case .notes: "notes"
        case .calendar: "calendar"
        case .focus: "focus"
        case .widgets: "widgets"
        case .emoji: "emoji"
        case .voice: "voice"
        case .ai: "ai"
        case .agents: "agents"
        case .live: "live"
        case .quickActions: "quick-actions"
        case .extensions: "extensions"
        case .permissions: "permissions"
        case .backup: "backup"
        case .about: "about"
        }
    }

    var title: String {
        switch self {
        case .general: return String(localized: "General")
        case .applications: return String(localized: "Applications")
        case .systemSettings: return String(localized: "System Settings")
        case .systemActions: return String(localized: "System Actions")
        case .commands: return String(localized: "Commands")
        case .quicklinks: return String(localized: "Quicklinks")
        case .appleShortcuts: return String(localized: "Apple Shortcuts")
        case .fallbacks: return String(localized: "Fallbacks")
        case .ai: return String(localized: "AI")
        case .agents: return String(localized: "Agents")
        case .live: return String(localized: "Live")
        case .quickActions: return String(localized: "Quick Actions")
        case .fileSearch: return String(localized: "File Search")
        case .fileShelf: return String(localized: "File Shelf")
        case .notes: return String(localized: "Notes")
        case .snippets: return String(localized: "Snippets")
        case .navigation: return String(localized: "Navigation")
        case .windowManagement: return String(localized: "Window Management")
        case .clipboard: return String(localized: "Clipboard")
        case .emoji: return String(localized: "Emoji & Symbols")
        case .voice: return String(localized: "Voice")
        case .calendar: return String(localized: "Calendar")
        case .focus: return String(localized: "Focus")
        case .widgets: return String(localized: "Widgets")
        case .extensions: return String(localized: "Extensions")
        case .permissions: return String(localized: "Permissions")
        case .backup: return String(localized: "Backup")
        case .about: return String(localized: "About")
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "switch.2"
        case .applications: return "square.grid.2x2.fill"
        case .systemSettings: return "gearshape.fill"
        case .systemActions: return "bolt.fill"
        case .commands: return "terminal.fill"
        case .quicklinks: return "link"
        case .appleShortcuts: return "square.2.layers.3d.fill"
        case .fallbacks: return "arrow.turn.down.right"
        case .ai: return "sparkles"
        case .agents: return "chevron.left.forwardslash.chevron.right"
        case .live: return "waveform"
        case .quickActions: return "wand.and.sparkles"
        case .fileSearch: return "doc.text.magnifyingglass"
        case .fileShelf: return "tray"
        case .notes: return "text.page.fill"
        case .snippets: return "curlybraces"
        case .navigation: return "arrow.left.arrow.right"
        case .windowManagement: return "macwindow"
        case .clipboard: return "list.clipboard.fill"
        case .emoji: return "face.smiling.inverse"
        case .voice: return "waveform"
        case .calendar: return "calendar"
        case .focus: return "timer"
        case .widgets: return "square.grid.2x2.fill"
        case .extensions: return "puzzlepiece.extension.fill"
        case .permissions: return "lock.shield.fill"
        case .backup: return "arrow.up.arrow.down.circle.fill"
        case .about: return "info.circle.fill"
        }
    }

    var tint: IconTint {
        switch self {
        case .general, .systemSettings, .fallbacks, .about: return .gray
        case .commands, .navigation: return .graphite
        case .permissions, .quicklinks, .fileSearch, .fileShelf: return .blue
        case .applications, .agents, .live, .backup: return .cyan
        case .windowManagement: return .mint
        case .extensions: return .green
        case .notes: return .yellow
        case .systemActions, .emoji: return .orange
        case .calendar, .focus, .widgets: return .red
        case .appleShortcuts, .voice: return .pink
        case .ai: return .purple
        case .clipboard, .quickActions: return .indigo
        case .snippets: return .brown
        }
    }
}

/// Declaration order is display order; not `.Section`, which would shadow SwiftUI's `Section`.
enum SettingsSection: CaseIterable, Identifiable {
    case general, launcher, features, advanced
    /// See `SettingsTab.id`: distinct types keep the two namespaces from colliding.
    var id: Self { self }

    var title: String {
        switch self {
        case .general: return String(localized: "General")
        case .launcher: return String(localized: "Launcher")
        case .features: return String(localized: "Features")
        case .advanced: return String(localized: "Advanced")
        }
    }

    var tabs: [SettingsTab] {
        switch self {
        case .general: return [.general, .permissions]
        case .launcher:
            return [
                .applications, .systemSettings, .systemActions, .commands, .quicklinks,
                .appleShortcuts, .fallbacks
            ]
        case .features:
            // Everyday tools first; AI, agents and extensions are opt-in extras.
            return [
                .clipboard, .snippets, .fileSearch, .fileShelf, .windowManagement, .navigation, .notes,
                .calendar, .focus, .widgets, .emoji, .voice, .ai, .agents, .live, .quickActions, .extensions
            ]
        case .advanced: return [.backup, .about]
        }
    }
}

/// By slug, the spelling saved links use, so a renamed case still decodes.
extension SettingsTab: Codable {
    init(from decoder: any Decoder) throws {
        let slug = try decoder.singleValueContainer().decode(String.self)
        guard let tab = Self(slug: slug) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown tab \(slug)"))
        }
        self = tab
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(slug)
    }
}
