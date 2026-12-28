import Foundation

@main
struct SharedWindowManagerTests {
    static func main() {
        typealias Policy = SharedWindowManagerPolicy
        typealias Backend = SharedWindowManagerBackend
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else { fatalError(message) }
        }
        check(Policy.choose(.native, stableBarSource: nil, running: []) == .native, "native without tiler")
        if case .unavailable = Policy.choose(.native, stableBarSource: nil, running: [.aerospace]) {
        } else {
            fatalError("native geometry must not fight a running tiler")
        }
        check(
            Policy.choose(.automatic, stableBarSource: nil, running: []) == .native,
            "no manager")
        for backend in Backend.allCases {
            check(
                Policy.choose(.automatic, stableBarSource: nil, running: [backend]) == .external(backend),
                "automatic detection")
            check(
                Policy.choose(.automatic, stableBarSource: "spaces", running: [backend]) == .external(backend),
                "Spaces does not override tiler")
            check(
                Policy.choose(
                    .automatic, stableBarSource: backend.rawValue, running: [backend])
                    == .external(backend),
                "StableBar choice")
            check(
                Policy.choose(
                    SharedWindowManagerSelection(rawValue: backend.rawValue)!,
                    stableBarSource: nil, running: []) == .external(backend),
                "explicit selection does not fall back")
            check(
                Policy.command(.leftHalf, for: backend) == nil,
                "no arbitrary frame writes to tiled windows")
            check(Policy.command(.closeWindow, for: backend) != nil, "close mapping")
            check(
                Policy.workspace(1, moveWindow: true, backend: backend)
                    != Policy.workspace(1, moveWindow: false, backend: backend),
                "switch versus move")
        }
        if case .unavailable = Policy.choose(.automatic, stableBarSource: nil, running: [.rift, .yabai]) {
        } else {
            fatalError("ambiguous managers")
        }
        for selection in [SharedWindowManagerSelection.automatic, .native, .aerospace, .yabai] {
            if case .unavailable = Policy.choose(selection, stableBarSource: "aerospace", running: [.aerospace, .yabai]) {
            } else {
                fatalError("multiple active managers must refuse every selection")
            }
        }
        if case .unavailable = Policy.choose(.automatic, stableBarSource: "unknown", running: []) {
        } else {
            fatalError("unknown source")
        }
        check(
            Policy.workspace(1, moveWindow: false, backend: .rift)
                == ["execute", "workspace", "switch", "0"],
            "Rift zero-based switch")
        check(
            Policy.workspace(20, moveWindow: true, backend: .rift)
                == ["execute", "workspace", "move-window", "19"],
            "Rift zero-based move")
        check(
            Policy.command(.moveLeft, for: .rift) == ["execute", "layout", "move-node", "left"],
            "Rift move")
        check(
            Policy.command(.moveRight, for: .omniwm) == ["command", "move", "right"],
            "OmniWM move")
        check(Policy.command(.moveUp, for: .kiwidesk) == ["swap", "up"], "KiwiDesk swap")
        check(
            Policy.workspace(2, moveWindow: true, backend: .aerospace)
                == ["move-node-to-workspace", "--", "2"],
            "AeroSpace legacy mapping")
        check(
            Policy.workspace(2, moveWindow: false, backend: .yabai)
                == ["-m", "space", "--focus", "2"],
            "yabai legacy mapping")
        check(Backend.rift.cliName == "rift-cli" && Backend.omniwm.cliName == "omniwmctl", "actual executable names")
        check(Policy.bundledCLI(for: .aerospace) == nil, "never run AeroSpace.app as its CLI")
        check(Policy.bundledCLI(for: .omniwm) == "omniwmctl", "preserve separate bundled CLI")
        check(Backend.aerospace.probe == ["list-workspaces", "--focused"], "AeroSpace probe")
        check(Policy.command(.maximize, for: .aerospace) == ["fullscreen", "on"], "CLI maximize")
        check(Policy.command(.leftHalf, for: .aerospace) == nil, "left half requires precise placement")
        typealias Window = Policy.AeroWindow
        guard let tile = Window("123 321 h_accordion false"), let floating = Window("123 321 floating false")
        else { fatalError("AeroSpace layout parsing") }
        check(tile.restoreFullscreen == nil, "regular tile does not leave fullscreen")
        check(Window("123 321 h_accordion true")?.restoreFullscreen == ["fullscreen", "off", "--window-id", "123"],
              "restore reverses AeroSpace maximize on the same window")
        check(Window("123 321 h_tiles unknown") == nil, "reject ambiguous fullscreen state")
        check(!tile.floating && !tile.confirmsPlacement(of: tile), "never write frames to a tile")
        check(tile.layout("floating") == ["layout", "--window-id", "123", "floating"], "target original window")
        check(tile.layout("tiling") == ["layout", "--window-id", "123", "tiling"], "rollback original window")
        check(floating.confirmsPlacement(of: tile), "verified transition")
        for value in ["124 321 floating false", "123 322 floating false", "123 321 floating true",
                      "123 321 unknown false", "0 321 floating false", "123 321 floating", ""] {
            check(Window(value)?.confirmsPlacement(of: tile) != true, "reject changed or uncertain focus")
        }
        print("Shared window manager policy: passed")
    }
}
