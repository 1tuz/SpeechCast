import SwiftUI

struct FileShelfSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.fileShelfEnabled) {
                    SettingsRowTitle(.fileShelfOptions, "Enable File Shelf")
                }
                Toggle(isOn: $settings.fileShelfSavesContents) {
                    SettingsRowTitle(.fileShelfOptions, "Save shelf contents")
                }
                Toggle(isOn: $settings.fileShelfHidesWhenEmpty) {
                    SettingsRowTitle(.fileShelfOptions, "Hide empty shelf")
                }
                Toggle(isOn: $settings.fileShelfShowsThumbnails) {
                    SettingsRowTitle(.fileShelfOptions, "Show thumbnails")
                }
            } header: {
                SettingsSectionHeader(.fileShelfOptions)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.fileShelf)
    }
}
