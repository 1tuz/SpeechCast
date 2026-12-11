import AppKit
import SwiftUI

struct WidgetFace: View {
    @Environment(AppCore.self) private var core
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot
    var isPreview = false
    @State private var showCatalog = false
    @State private var showDetails = false
    @State private var hovering = false

    var body: some View {
        Group {
            if let kind = WidgetID.builtin(slot.id) {
                builtin(kind)
            } else if WidgetID.jsonName(slot.id) != nil || WidgetID.scriptName(slot.id) != nil {
                JSONWidgetFace(slot: slot)
            } else if WidgetID.extensionWidget(slot.id) != nil {
                unsupportedExtension
            } else {
                WidgetCardChrome(title: slot.id, symbol: "questionmark") {
                    Text("Unknown widget")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
        }
        .environment(\.widgetSpan, slot.span)
        .overlay(alignment: .topTrailing) {
            if !isPreview && (WidgetID.builtin(slot.id) != nil || widgets.cache.documents[slot.id]?.expanded != nil) {
                Button { showDetails = true } label: {
                    Image(systemName: "chevron.up.right")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.Colors.widgetSecondary)
                .opacity(hovering || showDetails ? 1 : 0)
                .allowsHitTesting(hovering || showDetails)
                .accessibilityLabel(Text("Show widget details"))
                .help("Show widget details")
                .popover(isPresented: $showDetails, arrowEdge: .bottom) {
                    details
                        .environment(\.widgetSpan, .wide)
                        .frame(width: 320, height: 170)
                        .padding(8)
                }
            }
        }
        .onHover { hovering = $0 }
        .onScrollVisibilityChange(threshold: 0.1) { visible in
            guard !isPreview else { return }
            if visible { widgets.cardDidAppear(slot.id) } else { widgets.cardDidDisappear(slot.id) }
        }
        .onDisappear { if !isPreview { widgets.cardDidDisappear(slot.id) } }
        .contextMenu {
            Button("Widget Catalog") { showCatalog = true }
            Button("Remove") { widgets.remove(slot.id) }
        }
        .popover(isPresented: $showCatalog) {
            WidgetCatalogView().frame(width: 420, height: 480)
        }
    }

    @ViewBuilder
    private var details: some View {
        if let kind = WidgetID.builtin(slot.id) {
            builtin(kind)
        } else if let document = widgets.cache.documents[slot.id] {
            WidgetCardChrome(title: document.title, symbol: document.symbol ?? "square.dashed") {
                ScrollView {
                    JSONWidgetContent(document: document.detailDocument, isExpanded: true)
                }
            }
        }
    }

    @ViewBuilder
    private func builtin(_ kind: WidgetKind) -> some View {
        switch kind {
        case .speech: SpeechWidget()
        case .clipboard: ClipboardWidget()
        case .calendar: CalendarWidget()
        case .system: SystemWidget()
        case .storage: StorageWidget()
        case .notes: NotesWidget(slot: slot)
        case .focus: FocusWidget(slot: slot)
        case .nowPlaying: NowPlayingWidget()
        case .weather: WeatherWidget(slot: slot)
        case .git: GitWidget()
        case .quicklinks: QuicklinksWidget()
        case .snippets: SnippetsWidget()
        case .favorites: FavoritesWidget(wide: slot.span == .wide)
        }
    }

    private var unsupportedExtension: some View {
        let name = WidgetID.extensionWidget(slot.id)?.widget ?? slot.id
        return WidgetCardChrome(title: name, symbol: "puzzlepiece.extension") {
            WidgetState(message: String(localized: "Unknown widget"), symbol: "puzzlepiece.extension")
        }
    }
}

private struct SpeechWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(AppCore.self) private var core
    @Environment(AppSettings.self) private var settings
    @State private var status: SpeechRuntimeStatus = .unknown

    var body: some View {
        WidgetCardChrome(title: WidgetKind.speech.title, symbol: WidgetKind.speech.symbol) {
            let layout = span == .wide
                ? AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.xl))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.sm))
            layout {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    WidgetStatus(message: statusTitle, active: isReady)
                    if core.dictation.phase == .listening {
                        TimelineView(.animation(minimumInterval: 1 / 15)) { timeline in
                            HStack(alignment: .center, spacing: 2) {
                                ForEach(0..<7, id: \.self) { index in
                                    Capsule().fill(Theme.Colors.textSecondary)
                                        .frame(width: 3, height: bar(index, at: timeline.date))
                                }
                            }
                            .frame(height: 16)
                        }
                    }
                }
                Spacer(minLength: 0)
                Button { core.dictation.toggle() } label: {
                    Label(core.dictation.isActive ? "Stop" : "Start dictation",
                          systemImage: core.dictation.isActive ? "stop.fill" : "mic")
                }
                .buttonStyle(WidgetActionStyle())
            }
        }
        .task {
            status = await core.speechRuntime.probe(model: settings.dictationModel)
        }
    }

    private var isReady: Bool {
        if case .ready = status { return true }
        return false
    }

    private var statusTitle: String {
        if core.dictation.phase != .idle { return core.dictation.phaseTitle }
        if case .ready = status { return String(localized: "Ready") }
        return status.summary
    }

    private func bar(_ index: Int, at date: Date) -> CGFloat {
        let wave = abs(sin(date.timeIntervalSinceReferenceDate * 8 + Double(index)))
        return 3 + CGFloat(core.dictation.level) * 14 * wave
    }
}

private struct ClipboardWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(AppCore.self) private var core

    var body: some View {
        WidgetCardChrome(title: WidgetKind.clipboard.title, symbol: WidgetKind.clipboard.symbol) {
            let items = Array(core.clipboardStore.items.prefix(span == .wide ? 6 : 3))
            if items.isEmpty {
                WidgetState(message: String(localized: "Clipboard is empty"))
            } else {
                WidgetList {
                    ForEach(items) { item in
                        Button {
                            _ = core.clipboardCoordinator.activate(item)
                        } label: {
                            HStack(spacing: 4) {
                                if item.kind == .image {
                                    WidgetThumbnail(url: core.clipboardStore.imageURL(for: item), size: .row,
                                                    copyingWith: ClipboardTextWorker.executable)
                                } else {
                                    Text(preview(item))
                                        .font(.caption)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(WidgetActionStyle())
                    }
                }
            }
        }
    }

    private func preview(_ item: ClipboardItem) -> String {
        if let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            return text.replacingOccurrences(of: "\n", with: " ")
        }
        switch item.kind {
        case .image: return String(localized: "Image")
        case .file: return item.filePath.map { URL(fileURLWithPath: $0).lastPathComponent }
            ?? String(localized: "File")
        case .text: return String(localized: "Text")
        }
    }
}

private struct CalendarWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(AppCore.self) private var core
    @Environment(MeetingClock.self) private var clock

    var body: some View {
        WidgetCardChrome(title: WidgetKind.calendar.title, symbol: WidgetKind.calendar.symbol) {
            if let meeting = next {
                let layout = span == .wide
                    ? AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.xl))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
                layout {
                    Text(meeting.start, style: .time)
                        .modifier(WidgetPrimaryValue())
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text(meeting.title).font(.caption.weight(.medium)).lineLimit(span == .wide ? 2 : 1)
                    HStack {
                        Text(UpcomingWindow.countdown(to: meeting.start, now: clock.now, locale: .current))
                            .font(.caption2)
                            .foregroundStyle(Theme.Colors.textSecondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if meeting.link != nil {
                            Button("Join") { core.calendarCoordinator.join(meeting) }
                                .buttonStyle(WidgetActionStyle())
                                .font(.caption.weight(.semibold))
                        }
                    }
                    }
                }
            } else if core.calendarStore.access != .granted {
                WidgetState(message: String(localized: "Calendar access is off"), symbol: "lock")
            } else {
                WidgetState(message: String(localized: "No upcoming meeting"))
            }
        }
    }

    private var next: MeetingEvent? {
        if let card = core.calendarCoordinator.cardedMeeting { return card }
        return core.calendarStore.events
            .filter { !$0.isDeclined && $0.end > clock.now }
            .min { $0.start < $1.start }
    }
}

private struct SystemWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(WidgetCoordinator.self) private var widgets

    var body: some View {
        WidgetCardChrome(title: WidgetKind.system.title, symbol: WidgetKind.system.symbol) {
            let layout = span == .wide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.xl))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.md))
            layout {
                meter("CPU", widgets.cache.cpu)
                meter("RAM", widgets.cache.memoryTotal > 0
                    ? widgets.cache.memoryUsed / widgets.cache.memoryTotal : 0)
            }
        }
    }

    private func meter(_ title: String, _ fraction: Double) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(title).foregroundStyle(Theme.Colors.textSecondary)
                Spacer(minLength: 0)
                Text("\(Int((fraction * 100).rounded()))%")
                    .monospacedDigit()
            }
            .font(.caption)
            WidgetProgress(value: fraction)
        }
    }
}

private struct StorageWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(WidgetCoordinator.self) private var widgets

    var body: some View {
        WidgetCardChrome(title: WidgetKind.storage.title, symbol: WidgetKind.storage.symbol) {
            if let volume = widgets.cache.volumes.first(where: { $0.isInternal }) ?? widgets.cache.volumes.first {
                let layout = span == .wide
                    ? AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.xl))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
                layout {
                    WidgetValue(value: ByteCountFormatter.string(fromByteCount: volume.freeBytes, countStyle: .file))
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text(volume.name).font(.caption).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                        WidgetProgress(value: volume.totalBytes > 0
                            ? Double(volume.freeBytes) / Double(volume.totalBytes) : 0)
                    }
                }
            } else {
                WidgetState(message: String(localized: "Reading disks…"))
            }
        }
    }
}

private struct NotesWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(AppCore.self) private var core
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot

    var body: some View {
        WidgetCardChrome(title: WidgetKind.notes.title, symbol: WidgetKind.notes.symbol) {
            let notes = listed
            if notes.isEmpty {
                WidgetState(message: String(localized: "No notes"))
            } else {
                WidgetList {
                    ForEach(notes.prefix(span == .wide ? 6 : 3)) { note in
                        Button {
                            core.notesCoordinator.open(note.id)
                        } label: {
                            Text(note.displayTitle)
                                .font(.caption)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(WidgetActionStyle())
                        .contextMenu {
                            Button(slot.settings.pinnedNoteIDs.contains(note.id.rawValue) ? "Unpin" : "Pin") {
                                widgets.updateSettings(slot.id) { settings in
                                    if let index = settings.pinnedNoteIDs.firstIndex(of: note.id.rawValue) {
                                        settings.pinnedNoteIDs.remove(at: index)
                                    } else {
                                        settings.pinnedNoteIDs.insert(note.id.rawValue, at: 0)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var listed: [NoteSummary] {
        let notes = core.notesStore.summaries
        let pinned = slot.settings.pinnedNoteIDs.compactMap { id in
            notes.first { $0.id.rawValue == id }
        }
        let rest = notes.filter { !slot.settings.pinnedNoteIDs.contains($0.id.rawValue) }
        return pinned + rest
    }
}

private struct FocusWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(AppCore.self) private var core
    var slot: WidgetSlot

    var body: some View {
        WidgetCardChrome(title: WidgetKind.focus.title, symbol: WidgetKind.focus.symbol) {
            let layout = span == .wide
                ? AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.xl))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            layout {
                WidgetValue(value: core.focus.isActive ? core.focus.clockText
                    : String(format: "%02d:00", slot.settings.clampedFocusMinutes))
                if span == .wide { Spacer(minLength: 0) }
                HStack(spacing: Theme.Spacing.md) {
                    if core.focus.isActive {
                        Button(core.focus.isPaused ? "Resume" : "Pause") {
                            if core.focus.isPaused { core.focus.resume() } else { core.focus.pause() }
                        }
                        Button("Reset") { core.focus.finish() }
                    } else {
                        Button("Start session") {
                            _ = core.focus.start(minutes: slot.settings.clampedFocusMinutes)
                        }
                    }
                }
                .buttonStyle(WidgetActionStyle())
            }
        }
    }
}

private struct NowPlayingWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(WidgetCoordinator.self) private var widgets

    var body: some View {
        let playing = widgets.cache.nowPlaying
        WidgetCardChrome(title: WidgetKind.nowPlaying.title, symbol: WidgetKind.nowPlaying.symbol) {
            let layout = span == .wide
                ? AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.xl))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            layout {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if playing?.hasItem == true {
                        Text(playing?.title ?? "").font(.caption.weight(.medium)).lineLimit(1)
                        if let artist = playing?.artist, !artist.isEmpty {
                            Text(artist).font(.caption2).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                        }
                    } else {
                        WidgetState(message: String(localized: "Nothing playing"))
                    }
                }
                if span == .wide { Spacer(minLength: 0) }
                HStack(spacing: Theme.Spacing.lg) {
                    Button { Task.detached { NowPlayingProbe.previous() } } label: {
                        Image(systemName: "backward.fill")
                    }
                    Button { Task.detached { NowPlayingProbe.toggle() } } label: {
                        Image(systemName: playing?.playing == true ? "pause.fill" : "play.fill")
                    }
                    Button { Task.detached { NowPlayingProbe.next() } } label: {
                        Image(systemName: "forward.fill")
                    }
                }
                .buttonStyle(WidgetActionStyle())
                .font(.caption)
            }
        }
    }
}

private struct WeatherWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot

    var body: some View {
        WidgetCardChrome(title: WidgetKind.weather.title, symbol: WidgetKind.weather.symbol) {
            if slot.settings.weatherPlace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("Set a city in the widget catalog.")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(3)
            } else if let weather = widgets.cache.weather {
                let layout = span == .wide
                    ? AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.xl))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
                layout {
                    HStack(spacing: Theme.Spacing.xs) {
                        SymbolImage(name: weather.symbol, size: 16)
                        WidgetValue(value: "\(Int(weather.celsius.rounded()))°")
                    }
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text(weather.summary).font(.caption2).lineLimit(1)
                        if let low = weather.low, let high = weather.high {
                            Text("\(Int(low.rounded()))°–\(Int(high.rounded()))°")
                                .font(.caption2)
                                .foregroundStyle(Theme.Colors.textSecondary)
                        }
                    }
                }
            } else {
                Text("Loading \(slot.settings.weatherPlace)…")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
    }
}

private struct GitWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(WidgetCoordinator.self) private var widgets

    var body: some View {
        WidgetCardChrome(title: WidgetKind.git.title, symbol: WidgetKind.git.symbol) {
            if widgets.cache.git.isEmpty {
                Text("Add repository paths in the catalog.")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(3)
            } else {
                WidgetList {
                    ForEach(widgets.cache.git.prefix(span == .wide ? 6 : 3)) { repo in
                        Button {
                            NSWorkspace.shared.open(URL(fileURLWithPath: (repo.path as NSString).expandingTildeInPath))
                        } label: {
                            HStack {
                                Text(URL(fileURLWithPath: repo.path).lastPathComponent).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(repo.branch).lineLimit(1)
                            }
                            .font(.caption2)
                        }
                        .buttonStyle(WidgetActionStyle())
                    }
                }
            }
        }
    }
}

private struct QuicklinksWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(AppCore.self) private var core

    var body: some View {
        WidgetCardChrome(title: WidgetKind.quicklinks.title, symbol: WidgetKind.quicklinks.symbol) {
            let links = core.quicklinks.enabled.sorted { ($0.pinnedAt ?? .distantPast) > ($1.pinnedAt ?? .distantPast) }
            if links.isEmpty {
                WidgetState(message: String(localized: "No quicklinks"))
            } else {
                WidgetList {
                    ForEach(links.prefix(span == .wide ? 6 : 3)) { link in
                        Button {
                            core.quicklinkCoordinator.openQuicklink(id: link.id)
                        } label: {
                            Label(link.name, systemImage: link.iconSymbol ?? Quicklink.sfSymbol)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .buttonStyle(WidgetActionStyle())
                    }
                }
            }
        }
    }
}

private struct SnippetsWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(AppCore.self) private var core

    var body: some View {
        WidgetCardChrome(title: WidgetKind.snippets.title, symbol: WidgetKind.snippets.symbol) {
            let rows = core.snippetsStore.browserRows(matching: "")
            if rows.isEmpty {
                WidgetState(message: String(localized: "No snippets"))
            } else {
                WidgetList {
                    ForEach(rows.prefix(span == .wide ? 6 : 3)) { row in
                        Button {
                            core.snippetCoordinator.expandSnippetFromPalette(id: row.id)
                        } label: {
                            Text(row.snippet.name.isEmpty ? (row.snippet.keyword ?? "Snippet") : row.snippet.name)
                                .font(.caption)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(WidgetActionStyle())
                    }
                }
            }
        }
    }
}

private struct FavoritesWidget: View {
    @Environment(AppCore.self) private var core
    var wide: Bool

    var body: some View {
        WidgetCardChrome(title: WidgetKind.favorites.title, symbol: WidgetKind.favorites.symbol) {
            let entries = favorites
            if entries.isEmpty {
                WidgetState(message: String(localized: "No favorites"))
            } else {
                let columns = wide ? 6 : 4
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 4) {
                    ForEach(entries.prefix(columns)) { entry in
                        Button {
                            core.launcherCoordinator.launch(entry)
                        } label: {
                            VStack(spacing: 2) {
                                AppIconView(app: entry, pointSize: 24)
                                    .frame(width: 24, height: 24)
                                Text(entry.name).font(.caption2).lineLimit(1)
                            }
                        }
                        .buttonStyle(WidgetActionStyle())
                    }
                }
            }
        }
    }

    private var favorites: [AppEntry] {
        core.favorites.keys.compactMap { key in
            core.appIndex.apps.first { $0.preferenceKey == key }
        }
    }
}

private struct JSONWidgetFace: View {
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot

    var body: some View {
        if let error = widgets.cache.documentErrors[slot.id] {
            WidgetCardChrome(title: slot.id, symbol: "exclamationmark.triangle") {
                WidgetState(message: error, symbol: "exclamationmark.triangle")
            }
        } else if let document = widgets.cache.documents[slot.id] {
            WidgetCardChrome(title: document.title, symbol: document.symbol ?? "square.dashed") {
                JSONWidgetContent(document: document)
            }
        } else {
            WidgetCardChrome(title: slot.id, symbol: "square.dashed") {
                WidgetState(message: String(localized: "Widget file is not in Application Support/widgets."))
            }
        }
    }

}

struct JSONWidgetContent: View {
    @Environment(\.widgetSpan) private var span
    var document: JSONWidgetDocument
    var isExpanded = false

    @ViewBuilder
    var body: some View {
        switch document.template {
        case "status":
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                if let value = document.value { WidgetValue(value: value, unit: document.unit) }
                if let subtitle = document.subtitle { WidgetState(message: subtitle) }
                action(document)
            }
        case "stats":
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                if let value = document.value { WidgetValue(value: value, unit: document.unit) }
                if let subtitle = document.subtitle { WidgetState(message: subtitle) }
                if let progress = document.progress { WidgetProgress(value: progress) }
            }
        case "chart":
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                if let value = document.value { WidgetValue(value: value, unit: document.unit) }
                if let samples = document.samples, samples.filter(\.isFinite).count > 1 {
                    WidgetSparkline(samples: Array(samples.suffix(120)))
                } else {
                    WidgetState(message: String(localized: "No data"))
                }
            }
        case "timer":
            if let raw = document.targetDate, let date = ISO8601DateFormatter().date(from: raw) {
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    WidgetCountdown(date: date)
                    if let subtitle = document.subtitle { WidgetState(message: subtitle) }
                    action(document)
                }
            } else {
                WidgetState(message: String(localized: "No data"))
            }
        case "media":
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                if let image = document.image, image.hasPrefix("/") {
                    WidgetThumbnail(url: URL(fileURLWithPath: image), size: .artwork)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if let value = document.value { Text(value).font(.caption.weight(.medium)).lineLimit(span == .wide ? 2 : 1) }
                    if let subtitle = document.subtitle { WidgetState(message: subtitle) }
                    action(document)
                }
            }
        case "list", "controls":
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                if let subtitle = document.subtitle { WidgetState(message: subtitle) }
                WidgetList {
                    ForEach(Array((document.items ?? []).prefix(
                        isExpanded ? 50 : (span == .wide ? 4 : 3)).enumerated()), id: \.offset) { _, item in
                            itemRow(item)
                    }
                }
            }
        default:
            WidgetState(message: document.unsupportedReason ?? String(localized: "No data"))
        }
    }

    @ViewBuilder
    private func action(_ document: JSONWidgetDocument) -> some View {
        if document.url != nil || document.appBundleID != nil {
            Button { open(url: document.url, appBundleID: document.appBundleID) } label: {
                Label(String(localized: "Open"), systemImage: "arrow.up.right")
            }.buttonStyle(WidgetActionStyle())
        }
    }

    @ViewBuilder
    private func itemRow(_ item: JSONWidgetItem) -> some View {
        if let isOn = item.isOn {
            if let onURL = JSONWidgetAction.webURL(item.onURL),
                let offURL = JSONWidgetAction.webURL(item.offURL) {
                WidgetJSONToggle(title: item.title, initialValue: isOn, onURL: onURL, offURL: offURL)
            } else {
                WidgetState(message: String(localized: "Invalid control URL"), symbol: "exclamationmark.triangle")
            }
        } else if item.url != nil || item.appBundleID != nil {
            Button { open(url: item.url, appBundleID: item.appBundleID) } label: { rowLabel(item) }
                .buttonStyle(WidgetActionStyle())
        } else {
            rowLabel(item)
        }
    }

    private func rowLabel(_ item: JSONWidgetItem) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            if let symbol = item.symbol { SymbolImage(name: symbol, size: 12) }
            Text(item.title).lineLimit(1)
            if span == .wide, let subtitle = item.subtitle {
                Spacer(minLength: 0)
                Text(subtitle).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func open(url: String?, appBundleID: String?) {
        if let target = JSONWidgetAction.webURL(url) {
            NSWorkspace.shared.open(target)
        } else if let appBundleID,
            let application = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appBundleID)
        {
            NSWorkspace.shared.open(application)
        }
    }
}

private struct WidgetJSONToggle: View {
    let title: String
    let initialValue: Bool
    let onURL: URL
    let offURL: URL
    @State private var value: Bool?
    @State private var isPending = false
    @State private var failed = false
    @State private var request: Task<Void, Never>?

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            WidgetToggle(title: title, isOn: Binding(
                get: { value ?? initialValue },
                set: { update($0) }))
                .disabled(isPending)
            if failed {
                SymbolImage(name: "exclamationmark.triangle", size: 12)
                    .foregroundStyle(.red)
                    .accessibilityLabel(Text("Request failed"))
            }
        }
        .onChange(of: initialValue) {
            request?.cancel()
            request = nil
            isPending = false
            value = initialValue
        }
        .onDisappear {
            request?.cancel()
            request = nil
            isPending = false
        }
    }

    private func update(_ desired: Bool) {
        guard !isPending else { return }
        isPending = true
        failed = false
        request = Task { @MainActor in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.urlCache = nil
            configuration.timeoutIntervalForRequest = 10
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            do {
                let (_, response) = try await session.data(from: desired ? onURL : offURL)
                guard !Task.isCancelled else { return }
                isPending = false
                guard let response = response as? HTTPURLResponse,
                    (200..<300).contains(response.statusCode) else {
                    failed = true
                    return
                }
                value = desired
            } catch {
                guard !Task.isCancelled else { return }
                isPending = false
                failed = true
            }
        }
    }
}
