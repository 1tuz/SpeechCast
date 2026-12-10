import AppKit
import SwiftUI

struct WidgetFace: View {
    @Environment(AppCore.self) private var core
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot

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
        .onAppear { widgets.cardDidAppear(slot.id) }
        .onDisappear { widgets.cardDidDisappear(slot.id) }
        .contextMenu { Button("Remove") { widgets.remove(slot.id) } }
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
            Text("Raycast widget templates are not supported. This host draws status and list JSON only.")
                .font(.caption2)
                .foregroundStyle(Theme.Colors.textSecondary)
                .lineLimit(4)
        }
    }
}

private struct SpeechWidget: View {
    @Environment(AppCore.self) private var core

    var body: some View {
        WidgetCardChrome(title: WidgetKind.speech.title, symbol: WidgetKind.speech.symbol) {
            VStack(alignment: .leading, spacing: 2) {
                Text(core.dictation.isActive ? core.dictation.phaseTitle : core.speechRuntime.status.summary)
                    .font(.caption2)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                Text(core.dictation.transcript.isEmpty
                    ? String(localized: "No transcript yet") : core.dictation.transcript)
                    .font(.caption)
                    .lineLimit(1)
                TimelineView(.animation(minimumInterval: 1 / 15, paused: !core.dictation.isActive)) { timeline in
                    HStack(alignment: .center, spacing: 2) {
                        ForEach(0..<7, id: \.self) { index in
                            Capsule()
                                .fill(Theme.Colors.textSecondary)
                                .frame(width: 3, height: bar(index, at: timeline.date))
                        }
                    }
                    .frame(height: 16, alignment: .center)
                }
            }
        }
        .onTapGesture { core.dictation.toggle() }
        .help("Toggle dictation")
    }

    private func bar(_ index: Int, at date: Date) -> CGFloat {
        guard core.dictation.isActive else { return 3 }
        let wave = abs(sin(date.timeIntervalSinceReferenceDate * 8 + Double(index)))
        return 3 + CGFloat(core.dictation.level) * 14 * wave
    }
}

private struct ClipboardWidget: View {
    @Environment(AppCore.self) private var core

    var body: some View {
        WidgetCardChrome(title: WidgetKind.clipboard.title, symbol: WidgetKind.clipboard.symbol) {
            let items = Array(core.clipboardStore.items.prefix(3))
            if items.isEmpty {
                Text("Clipboard is empty")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(items) { item in
                        Button {
                            _ = core.clipboardCoordinator.activate(item)
                        } label: {
                            Text(preview(item))
                                .font(.caption)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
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
    @Environment(AppCore.self) private var core
    @Environment(MeetingClock.self) private var clock

    var body: some View {
        WidgetCardChrome(title: WidgetKind.calendar.title, symbol: WidgetKind.calendar.symbol) {
            if let meeting = next {
                VStack(alignment: .leading, spacing: 2) {
                    Text(meeting.title).font(.caption.weight(.medium)).lineLimit(1)
                    Text(UpcomingWindow.countdown(to: meeting.start, now: clock.now, locale: .current))
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                    if meeting.link != nil {
                        Button("Join") { core.calendarCoordinator.join(meeting) }
                            .buttonStyle(.plain)
                            .font(.caption.weight(.semibold))
                    }
                }
            } else if core.calendarStore.access != .granted {
                Text("Calendar access is off")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
            } else {
                Text("No upcoming meeting")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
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
    @Environment(WidgetCoordinator.self) private var widgets

    var body: some View {
        WidgetCardChrome(title: WidgetKind.system.title, symbol: WidgetKind.system.symbol) {
            VStack(alignment: .leading, spacing: 4) {
                meter("CPU", widgets.cache.cpu)
                meter("RAM", widgets.cache.memoryTotal > 0
                    ? widgets.cache.memoryUsed / widgets.cache.memoryTotal : 0)
                HStack(alignment: .bottom, spacing: 1) {
                    ForEach(Array(widgets.cache.cpuHistory.enumerated()), id: \.offset) { _, value in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Theme.Colors.textSecondary)
                            .frame(width: 3, height: max(2, 14 * value))
                    }
                }
                .frame(height: 14, alignment: .bottom)
            }
        }
    }

    private func meter(_ title: String, _ fraction: Double) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.caption2).frame(width: 28, alignment: .leading)
            GeometryReader { geo in
                Capsule().fill(Theme.Colors.cardStroke)
                Capsule()
                    .fill(Theme.Colors.textSecondary)
                    .frame(width: geo.size.width * min(1, max(0, fraction)))
            }
            .frame(height: 4)
            Text("\(Int((fraction * 100).rounded()))%")
                .font(.caption2.monospacedDigit())
                .frame(width: 32, alignment: .trailing)
        }
    }
}

private struct StorageWidget: View {
    @Environment(WidgetCoordinator.self) private var widgets

    var body: some View {
        WidgetCardChrome(title: WidgetKind.storage.title, symbol: WidgetKind.storage.symbol) {
            let volumes = widgets.cache.volumes
            if volumes.isEmpty {
                Text("Reading disks…")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(volumes.prefix(3)) { volume in
                        HStack {
                            Image(systemName: volume.isInternal ? "internaldrive" : "externaldrive")
                            Text(volume.name).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(ByteCountFormatter.string(fromByteCount: volume.freeBytes, countStyle: .file))
                        }
                        .font(.caption2)
                    }
                }
            }
        }
    }
}

private struct NotesWidget: View {
    @Environment(AppCore.self) private var core
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot

    var body: some View {
        WidgetCardChrome(title: WidgetKind.notes.title, symbol: WidgetKind.notes.symbol) {
            let notes = listed
            if notes.isEmpty {
                Text("No notes")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(notes.prefix(3)) { note in
                        Button {
                            core.notesCoordinator.open(note.id)
                        } label: {
                            Text(note.displayTitle)
                                .font(.caption)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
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
    @Environment(AppCore.self) private var core
    var slot: WidgetSlot

    var body: some View {
        WidgetCardChrome(title: WidgetKind.focus.title, symbol: WidgetKind.focus.symbol) {
            VStack(alignment: .leading, spacing: 4) {
                Text(core.focus.isActive ? core.focus.clockText : "\(slot.settings.clampedFocusMinutes) min")
                    .font(.title3.monospacedDigit().weight(.medium))
                HStack(spacing: 8) {
                    if core.focus.isActive {
                        Button(core.focus.isPaused ? "Resume" : "Pause") {
                            if core.focus.isPaused { core.focus.resume() } else { core.focus.pause() }
                        }
                        Button("Reset") { core.focus.finish() }
                    } else {
                        Button("Start") {
                            _ = core.focus.start(minutes: slot.settings.clampedFocusMinutes)
                        }
                    }
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.semibold))
            }
        }
    }
}

private struct NowPlayingWidget: View {
    @Environment(WidgetCoordinator.self) private var widgets

    var body: some View {
        let playing = widgets.cache.nowPlaying
        WidgetCardChrome(title: WidgetKind.nowPlaying.title, symbol: WidgetKind.nowPlaying.symbol) {
            VStack(alignment: .leading, spacing: 2) {
                if playing?.hasItem == true {
                    if let app = playing?.appName, !app.isEmpty {
                        Text(app).font(.caption2).foregroundStyle(Theme.Colors.textTertiary).lineLimit(1)
                    }
                    Text(playing?.title ?? "").font(.caption.weight(.medium)).lineLimit(1)
                    Text(playing?.artist ?? "").font(.caption2).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                } else {
                    Text(String(localized: "Nothing playing"))
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                    Text(String(localized: "Start playback in any app that feeds Control Center."))
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .lineLimit(2)
                }
                HStack(spacing: 10) {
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
                .buttonStyle(.plain)
                .font(.caption)
            }
        }
    }
}

private struct WeatherWidget: View {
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
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: weather.symbol)
                        Text("\(Int(weather.celsius.rounded()))°")
                            .font(.title3.weight(.medium))
                    }
                    Text(weather.summary).font(.caption2).lineLimit(1)
                    if let low = weather.low, let high = weather.high {
                        Text("\(Int(low.rounded()))°–\(Int(high.rounded()))°")
                            .font(.caption2)
                            .foregroundStyle(Theme.Colors.textSecondary)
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
    @Environment(WidgetCoordinator.self) private var widgets

    var body: some View {
        WidgetCardChrome(title: WidgetKind.git.title, symbol: WidgetKind.git.symbol) {
            if widgets.cache.git.isEmpty {
                Text("Add repository paths in the catalog.")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(3)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(widgets.cache.git.prefix(3)) { repo in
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
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct QuicklinksWidget: View {
    @Environment(AppCore.self) private var core

    var body: some View {
        WidgetCardChrome(title: WidgetKind.quicklinks.title, symbol: WidgetKind.quicklinks.symbol) {
            let links = core.quicklinks.enabled.sorted { ($0.pinnedAt ?? .distantPast) > ($1.pinnedAt ?? .distantPast) }
            if links.isEmpty {
                Text("No quicklinks")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(links.prefix(3)) { link in
                        Button {
                            core.quicklinkCoordinator.openQuicklink(id: link.id)
                        } label: {
                            Label(link.name, systemImage: link.iconSymbol ?? Quicklink.sfSymbol)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct SnippetsWidget: View {
    @Environment(AppCore.self) private var core

    var body: some View {
        WidgetCardChrome(title: WidgetKind.snippets.title, symbol: WidgetKind.snippets.symbol) {
            let rows = core.snippetsStore.browserRows(matching: "")
            if rows.isEmpty {
                Text("No snippets")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(rows.prefix(3)) { row in
                        Button {
                            core.snippetCoordinator.expandSnippetFromPalette(id: row.id)
                        } label: {
                            Text(row.snippet.name.isEmpty ? (row.snippet.keyword ?? "Snippet") : row.snippet.name)
                                .font(.caption)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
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
                Text("No favorites")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
            } else {
                let columns = wide ? 6 : 4
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 4) {
                    ForEach(entries.prefix(columns)) { entry in
                        Button {
                            core.launcherCoordinator.launch(entry)
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: "app")
                                    .frame(height: 16)
                                Text(entry.name).font(.caption2).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var favorites: [AppEntry] {
        core.favorites.keys.compactMap { key in
            core.appIndex.apps.first { $0.id == key }
        }
    }
}

private struct JSONWidgetFace: View {
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot

    var body: some View {
        if let error = widgets.cache.documentErrors[slot.id] {
            WidgetCardChrome(title: slot.id, symbol: "exclamationmark.triangle") {
                Text(error).font(.caption2).foregroundStyle(Theme.Colors.textSecondary).lineLimit(4)
            }
        } else if let document = widgets.cache.documents[slot.id] {
            WidgetCardChrome(title: document.title, symbol: "square.dashed") {
                if document.template == "status" {
                    Text(document.subtitle ?? "").font(.caption).lineLimit(3)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        if let subtitle = document.subtitle {
                            Text(subtitle).font(.caption2).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                        }
                        ForEach(Array((document.items ?? []).prefix(3).enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.title).font(.caption).lineLimit(1)
                                if let subtitle = item.subtitle {
                                    Text(subtitle).font(.caption2).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
        } else {
            WidgetCardChrome(title: slot.id, symbol: "square.dashed") {
                Text("Widget file is not in Application Support/widgets.")
                    .font(.caption2)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(3)
            }
        }
    }
}
