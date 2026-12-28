import Foundation

enum HotKeyBinding: Hashable, Sendable, Codable {
    case combo(KeyShortcut)
    case doubleTap(DoubleTapModifier)
    case modifier(ModifierKey)
    case doubleModifier(ModifierKey)
    case globe
    case doubleGlobe

    /// One string per keycap, so every display site renders all bindings through one path.
    @MainActor var keycaps: [String] {
        switch self {
        case .combo(let shortcut): shortcut.keycaps
        case .doubleTap(let modifier): modifier.keycaps
        case .modifier(let key): key.keycaps
        case .doubleModifier(let key):
            key.modifier?.keycaps ?? [ModifierKey.globeGlyph, ModifierKey.globeGlyph]
        case .globe: [ModifierKey.globeGlyph]
        case .doubleGlobe: [ModifierKey.globeGlyph, ModifierKey.globeGlyph]
        }
    }

    @MainActor var readableShortcut: String {
        switch self {
        case .doubleModifier(let key): return "2× " + key.keycaps.joined(separator: " ")
        case .doubleTap(let modifier): return "2× " + modifier.glyph
        case .doubleGlobe: return "2× " + ModifierKey.globeGlyph
        case .modifier, .globe: return keycaps.joined(separator: " ")
        case .combo:
            return keycaps.map { $0 == HyperKeyPhysicalKey.hyperGlyph ? "Hyper" : $0 }.joined(separator: " + ")
        }
    }

    var recorderPrefix: String? {
        switch self {
        case .modifier(let key): key.side.map { String($0.prefix(1)) }
        default: nil
        }
    }

    @MainActor var recorderKeycaps: [String] {
        recorderPrefix == nil ? keycaps : Array(keycaps.dropFirst())
    }

    var shortcut: KeyShortcut? {
        if case .combo(let shortcut) = self { return shortcut }
        return nil
    }

    var usesModifierTapMonitor: Bool {
        switch self {
        case .combo: false
        case .doubleTap, .modifier, .doubleModifier, .globe, .doubleGlobe: true
        }
    }

    private var modifierKeys: Set<ModifierKey> {
        switch self {
        case .modifier(let key), .doubleModifier(let key): [key]
        case .globe, .doubleGlobe: [.globe]
        case .doubleTap(let modifier): Set(ModifierKey.allCases.filter { $0.modifier == modifier })
        case .combo: []
        }
    }

    func conflicts(with other: Self) -> Bool {
        if self == other { return true }
        guard !modifierKeys.isDisjoint(with: other.modifierKeys) else { return false }
        switch (self, other) {
        case (.doubleTap, .doubleModifier), (.doubleModifier, .doubleTap): return true
        case (.globe, .modifier), (.modifier, .globe): return true
        case (.doubleGlobe, .doubleModifier), (.doubleModifier, .doubleGlobe): return true
        default: return false
        }
    }
}
