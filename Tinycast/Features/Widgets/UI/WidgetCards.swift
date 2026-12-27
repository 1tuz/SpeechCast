import AppKit
import SwiftUI

struct WidgetFace: View {
    @Environment(AppCore.self) private var core
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot
    var isPreview = false
    var isExpanded = false
    var onToggleExpansion: (() -> Void)?
    @State private var showCatalog = false
    @State private var hovering = false

    var body: some View {
        Group {
            if let kind = WidgetID.builtin(slot.source) {
                builtin(kind)
            } else if WidgetID.jsonName(slot.source) != nil || WidgetID.scriptName(slot.source) != nil {
                JSONWidgetFace(slot: slot, isExpanded: isExpanded)
            } else if WidgetID.extensionWidget(slot.source) != nil {
                unsupportedExtension
            } else {
                WidgetCardChrome(title: slot.id, symbol: "questionmark") {
                    Text("Unknown widget")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
        }
        .environment(\.widgetSpan, isExpanded ? .wide : slot.span)
        .environment(\.widgetProfileName, slot.settings.profileName)
        .environment(\.widgetHeader, slot.settings.header)
        .environment(\.widgetItemLimit, max(1, slot.settings.itemLimit ?? Int.max))
        .overlay(alignment: .topTrailing) {
            if !isPreview && (WidgetID.builtin(slot.source) != nil || widgets.cache.documents[slot.source] != nil) {
                Button { onToggleExpansion?() } label: {
                    Image(systemName: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.Colors.widgetSecondary)
                .opacity(hovering || isExpanded ? 1 : 0)
                .allowsHitTesting(hovering || isExpanded)
                .accessibilityLabel(isExpanded ? Text("Collapse") : Text("Show widget details"))
                .help(isExpanded ? String(localized: "Collapse") : String(localized: "Show widget details"))
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Color.primary.opacity(hovering ? 0.025 : 0))
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            guard !isPreview else { return }
            switch slot.settings.doubleClickAction ?? .expand {
            case .expand: onToggleExpansion?()
            case .settings: showCatalog = true
            case .url:
                if let text = slot.settings.doubleClickURL,
                   let url = URL(string: text), url.scheme?.lowercased() == "https", url.host != nil {
                    NSWorkspace.shared.open(url)
                }
            }
        })
        .onScrollVisibilityChange(threshold: 0.1) { visible in
            guard !isPreview else { return }
            if visible { widgets.cardDidAppear(slot.id) } else { widgets.cardDidDisappear(slot.id) }
        }
        .onDisappear { if !isPreview { widgets.cardDidDisappear(slot.id) } }
        .modifier(WidgetMenuModifier(headerOnly: hasRowContextMenu) {
            if !isPreview && (WidgetID.builtin(slot.source) != nil || widgets.cache.documents[slot.source] != nil) {
                Button(isExpanded ? "Collapse" : "Show widget details") { onToggleExpansion?() }
            }
            Button("Widget Catalog") { showCatalog = true }
            Button("Remove") { widgets.removeAskingFirst(slot.id, core: core) }
        })
        .popover(isPresented: $showCatalog) {
            WidgetCatalogView(onDismiss: { showCatalog = false }, initialSelection: slot.id)
                .frame(width: 420, height: 480)
        }
    }

    private var hasRowContextMenu: Bool {
        switch WidgetID.builtin(slot.source) {
        case .localPorts, .ssh, .notes, .translator, .git, .docker, .endpoints, .cicd: true
        default: false
        }
    }

    private func openCatalog() { showCatalog = true }

    @ViewBuilder
    private func builtin(_ kind: WidgetKind) -> some View {
        switch kind {
        case .speech: SpeechWidget(slot: slot, isExpanded: isExpanded)
        case .clipboard: ClipboardWidget()
        case .calendar: CalendarWidget(isExpanded: isExpanded)
        case .system: SystemWidget(slot: slot)
        case .storage: StorageWidget()
        case .notes: NotesWidget(slot: slot)
        case .focus: FocusWidget(slot: slot, isExpanded: isExpanded)
        case .nowPlaying: NowPlayingWidget()
        case .weather: WeatherWidget(slot: slot, isExpanded: isExpanded, onConfigure: openCatalog)
        case .worldClock: WorldClockWidget(slot: slot)
        case .git: GitWidget(slot: slot, isExpanded: isExpanded, onConfigure: openCatalog)
        case .localPorts: LocalPortsWidget(isExpanded: isExpanded)
        case .projectCleaner: ProjectCleanerWidget(isExpanded: isExpanded, onConfigure: openCatalog)
        case .translator: TranslatorWidget(slot: slot, isExpanded: isExpanded)
        case .ocrCapture: OCRCaptureWidget(isExpanded: isExpanded)
        case .browserTabs: BrowserTabsWidget(isExpanded: isExpanded)
        case .endpoints: EndpointWidget(slot: slot, isExpanded: isExpanded, onConfigure: openCatalog)
        case .kubernetes: KubernetesWidget(slot: slot, isExpanded: isExpanded, onConfigure: openCatalog)
        case .docker: DockerWidget(slot: slot, isExpanded: isExpanded, onConfigure: openCatalog)
        case .ssh: SSHWidget(slot: slot, isExpanded: isExpanded, onConfigure: openCatalog)
        case .cicd: CIWidget(slot: slot, isExpanded: isExpanded, onConfigure: openCatalog)
        case .aiSessions: AgentSessionsWidget(isExpanded: isExpanded)
        case .aiUsage: AgentUsageWidget(isExpanded: isExpanded)
        case .quicklinks: QuicklinksWidget()
        case .snippets: SnippetsWidget()
        case .favorites: FavoritesWidget(wide: isExpanded || slot.span == .wide)
        }
    }

    private var unsupportedExtension: some View {
        let name = WidgetID.extensionWidget(slot.source)?.widget ?? slot.id
        return WidgetCardChrome(title: name, symbol: "puzzlepiece.extension") {
            WidgetState(message: String(localized: "Unknown widget"), symbol: "puzzlepiece.extension")
        }
    }
}

private struct WidgetMenuModifier<MenuItems: View>: ViewModifier {
    @Environment(\.metrics) private var metrics
    var headerOnly: Bool
    @ViewBuilder var menuItems: () -> MenuItems

    @ViewBuilder
    func body(content: Content) -> some View {
        if headerOnly {
            content.overlay(alignment: .topLeading) {
                Color.clear
                    .frame(height: metrics.scaled(28))
                    .padding(.trailing, metrics.scaled(30))
                    .contentShape(Rectangle())
                    .contextMenu(menuItems: menuItems)
            }
        } else {
            content.contextMenu(menuItems: menuItems)
        }
    }
}

/// A card with nothing to show yet offers the way to give it something.
struct WidgetConfigureButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            WidgetState(message: String(localized: "Configure…"), symbol: "gear")
        }
        .buttonStyle(.plain)
    }
}

/// A missing system grant can only be given in System Settings.
struct WidgetPrivacyButton: View {
    var action: () -> Void

    var body: some View {
        Button("Privacy Settings…", action: action)
            .buttonStyle(WidgetActionStyle())
    }
}

private struct SpeechWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(AppCore.self) private var core
    @Environment(AppSettings.self) private var settings
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot
    var isExpanded = false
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
                if isExpanded {
                    Toggle("Speech Runtime only", isOn: Binding(
                        get: { widgets.board.slot(slot.id)?.settings.speechRuntimeOnly ?? false },
                        set: { value in widgets.updateSettings(slot.id) { $0.speechRuntimeOnly = value } }))
                        .toggleStyle(.switch).controlSize(.mini)
                }
                if !(slot.settings.speechRuntimeOnly ?? false) {
                    Button { core.dictation.toggle() } label: {
                        Label(core.dictation.isActive ? "Stop" : "Start dictation",
                              systemImage: core.dictation.isActive ? "stop.fill" : "mic")
                    }
                    .buttonStyle(WidgetActionStyle())
                }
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
    @Environment(\.widgetItemLimit) private var itemLimit
    @Environment(\.widgetSpan) private var span
    @Environment(AppCore.self) private var core

    var body: some View {
        WidgetCardChrome(title: WidgetKind.clipboard.title, symbol: WidgetKind.clipboard.symbol) {
            let items = Array(core.clipboardStore.items.prefix(min(itemLimit, span == .wide ? 6 : 3)))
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
    @Environment(\.metrics) private var metrics
    var isExpanded = false
    @State private var selectedDate = Date()
    @State private var selectedEvents: [MeetingEvent] = []

    var body: some View {
        WidgetCardChrome(title: WidgetKind.calendar.title, symbol: WidgetKind.calendar.symbol) {
            if isExpanded {
                expandedCalendar
            } else if let meeting = next {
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
                accessLocked
            } else {
                WidgetState(message: String(localized: "No upcoming meeting"))
            }
        }
    }

    private var accessLocked: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            WidgetState(message: String(localized: "Calendar access is off"), symbol: "lock")
            WidgetPrivacyButton { Permissions.openCalendarSettings() }
        }
    }

    private var expandedCalendar: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.xl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                HStack {
                    Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
                    Spacer(minLength: 0)
                    Text(selectedDate.formatted(.dateTime.month(.abbreviated).year()))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }
                }
                .buttonStyle(.plain)
                .font(.system(size: metrics.scaled(9), weight: .medium))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                    ForEach(Array(monthDates.enumerated()), id: \.offset) { _, date in
                        if let date {
                            Button { selectedDate = date } label: {
                                Text(date.formatted(.dateTime.day()))
                                    .frame(maxWidth: .infinity)
                                    .background {
                                        if Calendar.current.isDate(date, inSameDayAs: selectedDate) {
                                            Capsule().fill(Theme.Colors.widgetSecondary.opacity(0.25))
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text(" ")
                        }
                    }
                }
                .font(.system(size: metrics.scaled(9)))
            }
            .frame(width: metrics.scaled(150))
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(selectedDate.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption.weight(.medium)).lineLimit(1)
                if core.calendarStore.access != .granted {
                    accessLocked
                } else if selectedEvents.isEmpty {
                    WidgetState(message: String(localized: "No events"))
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            ForEach(selectedEvents) { event in
                                HStack(spacing: Theme.Spacing.xs) {
                                    if !event.isAllDay {
                                        Text(event.start, style: .time).foregroundStyle(Theme.Colors.textSecondary)
                                    }
                                    Text(event.title).lineLimit(1)
                                }
                                .font(.caption2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: selectedDate) { selectedEvents = core.calendarStore.events(on: selectedDate) }
        .onChange(of: core.calendarStore.revision) { selectedEvents = core.calendarStore.events(on: selectedDate) }
        .onChange(of: core.calendarStore.access) { selectedEvents = core.calendarStore.events(on: selectedDate) }
    }

    private var monthDates: [Date?] {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: .month, for: selectedDate),
              let days = calendar.range(of: .day, in: .month, for: selectedDate) else { return [] }
        let weekday = calendar.component(.weekday, from: interval.start)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: leading) + days.compactMap {
            calendar.date(byAdding: .day, value: $0 - 1, to: interval.start)
        }.map(Optional.some)
    }

    private func shiftMonth(_ amount: Int) {
        if let date = Calendar.current.date(byAdding: .month, value: amount, to: selectedDate) {
            selectedDate = date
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
    let slot: WidgetSlot
    @Environment(\.widgetSpan) private var span
    @Environment(WidgetCoordinator.self) private var widgets

    var body: some View {
        WidgetCardChrome(title: WidgetKind.system.title, symbol: WidgetKind.system.symbol) {
            if dense {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: span == .wide ? 3 : 2),
                          spacing: Theme.Spacing.xs) { metrics }
            } else {
                let layout = span == .wide
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.md))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
                layout { metrics }
            }
        }
    }

    private var dense: Bool {
        [slot.settings.showsCPU, slot.settings.showsRAM, slot.settings.showsDisk, slot.settings.showsNetwork,
         slot.settings.showSwap == true && widgets.swap != nil,
         slot.settings.showBattery == true && widgets.battery != nil].filter { $0 }.count > 4
    }

    @ViewBuilder private var metrics: some View {
        if slot.settings.showsCPU { meter("CPU", widgets.cache.cpu, samples: widgets.cache.cpuHistory) }
        if slot.settings.showsRAM {
            let memory = widgets.cache.memoryTotal > 0 ? widgets.cache.memoryUsed / widgets.cache.memoryTotal : 0
            meter("RAM", memory, samples: widgets.cache.memoryHistory ?? [])
        }
        if slot.settings.showSwap == true, let swap = widgets.swap { meter(String(localized: "Swap"), swap, samples: []) }
        if slot.settings.showBattery == true, let battery = widgets.battery { meter(String(localized: "Battery"), battery, samples: []) }
        if slot.settings.showsDisk { disk }
        if slot.settings.showsNetwork { network }
    }

    @ViewBuilder private var disk: some View {
        let volumes = widgets.cache.volumes
        if let volume = volumes.first(where: { $0.id == "/" }) ?? volumes.first(where: { $0.isInternal }),
           volume.totalBytes > 0 {
            let used = max(0, volume.totalBytes - volume.freeBytes)
            VStack(spacing: Theme.Spacing.xs) {
                meter("SSD", Double(used) / Double(volume.totalBytes), samples: [])
                if span == .wide && !dense {
                    Text(verbatim: used.formatted(.byteCount(style: .file)) + " / " +
                        volume.totalBytes.formatted(.byteCount(style: .file)))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
        } else {
            Text(verbatim: "SSD —").font(.caption)
        }
    }

    private var network: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.down")
                Text(rate(widgets.networkDown))
                Spacer(minLength: 0)
                Image(systemName: "arrow.up")
                Text(rate(widgets.networkUp))
            }
            .font(.caption2.monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            if span == .wide && !dense, widgets.networkHistory.count > 1 {
                let peak = max(1, widgets.networkHistory.max() ?? 1)
                WidgetSparkline(samples: widgets.networkHistory.map { $0 / peak }).frame(height: 22)
            }
        }
    }

    private func rate(_ value: Double?) -> String {
        guard let value else { return "—" }
        return ByteCountFormatter.string(fromByteCount: Int64(min(value, Double(Int64.max).nextDown)),
                                         countStyle: .file) + "/s"
    }

    private func meter(_ title: String, _ fraction: Double, samples: [Double]) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(title).foregroundStyle(Theme.Colors.textSecondary)
                if span == .compact || dense {
                    WidgetProgress(value: fraction)
                } else {
                    Spacer(minLength: 0)
                }
                Text("\(Int((fraction * 100).rounded()))%")
                    .monospacedDigit()
            }
            .font(.caption2).lineLimit(1)
            if span == .wide && !dense { WidgetProgress(value: fraction) }
            if span == .wide && !dense, samples.count > 1 {
                WidgetSparkline(samples: samples).frame(height: 22)
            }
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
    @Environment(\.widgetItemLimit) private var itemLimit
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
                    ForEach(notes.prefix(min(itemLimit, span == .wide ? 6 : 3))) { note in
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
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot
    var isExpanded = false

    var body: some View {
        WidgetCardChrome(title: WidgetKind.focus.title, symbol: WidgetKind.focus.symbol) {
            let layout = span == .wide
                ? AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.xl))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
            layout {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    WidgetValue(value: core.focus.isActive ? core.focus.clockText
                        : String(format: "%02d:00", slot.settings.clampedFocusMinutes))
                    if core.focus.session?.pomodoro != nil {
                        Text(core.focus.isOnBreak ? "Break" : "Work")
                            .font(.caption2).foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
                if isExpanded {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Toggle("Pomodoro", isOn: Binding(
                            get: { widgets.board.slot(slot.id)?.settings.focusPomodoro ?? false },
                            set: { value in widgets.updateSettings(slot.id) { $0.focusPomodoro = value } }))
                            .toggleStyle(.switch).controlSize(.mini)
                        Stepper(value: minutes(\.focusMinutes), in: 5...240, step: 5) {
                            Label {
                                HStack(spacing: Theme.Spacing.xxs) {
                                    Text("\(slot.settings.clampedFocusMinutes)"); Text("min")
                                }
                            } icon: { Image(systemName: "briefcase") }
                        }.controlSize(.mini).accessibilityLabel(Text("Work duration"))
                        if slot.settings.focusPomodoro ?? false {
                            Stepper(value: breakMinutes, in: 1...60) {
                                Label {
                                    HStack(spacing: Theme.Spacing.xxs) {
                                        Text("\(slot.settings.clampedBreakMinutes)"); Text("min")
                                    }
                                } icon: { Image(systemName: "cup.and.saucer") }
                            }.controlSize(.mini).accessibilityLabel(Text("Break duration"))
                        }
                    }
                    .font(.caption2)
                    .disabled(core.focus.isActive)
                }
                if span == .wide { Spacer(minLength: 0) }
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if core.focus.isActive {
                        Button(core.focus.isPaused ? "Resume" : "Pause") {
                            if core.focus.isPaused { core.focus.resume() } else { core.focus.pause() }
                        }
                        Button("Reset") { core.focus.finish() }
                    } else {
                        Button("Start session") {
                            if slot.settings.focusPomodoro ?? false {
                                _ = core.focus.startPomodoro(workMinutes: slot.settings.clampedFocusMinutes,
                                                            breakMinutes: slot.settings.clampedBreakMinutes)
                            } else {
                                _ = core.focus.start(minutes: slot.settings.clampedFocusMinutes)
                            }
                        }
                    }
                }
                .buttonStyle(WidgetActionStyle())
            }
        }
    }

    private func minutes(_ key: WritableKeyPath<WidgetSlotSettings, Int>) -> Binding<Int> {
        Binding(get: { widgets.board.slot(slot.id)?.settings[keyPath: key] ?? 25 },
                set: { value in widgets.updateSettings(slot.id) { $0[keyPath: key] = value } })
    }

    private var breakMinutes: Binding<Int> {
        Binding(get: { widgets.board.slot(slot.id)?.settings.clampedBreakMinutes ?? 5 },
                set: { value in widgets.updateSettings(slot.id) { $0.focusBreakMinutes = value } })
    }
}

private struct NowPlayingWidget: View {
    @State private var seeking = false
    @State private var seekTrack: NowPlayingSnapshot?
    @State private var seekPosition = 0.0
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
                    } else if playing?.quickTimeAccessRequired == true {
                        Button {
                            widgets.controlNowPlaying {
                                if !QuickTimeNowPlaying.requestAccess() {
                                    Task { @MainActor in Permissions.openAutomationSettings() }
                                }
                            }
                        } label: {
                            Label { Text(verbatim: "QuickTime Player") } icon: { Image(systemName: "lock") }
                        }
                        .buttonStyle(WidgetActionStyle())
                    } else if playing?.accessibilityRequired == true || playing?.metadataUnavailable == true {
                        WidgetState(message: String(localized: "Unavailable"))
                    } else if playing == nil {
                        WidgetState(message: String(localized: "Loading…"))
                    } else {
                        WidgetState(message: String(localized: "Nothing playing"))
                    }
                    if span == .wide, let elapsed = playing?.elapsed, let duration = playing?.duration,
                       elapsed.isFinite, duration.isFinite, duration > 0 {
                        Slider(value: Binding(
                            get: { seeking ? seekPosition : min(max(elapsed, 0), duration) },
                            set: { seekPosition = $0 }
                        ), in: 0...duration, onEditingChanged: { editing in
                            if editing {
                                seekPosition = min(max(elapsed, 0), duration)
                                seekTrack = playing
                            }
                            seeking = editing
                            if !editing, let track = seekTrack {
                                widgets.seekNowPlaying(seekPosition, track: track)
                                seekTrack = nil
                            }
                        })
                        .tint(Theme.Colors.widgetSecondary)
                        .accessibilityLabel("Playback position")
                        .disabled(playing?.canSeek != true)
                        HStack {
                            Text(Self.time(seeking ? seekPosition : elapsed))
                            Spacer()
                            Text(Self.time(duration))
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
                if span == .wide { Spacer(minLength: 0) }
                HStack(spacing: Theme.Spacing.lg) {
                    Button { widgets.controlNowPlaying { NowPlayingProbe.previous() } } label: {
                        Image(systemName: "backward.fill")
                    }
                    .accessibilityLabel("Previous track")
                    .disabled(playing?.quickTimeWindow != nil)
                    Button {
                        if let playing { widgets.controlNowPlaying { NowPlayingProbe.toggle(playing) } }
                    } label: {
                        Image(systemName: playing?.playing == true ? "pause.fill" : "play.fill")
                    }
                    .accessibilityLabel(playing?.playing == true ? Text("Pause") : Text("Play"))
                    Button { widgets.controlNowPlaying { NowPlayingProbe.next() } } label: {
                        Image(systemName: "forward.fill")
                    }
                    .accessibilityLabel("Next track")
                    .disabled(playing?.quickTimeWindow != nil)
                }
                .buttonStyle(WidgetActionStyle())
                .font(.caption)
                .disabled(playing?.hasItem != true)
            }
        }
    }

    private static func time(_ seconds: Double) -> String {
        let value = Int(max(0, seconds))
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

private struct WorldClockWidget: View {
    let slot: WidgetSlot

    var body: some View {
        let zone = slot.settings.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
        WidgetCardChrome(title: WidgetKind.worldClock.title, symbol: WidgetKind.worldClock.symbol) {
            TimelineView(.everyMinute) { context in
                let time = context.date.formatted(Date.FormatStyle(timeZone: zone).hour().minute())
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(time, forType: .string)
                } label: {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        WidgetValue(value: time)
                        Text(verbatim: zone.identifier.replacingOccurrences(of: "_", with: " "))
                            .font(.caption2).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .help(String(localized: "Copy time"))
            }
        }
    }
}

private struct WeatherWidget: View {
    @Environment(\.widgetSpan) private var span
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot
    var isExpanded: Bool
    var onConfigure: () -> Void = {}

    var body: some View {
        let city = slot.settings.weatherPlace.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = city.isEmpty ? WidgetKind.weather.title : widgets.cache.weatherBySlot?[slot.id]?.place ?? city
        WidgetCardChrome(title: title, symbol: WidgetKind.weather.symbol) {
            if city.isEmpty {
                WidgetConfigureButton(action: onConfigure)
            } else if let weather = widgets.cache.weatherBySlot?[slot.id] {
                let hourly = slot.settings.weatherForecast == .hourly
                if isExpanded && !(hourly ? weather.hourly.isEmpty : weather.daily.isEmpty) {
                    HStack(spacing: Theme.Spacing.sm) {
                        current(weather, horizontal: false)
                            .frame(maxWidth: 90, alignment: .leading)
                        Divider()
                        forecast(weather, hourly: hourly)
                    }
                } else {
                    current(weather, horizontal: span == .wide)
                }
            } else if widgets.weatherFailures[slot.id] != nil {
                WidgetState(message: String(localized: "Unavailable"))
                Button("Retry") { widgets.retryWeather(slot.id) }
                    .buttonStyle(WidgetActionStyle())
            } else {
                Text("Loading…")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
        }
        .help(title)
    }

    private func temperature(_ celsius: Double) -> Int {
        Int((slot.settings.weatherFahrenheit == true ? celsius * 9 / 5 + 32 : celsius).rounded())
    }

    private func current(_ weather: WeatherSnapshot, horizontal: Bool) -> some View {
        let layout = horizontal
            ? AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.xl))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.xs))
        return layout {
            HStack(spacing: Theme.Spacing.xs) {
                SymbolImage(name: weather.symbol, size: 16)
                WidgetValue(value: "\(temperature(weather.celsius))°")
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(weather.summary).font(.caption2).lineLimit(1)
                if let low = weather.low, let high = weather.high {
                    Text("\(temperature(low))°–\(temperature(high))°")
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
        }
    }

    @ViewBuilder
    private func forecast(_ weather: WeatherSnapshot, hourly: Bool) -> some View {
        let zone = weather.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
        if hourly {
            ForEach(weather.hourly, id: \.date) { hour in
                let time = hour.date.formatted(.verbatim(
                    "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                    timeZone: zone, calendar: .current))
                column(time, hour.symbol, hour.summary, hour.celsius)
            }
        } else {
            ForEach(weather.daily.prefix(slot.settings.weatherForecast == .threeDays ? 3 : 5), id: \.date) { day in
                let weekday = day.date.formatted(Date.FormatStyle(timeZone: zone).weekday(.abbreviated))
                column(weekday, day.symbol, day.summary, day.high, low: day.low)
            }
        }
    }

    private func column(_ label: String, _ symbol: String, _ summary: String, _ high: Double, low: Double? = nil) -> some View {
        VStack(spacing: Theme.Spacing.xs) {
            Text(label).foregroundStyle(Theme.Colors.textSecondary)
            SymbolImage(name: symbol, size: 14).accessibilityLabel(summary)
            Text(verbatim: "\(temperature(high))°")
            if let low {
                Text(verbatim: "\(temperature(low))°").foregroundStyle(Theme.Colors.textSecondary)
            }
        }
        .font(.caption2.monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(maxWidth: .infinity)
        .help(summary)
    }

}

private struct OCRCaptureWidget: View {
    @Environment(OCRCaptureCoordinator.self) private var capture
    @Environment(AppSettings.self) private var settings
    let isExpanded: Bool

    var body: some View {
        WidgetCardChrome(title: WidgetKind.ocrCapture.title, symbol: WidgetKind.ocrCapture.symbol) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                if capture.isCapturing {
                    WidgetState(message: String(localized: "Reading text…"))
                } else if !capture.text.isEmpty {
                    Text(capture.text).font(.caption2).lineLimit(isExpanded ? 3 : 1)
                }
                HStack {
                    Button(capture.isCapturing ? "Cancel" : "Capture") {
                        if capture.isCapturing { capture.cancel() } else { capture.capture() }
                    }.buttonStyle(WidgetActionStyle())
                    if !capture.text.isEmpty {
                        Button("Copy") { Paster.copyPlainText(capture.text) }.buttonStyle(WidgetActionStyle())
                        if settings.aiEnabled {
                            Button("Quick AI") { capture.openAI() }.buttonStyle(WidgetActionStyle())
                        }
                    }
                }
            }
        }
    }
}

private struct TranslatorWidget: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(AppCore.self) private var core
    let slot: WidgetSlot
    let isExpanded: Bool

    private var source: String { slot.settings.translationSource ?? "en" }
    private var target: String { slot.settings.translationTarget ?? WidgetCoordinator.defaultTranslationTarget }

    var body: some View {
        WidgetCardChrome(title: WidgetKind.translator.title, symbol: WidgetKind.translator.symbol) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(spacing: Theme.Spacing.xs) {
                    languageMenu(source, source: true)
                    Button {
                        widgets.setTranslationPair(slot.id, source: target, target: source)
                    } label: { SymbolImage(name: "arrow.left.arrow.right", size: 10) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Swap languages"))
                    languageMenu(target, source: false)
                }
                if widgets.translating.contains(slot.id) {
                    WidgetState(message: String(localized: "Translating…"))
                } else if let error = widgets.translationErrors[slot.id] {
                    WidgetState(message: error)
                } else if let result = widgets.translations[slot.id] {
                    Text(result).font(.caption2).lineLimit(isExpanded ? 3 : 1)
                        .contextMenu { Button("Copy") { Paster.copyPlainText(result) } }
                }
                HStack {
                    Button("Translate") { widgets.translateSelection(slot: slot, core: core) }
                        .buttonStyle(WidgetActionStyle())
                        .disabled(widgets.translating.contains(slot.id))
                    if let result = widgets.translations[slot.id] {
                        Button("Copy") { Paster.copyPlainText(result) }.buttonStyle(WidgetActionStyle())
                    }
                }
            }
        }
    }

    private func languageMenu(_ selected: String, source: Bool) -> some View {
        Menu {
            ForEach(widgets.translationLanguages, id: \.self) { identifier in
                Button(TextTranslator.displayName(of: Locale.Language(identifier: identifier))) {
                    widgets.setTranslationPair(slot.id, source: source ? identifier : self.source,
                                               target: source ? target : identifier)
                }
            }
        } label: {
            Text(TextTranslator.displayName(of: Locale.Language(identifier: selected)))
                .font(.caption2).lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }
}

private struct BrowserTabsWidget: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @State private var query = ""
    var isExpanded: Bool

    private var matches: [BrowserTab] {
        (widgets.browserTabs ?? []).filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) ||
                $0.url.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        WidgetCardChrome(title: WidgetKind.browserTabs.title, symbol: WidgetKind.browserTabs.symbol) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack {
                    Button("Load Tabs") { widgets.loadBrowserTabs() }
                        .buttonStyle(WidgetActionStyle())
                        .disabled(widgets.browserTabsLoading)
                    if widgets.browserTabsLoading { ProgressView().controlSize(.small) }
                    if widgets.browserTabFailures > 0 {
                        Text("Check Automation permission")
                            .font(.caption2).foregroundStyle(Theme.Colors.widgetSecondary)
                        WidgetPrivacyButton { Permissions.openAutomationSettings() }
                    }
                }
                if widgets.browserTabActivationFailed {
                    Text("Tab changed or could not be activated. Reload tabs.")
                        .font(.caption2).foregroundStyle(Theme.Colors.widgetSecondary)
                }
                if isExpanded {
                    TextField("Search tabs", text: $query).textFieldStyle(.plain).font(.caption)
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            ForEach(matches) { tab in
                                Button { widgets.activateBrowserTab(tab) } label: {
                                    HStack(spacing: Theme.Spacing.xs) {
                                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: tab.browser) {
                                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                                .resizable().frame(width: 16, height: 16)
                                        }
                                        if let origin = BrowserFavicons.origin(tab.url),
                                           let data = widgets.browserFavicons[origin], let icon = NSImage(data: data) {
                                            Image(nsImage: icon).resizable().frame(width: 14, height: 14)
                                        }
                                        Text(tab.title.isEmpty ? tab.url : tab.title).lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    .font(.caption2).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(tab.url)
                            }
                        }
                    }
                } else if let tabs = widgets.browserTabs {
                    Text("\(tabs.count) tabs").font(.caption2).foregroundStyle(Theme.Colors.widgetSecondary)
                }
            }
        }
    }
}

private struct ProjectCleanerWidget: View {
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(AppCore.self) private var core
    var isExpanded: Bool
    var onConfigure: () -> Void = {}

    var body: some View {
        WidgetCardChrome(title: WidgetKind.projectCleaner.title, symbol: WidgetKind.projectCleaner.symbol) {
            HStack(alignment: .top, spacing: Theme.Spacing.sm) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if widgets.cleanerScanning {
                        WidgetState(message: String(localized: "Scanning…"))
                    } else if widgets.cleanerRoots.isEmpty {
                        WidgetConfigureButton(action: onConfigure)
                    } else if widgets.cleanerHasScanned {
                        let bytes = widgets.cleanerCandidates.reduce(Int64(0)) { $0 + $1.bytes }
                        let prefix = widgets.cleanerCandidates.contains { !$0.sizeIsComplete } ? "≥ " : ""
                        Text(prefix + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                            .font(.caption.weight(.medium))
                        Text("\(widgets.cleanerCandidates.count) items")
                            .font(.caption2).foregroundStyle(Theme.Colors.widgetSecondary)
                    }
                    Button("Scan") { widgets.scanProjects() }
                        .buttonStyle(WidgetActionStyle())
                        .disabled(widgets.cleanerRoots.isEmpty || widgets.cleanerScanning ||
                                  widgets.cleanerTrashing || widgets.cleanerConfirming)
                    if isExpanded && !widgets.cleanerSelection.isEmpty {
                        Button("Move to Trash") { widgets.trashSelectedProjects(core: core) }
                            .buttonStyle(WidgetActionStyle())
                            .disabled(widgets.cleanerTrashing || widgets.cleanerConfirming)
                    }
                }
                if isExpanded {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            ForEach(widgets.cleanerCandidates) { item in
                                Toggle(isOn: Binding(
                                    get: { widgets.cleanerSelection.contains(item.id) },
                                    set: { _ in widgets.toggleCleanerSelection(item.id) }
                                )) {
                                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                                        Text(item.url.path).lineLimit(1).truncationMode(.middle)
                                        Text((item.sizeIsComplete ? "" : "≥ ") +
                                             ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file))
                                            .foregroundStyle(Theme.Colors.widgetSecondary)
                                    }
                                    .font(.caption2)
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

private struct LocalPortsWidget: View {
    @Environment(\.widgetItemLimit) private var itemLimit
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(AppCore.self) private var core
    var isExpanded: Bool

    var body: some View {
        WidgetCardChrome(title: WidgetKind.localPorts.title, symbol: WidgetKind.localPorts.symbol) {
            if let ports = widgets.localPorts {
                if ports.isEmpty {
                    WidgetState(message: String(localized: "No listening TCP ports"))
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            ForEach(isExpanded ? ports : Array(ports.prefix(min(3, itemLimit)))) { entry in
                                portRow(entry)
                            }
                        }
                    }
                }
            } else if widgets.localPortsUnavailable {
                WidgetState(message: String(localized: "Unable to read local ports"))
            } else {
                WidgetState(message: String(localized: "Loading…"))
            }
        }
    }

    private func portRow(_ entry: LocalPortEntry) -> some View {
        Button {
            if let url = entry.port.browserURL { NSWorkspace.shared.open(url) }
        } label: {
            HStack {
                Text("\(entry.port.port)").monospacedDigit()
                Text(entry.port.processName).lineLimit(1)
                Spacer(minLength: 0)
                Text("\(entry.port.processID)").foregroundStyle(Theme.Colors.widgetSecondary)
            }
            .font(.caption2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(WidgetActionStyle())
        .contextMenu {
            Button("Copy Address") {
                if let url = entry.port.browserURL { Paster.copyPlainText(url.absoluteString) }
            }
            Button("Terminate Process", role: .destructive) { widgets.terminatePort(entry, core: core) }
                .disabled(entry.identity?.uid != geteuid() || entry.port.processID == getpid())
        }
    }
}

private struct GitWidget: View {
    @Environment(\.widgetItemLimit) private var itemLimit
    @Environment(\.widgetSpan) private var span
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot
    var isExpanded = false
    var onConfigure: () -> Void = {}
    @State private var draftPath = ""

    var body: some View {
        let repos = widgets.cache.gitBySlot?[slot.id] ?? []
        WidgetCardChrome(title: WidgetKind.git.title, symbol: WidgetKind.git.symbol) {
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                Group {
                    if repos.isEmpty {
                        WidgetConfigureButton(action: onConfigure)
                    } else if isExpanded {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                ForEach(repos) { repo in repositoryButton(repo) }
                            }
                        }
                    } else {
                        WidgetList {
                            ForEach(repos.prefix(min(itemLimit, span == .wide ? 6 : 3))) { repo in repositoryButton(repo) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isExpanded {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        TextField("Path", text: $draftPath)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(addRepository)
                        HStack {
                            Button("Add", action: addRepository)
                                .disabled(draftPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            Button { widgets.chooseRepositories(slot.id) } label: {
                                Image(systemName: "folder")
                            }
                            .accessibilityLabel("Choose Folders…")
                            .help("Choose Folders…")
                        }
                        .buttonStyle(WidgetActionStyle())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func repositoryButton(_ repo: GitRepoSnapshot) -> some View {
        Button {
            NSWorkspace.shared.open(URL(fileURLWithPath: (repo.path as NSString).expandingTildeInPath))
        } label: {
            Group {
                if isExpanded {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text(URL(fileURLWithPath: repo.path).lastPathComponent).lineLimit(1)
                        Text("\(repo.branch) · \(repo.summary)")
                            .foregroundStyle(Theme.Colors.widgetSecondary).lineLimit(1)
                    }
                } else {
                    HStack {
                        Text(URL(fileURLWithPath: repo.path).lastPathComponent).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(repo.branch).foregroundStyle(Theme.Colors.widgetSecondary).lineLimit(1)
                    }
                }
            }
            .font(.caption2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(WidgetActionStyle())
        .contextMenu {
            Button("Copy Path") { Paster.copyPlainText(repo.path) }
            Button("Remove") {
                widgets.updateSettings(slot.id) { settings in
                    settings.gitPaths.removeAll {
                        ($0.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
                            == (repo.path as NSString).expandingTildeInPath
                    }
                }
            }
        }
    }

    private func addRepository() {
        let path = draftPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return }
        let saved = widgets.updateSettings(slot.id) { settings in
            if !settings.gitPaths.contains(path) { settings.gitPaths.append(path) }
        }
        if saved { draftPath = "" }
    }
}

private struct CIWidget: View {
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot
    var isExpanded = false
    var onConfigure: () -> Void = {}
    @State private var draftURL = ""
    @FocusState private var addressFocused: Bool

    var body: some View {
        WidgetCardChrome(title: WidgetKind.cicd.title, symbol: WidgetKind.cicd.symbol) {
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if !isExpanded {
                        Text((slot.settings.ciProvider ?? .github).title).font(.caption.weight(.medium)).lineLimit(1)
                    }
                    if let error = widgets.ciCredentialErrors[slot.id] {
                        WidgetState(message: error, symbol: "exclamationmark.triangle")
                    } else if WidgetCIAddress.parse(slot.settings.ciURL) == nil {
                        WidgetConfigureButton(action: onConfigure)
                    } else if let snapshot = widgets.ci[slot.id] {
                        if let error = snapshot.error {
                            WidgetState(message: error, symbol: "exclamationmark.triangle")
                        } else if let run = snapshot.runs.first {
                            WidgetStatus(message: run.state.title, active: run.state == .success, tone: tone(run.state))
                            if !isExpanded {
                                Text(run.title).font(.caption2).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                            }
                        } else {
                            WidgetState(message: String(localized: "No CI runs"))
                        }
                    } else {
                        WidgetState(message: String(localized: "Loading…"))
                    }
                }
                if isExpanded {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Menu((slot.settings.ciProvider ?? .github).title) {
                            ForEach(WidgetCIProvider.allCases, id: \.self) { provider in
                                Button(provider.title) { widgets.updateSettings(slot.id) { $0.ciProvider = provider } }
                            }
                        }.menuStyle(.borderlessButton).fixedSize()
                        if let runs = widgets.ci[slot.id]?.runs, !runs.isEmpty {
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                    ForEach(runs) { run in
                                        Button {
                                            if let url = run.url { NSWorkspace.shared.open(url) }
                                        } label: {
                                            HStack {
                                                Text(run.title).lineLimit(1)
                                                Spacer(minLength: 0)
                                                Text(run.state.title).foregroundStyle(tone(run.state).color).lineLimit(1)
                                            }.font(.caption2)
                                        }
                                        .buttonStyle(WidgetActionStyle())
                                        .disabled(run.url == nil)
                                        .help(run.title)
                                        .contextMenu {
                                            if let url = run.url {
                                                Button("Copy Address") { Paster.copyPlainText(url.absoluteString) }
                                            }
                                        }
                                    }
                                }
                            }
                        } else {
                            TextField("CI API URL", text: $draftURL)
                                .textFieldStyle(.plain)
                                .focused($addressFocused)
                                .onSubmit { widgets.updateSettings(slot.id) { $0.ciURL = draftURL } }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .contextMenu { Button("Refresh") { widgets.refreshCI(slot) } }
        .onAppear { draftURL = slot.settings.ciURL ?? "" }
        .onChange(of: slot.settings.ciURL) {
            if !addressFocused { draftURL = slot.settings.ciURL ?? "" }
        }
    }

    private func tone(_ state: WidgetCIState) -> WidgetStatusTone {
        switch state {
        case .success: .success
        case .failure: .failure
        case .running, .waiting: .pending
        case .cancelled, .unknown: .neutral
        }
    }
}

private struct SSHWidget: View {
    @Environment(\.widgetItemLimit) private var itemLimit
    @Environment(WidgetCoordinator.self) private var widgets
    @Environment(AppCore.self) private var core
    @Environment(\.metrics) private var metrics
    var slot: WidgetSlot
    var isExpanded = false
    var onConfigure: () -> Void = {}

    var body: some View {
        WidgetCardChrome(title: WidgetKind.ssh.title, symbol: WidgetKind.ssh.symbol) {
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if let target = WidgetSSHAddress.url(host: slot.settings.sshHost, user: slot.settings.sshUser,
                                                         port: slot.settings.sshPort) {
                        if !isExpanded {
                            Text(slot.settings.sshHost ?? "").font(.caption.weight(.medium)).lineLimit(1)
                            if let user = slot.settings.sshUser, !user.isEmpty {
                                Text(user).font(.caption2).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                            }
                        }
                        Button("Connect") { connect(target) }.buttonStyle(WidgetActionStyle())
                    } else {
                        if widgets.sshHosts.isEmpty {
                            WidgetConfigureButton(action: onConfigure)
                        }
                    }
                    if !isExpanded {
                        ForEach(Array(orderedHosts.prefix(min(3, itemLimit))), id: \.self) { host in hostRow(host) }
                    } else {
                        quickField("Host", placeholder: "Host or SSH alias", key: \.sshHost)
                        quickField("User", placeholder: "User", key: \.sshUser)
                    }
                }
                if isExpanded {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                ForEach(orderedHosts, id: \.self) { host in hostRow(host) }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .contextMenu { Button("Refresh") { widgets.refreshSSHHosts(force: true) } }
    }

    private var orderedHosts: [String] {
        let favorites = slot.settings.sshFavorites ?? []
        return widgets.sshHosts.sorted {
            let left = favorites.contains($0), right = favorites.contains($1)
            return left == right ? $0.localizedStandardCompare($1) == .orderedAscending : left
        }
    }

    private func hostRow(_ host: String) -> some View {
        Button {
            if let url = WidgetSSHAddress.url(host: host, user: nil, port: nil) { connect(url) }
        } label: {
            HStack {
                Text(host).lineLimit(1)
                Spacer(minLength: 0)
                if (slot.settings.sshFavorites ?? []).contains(host) {
                    SymbolImage(name: "star.fill", size: 10)
                }
            }
            .font(.caption2)
        }
        .buttonStyle(WidgetActionStyle())
        .contextMenu {
            Button((slot.settings.sshFavorites ?? []).contains(host) ? "Remove from Favorites" : "Add to Favorites") {
                widgets.toggleSSHFavorite(host, slotID: slot.id)
            }
        }
    }

    private func connect(_ url: URL) {
        widgets.connectSSH(url, terminalID: slot.settings.sshTerminalBundleID, core: core)
    }

    private func quickField(
        _ title: LocalizedStringKey, placeholder: LocalizedStringKey, key: WritableKeyPath<WidgetSlotSettings, String?>
    ) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Text(title).foregroundStyle(Theme.Colors.widgetSecondary).lineLimit(1).minimumScaleFactor(0.75)
                .frame(width: metrics.scaled(76), alignment: .leading)
            TextField(placeholder, text: field(key)).textFieldStyle(.plain)
        }.font(.caption)
    }

    private func field(_ key: WritableKeyPath<WidgetSlotSettings, String?>) -> Binding<String> {
        Binding(get: { widgets.board.slot(slot.id)?.settings[keyPath: key] ?? "" },
                set: { value in widgets.updateSettings(slot.id) { $0[keyPath: key] = value.isEmpty ? nil : value } })
    }
}

private struct DockerWidget: View {
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot
    var isExpanded = false
    var onConfigure: () -> Void = {}

    var body: some View {
        WidgetCardChrome(title: WidgetKind.docker.title, symbol: WidgetKind.docker.symbol) {
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if let context = slot.settings.dockerContext,
                       WidgetDockerResource.containers.arguments(context: context) != nil {
                        Text(context).font(.caption.weight(.medium)).lineLimit(1)
                        if let error = widgets.docker[slot.id]?.error {
                            WidgetState(message: error, symbol: "exclamationmark.triangle")
                        } else if let snapshot = widgets.docker[slot.id] {
                            let title = (slot.settings.dockerResource ?? .containers).title
                            let count = "\(snapshot.rows.count)\(snapshot.hasMore ? "+" : "")"
                            Text("\(title): \(count)")
                                .font(.caption.monospacedDigit()).lineLimit(1)
                        } else {
                            WidgetState(message: String(localized: "Loading…"))
                        }
                    } else {
                        WidgetConfigureButton(action: onConfigure)
                    }
                }
                if isExpanded {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Menu((slot.settings.dockerResource ?? .containers).title) {
                            ForEach(WidgetDockerResource.allCases, id: \.self) { resource in
                                Button(resource.title) {
                                    widgets.updateSettings(slot.id) { $0.dockerResource = resource }
                                }
                            }
                        }.menuStyle(.borderlessButton).fixedSize()
                        if let rows = widgets.docker[slot.id]?.rows {
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                    ForEach(rows) { row in
                                        HStack {
                                            Text(row.name).lineLimit(1)
                                            Spacer(minLength: 0)
                                            Text(row.summary).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                                        }
                                        .font(.caption2)
                                        .help(row.name + " · " + row.summary)
                                        .contextMenu { Button("Copy") { Paster.copyPlainText(row.name) } }
                                    }
                                }
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .contextMenu { Button("Refresh") { widgets.refreshDocker(slot) } }
    }
}

private struct KubernetesWidget: View {
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot
    var isExpanded = false
    var onConfigure: () -> Void = {}

    var body: some View {
        WidgetCardChrome(title: WidgetKind.kubernetes.title, symbol: WidgetKind.kubernetes.symbol) {
            if let profile = slot.settings.kubernetes,
               WidgetKubernetesQuery.namespaces.arguments(profile: profile) != nil {
                HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        if isExpanded {
                            choiceMenu(profile.context, namespaces: false)
                            choiceMenu(
                                profile.namespace.isEmpty ? String(localized: "Namespace") : profile.namespace,
                                namespaces: true)
                            HStack(spacing: Theme.Spacing.xs) {
                                Menu(profile.workload ?? String(localized: "All workloads")) {
                                    Button("All workloads") {
                                        widgets.updateSettings(slot.id) { $0.kubernetes?.workload = nil }
                                    }
                                    ForEach(widgets.kubernetes[slot.id]?.workloads ?? [], id: \.self) { name in
                                        Button(name) {
                                            widgets.updateSettings(slot.id) {
                                                $0.kubernetes?.workload = name
                                                if $0.kubernetesResource == .services { $0.kubernetesResource = .pods }
                                            }
                                        }
                                    }
                                }.menuStyle(.borderlessButton).font(.caption2)
                                if let snapshot = widgets.kubernetes[slot.id], let rollout = snapshot.rollout {
                                    WidgetStatus(message: rollout.title, active: rollout == .ready, tone: rollout.widgetTone)
                                }
                            }
                        } else {
                            Text(profile.context).font(.caption.weight(.medium)).lineLimit(1)
                            Text(profile.namespace).font(.caption2).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                        }
                        if !isExpanded, let error = widgets.kubernetes[slot.id]?.error {
                            WidgetState(message: error, symbol: "exclamationmark.triangle")
                        } else if !isExpanded, let snapshot = widgets.kubernetes[slot.id] {
                            if let rollout = snapshot.rollout {
                                KubernetesRolloutFacts(
                                    rollout: rollout, replicas: snapshot.replicas, podCounts: snapshot.podCounts)
                            }
                            let title = (slot.settings.kubernetesResource ?? .pods).title
                            let count = "\(snapshot.rows.count)\(snapshot.hasMore ? "+" : "")"
                            Text("\(title): \(count)")
                                .font(.caption.monospacedDigit()).lineLimit(1)
                        } else if !isExpanded {
                            WidgetState(message: String(localized: "Loading…"))
                        }
                    }
                    if isExpanded {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            if let logs = widgets.kubernetesLogs[slot.id] {
                                Button { widgets.closeKubernetesLogs(slot.id) } label: {
                                    Label(logs.pod, systemImage: "chevron.left").lineLimit(1)
                                }.buttonStyle(WidgetActionStyle())
                                if let error = logs.error {
                                    WidgetState(message: error, symbol: "exclamationmark.triangle")
                                } else {
                                    ScrollView(.vertical) {
                                        Text(logs.text.isEmpty ? String(localized: "No logs") : logs.text)
                                            .font(.system(.caption2, design: .monospaced))
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            } else if widgets.kubernetesLogLoading.contains(slot.id) {
                                WidgetState(message: String(localized: "Loading…"))
                            } else {
                                HStack {
                                    Menu((slot.settings.kubernetesResource ?? .pods).title) {
                                        ForEach(WidgetKubernetesResource.allCases.filter {
                                            profile.workload == nil || $0 != .services
                                        }, id: \.self) { resource in
                                            Button(resource.title) {
                                                widgets.updateSettings(slot.id) { $0.kubernetesResource = resource }
                                            }
                                        }
                                    }.menuStyle(.borderlessButton).fixedSize()
                                    if let snapshot = widgets.kubernetes[slot.id], snapshot.error == nil {
                                        // Labelled like the compact facts; bare digits are noise.
                                        Text("\(resourceTitle(slot)): \(snapshot.rows.count)\(snapshot.hasMore ? "+" : "")")
                                            .font(.caption2.monospacedDigit()).foregroundStyle(Theme.Colors.textSecondary)
                                            .lineLimit(1)
                                        if let replicaProgress = snapshot.replicaProgress {
                                            Text(replicaProgress).font(.caption2.monospacedDigit())
                                                .foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                                        }
                                    }
                                }
                                if let snapshot = widgets.kubernetes[slot.id], snapshot.rollout != nil {
                                    KubernetesScale(counts: snapshot.podCounts)
                                }
                                if let error = widgets.kubernetes[slot.id]?.error {
                                    WidgetState(message: error, symbol: "exclamationmark.triangle")
                                } else if let rows = widgets.kubernetes[slot.id]?.rows {
                                    ScrollView(.vertical, showsIndicators: false) {
                                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                            ForEach(rows) { row in
                                                if (slot.settings.kubernetesResource ?? .pods) == .pods {
                                                    Button { widgets.showKubernetesLogs(slot.id, pod: row.id) } label: {
                                                        resourceRow(row)
                                                    }.buttonStyle(WidgetActionStyle())
                                                } else if slot.settings.kubernetesResource == .events {
                                                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                                        Text(row.id).lineLimit(1)
                                                        Text(row.summary).foregroundStyle(Theme.Colors.textSecondary)
                                                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                                    }.font(.caption2)
                                                } else {
                                                    resourceRow(row)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                WidgetConfigureButton(action: onConfigure)
            }
        }
    }

    private func resourceTitle(_ slot: WidgetSlot) -> String {
        (slot.settings.kubernetesResource ?? .pods).title
    }

    private func resourceRow(_ row: KubernetesWidgetRow) -> some View {
        HStack {
            Text(row.id).lineLimit(1)
            Spacer(minLength: 0)
            Text(row.summary).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
        }.font(.caption2)
    }

    private func choiceMenu(_ title: String, namespaces: Bool) -> some View {
        let choices = namespaces ? widgets.kubernetesNamespaces[slot.id] : widgets.kubernetesContexts[slot.id]
        return Menu {
            if !namespaces, let saved = slot.settings.kubernetes?.savedContexts, !saved.isEmpty {
                ForEach(saved, id: \.self) { target in
                    Button(target.name + " · " + target.namespace) {
                        widgets.selectKubernetesContext(target, for: slot.id)
                    }
                }
                Divider()
            }
            Button(namespaces ? "Load namespaces" : "Load contexts") {
                widgets.loadKubernetesChoices(slot.id, namespaces: namespaces)
            }
            ForEach(choices?.values ?? [], id: \.self) { value in
                Button(value) {
                    widgets.updateSettings(slot.id) { settings in
                        guard var profile = settings.kubernetes else { return }
                        if namespaces { profile.namespace = value } else {
                            if profile.context != value { profile.namespace = "" }
                            profile.context = value
                        }
                        profile.workload = nil
                        settings.kubernetes = profile
                    }
                }
            }
            if let error = choices?.error { Text(error) }
        } label: { Text(title).lineLimit(1) }
        .menuStyle(.borderlessButton)
        .font(.caption2)
    }
}

private struct EndpointWidget: View {
    @Environment(WidgetCoordinator.self) private var widgets
    var slot: WidgetSlot
    var isExpanded = false
    var onConfigure: () -> Void = {}

    var body: some View {
        WidgetCardChrome(title: WidgetKind.endpoints.title, symbol: WidgetKind.endpoints.symbol) {
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if let url = WidgetEndpointAddress.parse(slot.settings.endpointURL) {
                        Text(url.host ?? "").font(.caption.weight(.medium)).lineLimit(1)
                        if let result = widgets.endpoints[slot.id] {
                            WidgetStatus(message: result.succeeded ? String(localized: "Available")
                                : String(localized: "Unavailable"), active: result.succeeded)
                            if let code = result.statusCode {
                                Text("HTTP \(code) · \(Int(result.elapsed * 1000)) ms")
                                    .font(.caption2).foregroundStyle(Theme.Colors.textSecondary).lineLimit(1)
                            }
                        } else {
                            WidgetState(message: String(localized: "Checking…"))
                        }
                    } else {
                        WidgetConfigureButton(action: onConfigure)
                    }
                }
                if isExpanded {
                    TextField("Endpoint URL", text: Binding(
                        get: { widgets.board.slot(slot.id)?.settings.endpointURL ?? "" },
                        set: { value in widgets.updateSettings(slot.id) { $0.endpointURL = value } }))
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .contextMenu {
            Button("Refresh") { widgets.refreshEndpoint(slot) }
            if let url = WidgetEndpointAddress.parse(slot.settings.endpointURL) {
                Button("Open") { NSWorkspace.shared.open(url) }
                Button("Copy Address") { Paster.copyPlainText(url.absoluteString) }
            }
        }
    }
}

private struct QuicklinksWidget: View {
    @Environment(\.widgetItemLimit) private var itemLimit
    @Environment(\.widgetSpan) private var span
    @Environment(AppCore.self) private var core

    var body: some View {
        WidgetCardChrome(title: WidgetKind.quicklinks.title, symbol: WidgetKind.quicklinks.symbol) {
            let links = core.quicklinks.enabled.sorted { ($0.pinnedAt ?? .distantPast) > ($1.pinnedAt ?? .distantPast) }
            if links.isEmpty {
                WidgetState(message: String(localized: "No quicklinks"))
            } else {
                WidgetList {
                    ForEach(links.prefix(min(itemLimit, span == .wide ? 6 : 3))) { link in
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
    @Environment(\.widgetItemLimit) private var itemLimit
    @Environment(\.widgetSpan) private var span
    @Environment(AppCore.self) private var core

    var body: some View {
        WidgetCardChrome(title: WidgetKind.snippets.title, symbol: WidgetKind.snippets.symbol) {
            let rows = core.snippetsStore.browserRows(matching: "")
            if rows.isEmpty {
                WidgetState(message: String(localized: "No snippets"))
            } else {
                WidgetList {
                    ForEach(rows.prefix(min(itemLimit, span == .wide ? 6 : 3))) { row in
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
    @Environment(\.widgetItemLimit) private var itemLimit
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
                    ForEach(entries.prefix(min(columns, itemLimit))) { entry in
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
    var isExpanded = false

    var body: some View {
        if let error = widgets.cache.documentErrors[slot.source] {
            WidgetCardChrome(title: slot.id, symbol: "exclamationmark.triangle") {
                WidgetState(message: error, symbol: "exclamationmark.triangle")
            }
        } else if let document = widgets.cache.documents[slot.source] {
            let resolved = document.resolved(profile: slot.settings.jsonProfile)
            WidgetCardChrome(title: resolved.title, symbol: resolved.symbol ?? "square.dashed") {
                let content = isExpanded ? resolved.detailDocument : resolved
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if isExpanded, let profiles = document.profiles, !profiles.isEmpty {
                        Menu(slot.settings.jsonProfile ?? String(localized: "Default")) {
                            Button("Default") { widgets.updateSettings(slot.id) { $0.jsonProfile = nil } }
                            ForEach(profiles.keys.sorted(), id: \.self) { name in
                                Button(name) { widgets.updateSettings(slot.id) { $0.jsonProfile = name } }
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .font(.caption2)
                    }
                    if isExpanded && ["list", "controls"].contains(content.template) {
                        ScrollView(.vertical, showsIndicators: false) {
                            JSONWidgetContent(document: content, isExpanded: true)
                        }
                    } else {
                        JSONWidgetContent(document: content, isExpanded: isExpanded)
                    }
                }
                .id(slot.settings.jsonProfile)
            }
        } else {
            WidgetCardChrome(title: slot.id, symbol: "square.dashed") {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    WidgetState(
                        message: String(localized: "Widget file is not in Application Support/widgets."))
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([widgets.widgetsFolder])
                    }
                    .buttonStyle(WidgetActionStyle())
                }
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
                action(document)
            }
        case "chart":
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                if let value = document.value { WidgetValue(value: value, unit: document.unit) }
                if let samples = document.samples, samples.filter(\.isFinite).count > 1 {
                    WidgetSparkline(samples: Array(samples.suffix(120)))
                } else {
                    WidgetState(message: String(localized: "No data"))
                }
                action(document)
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
                        isExpanded ? (document.items?.count ?? 0) : (span == .wide ? 4 : 3)
                    ).enumerated()), id: \.offset) { _, item in
                            itemRow(item)
                    }
                }
                action(document)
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
