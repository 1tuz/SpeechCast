import SwiftUI

/// The add control: pictures only, and the composer shows it while the harness reads them.
struct AgentAttachmentMenu: View {
    let onAttach: () -> Void

    var body: some View {
        Menu {
            Button("Attach Image…", systemImage: "photo", action: onAttach)
        } label: {
            ComposerControlLabel(showsChevron: false) { ComposerSymbol(name: "plus") }
        }
        .composerMenu()
        .help(String(localized: "Attach an image"))
        .accessibilityLabel(String(localized: "Attach an image"))
    }
}
