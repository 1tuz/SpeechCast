import AVKit
import AVFoundation
import ImageIO
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct PreviewMedia: View {
    let url: URL
    let state: PreviewState

    var body: some View {
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .pdf) == true {
            PreviewMediaPDF(url: url, state: state)
        } else if type?.conforms(to: .image) == true {
            PreviewMediaImage(url: url, state: state)
        } else if type?.conforms(to: .audio) == true || type?.conforms(to: .movie) == true {
            PreviewMediaPlayer(url: url, state: state)
        } else {
            ContentUnavailableView("Unsupported file", systemImage: "doc")
        }
    }
}

private struct PreviewMediaImage: View {
    let url: URL
    let state: PreviewState
    @State private var image: NSImage?

    var body: some View {
        VStack {
            if let image {
                GeometryReader { proxy in
                    let fit = min(
                        proxy.size.width / max(1, image.size.width),
                        proxy.size.height / max(1, image.size.height), 1)
                    ScrollView([.horizontal, .vertical]) {
                        Image(nsImage: image)
                            .resizable()
                            .frame(
                                width: image.size.width * fit * state.zoom,
                                height: image.size.height * fit * state.zoom
                            )
                            .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                    }
                }
                HStack {
                    Button("Pick Color", systemImage: "eyedropper") {
                        NSColorSampler().show { color in
                            guard let color = color?.usingColorSpace(.sRGB) else { return }
                            let value = String(
                                format: "#%02X%02X%02X", Int(color.redComponent * 255),
                                Int(color.greenComponent * 255), Int(color.blueComponent * 255))
                            Task { @MainActor in state.selectedText = value }
                        }
                    }
                    Text(verbatim: state.selectedText).monospaced().textSelection(.enabled)
                    if !state.status {
                        Slider(value: Bindable(state).zoom, in: 0.25...4)
                        Text(state.zoom, format: .percent)
                    }
                }
                .padding()
            } else {
                ContentUnavailableView("Unable to open image", systemImage: "photo")
            }
        }
        .task(id: url) {
            let data = await Self.read(url)
            guard !Task.isCancelled else { return }
            image = data.flatMap(NSImage.init(data:))
            if let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
                let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                let width = properties[kCGImagePropertyPixelWidth],
                let height = properties[kCGImagePropertyPixelHeight]
            {
                state.info = "\(width) × \(height)"
            } else {
                state.info = ""
            }
        }
    }

    @concurrent private static func read(_ url: URL) async -> Data? {
        try? Data(contentsOf: url, options: .mappedIfSafe)
    }
}

private struct PreviewMediaPDF: View {
    let url: URL
    let state: PreviewState
    @State private var document: PDFDocument?
    @State private var showsThumbnails = false

    var body: some View {
        VStack {
            HStack {
                if !state.search { TextField("Search PDF", text: Bindable(state).query) }
                Button("Thumbnails", systemImage: "sidebar.left") { showsThumbnails.toggle() }
                if !state.status {
                    Slider(value: Bindable(state).zoom, in: 0.25...4)
                    Text(state.zoom, format: .percent)
                }
            }
            .padding()
            if let document {
                PreviewMediaPDFSurface(
                    url: url, document: document, state: state, showsThumbnails: showsThumbnails)
            } else {
                ContentUnavailableView("Unable to open PDF", systemImage: "doc")
            }
        }
        .task(id: url) {
            let data = await Self.read(url)
            guard !Task.isCancelled else { return }
            document = data.flatMap(PDFDocument.init(data:))
            state.info = document.map { String(localized: "\($0.pageCount) pages") } ?? ""
        }
    }

    @concurrent private static func read(_ url: URL) async -> Data? {
        try? Data(contentsOf: url, options: .mappedIfSafe)
    }
}

private struct PreviewMediaPDFSurface: NSViewRepresentable {
    let url: URL
    let document: PDFDocument
    let state: PreviewState
    let showsThumbnails: Bool

    func makeCoordinator() -> Coordinator { Coordinator(state: state) }

    func makeNSView(context: Context) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 0
        let pdf = PDFView()
        pdf.displayMode = .singlePageContinuous
        pdf.autoScales = true
        let thumbnails = PDFThumbnailView()
        thumbnails.pdfView = pdf
        thumbnails.widthAnchor.constraint(equalToConstant: 100).isActive = true
        stack.addArrangedSubview(thumbnails)
        stack.addArrangedSubview(pdf)
        context.coordinator.pdf = pdf
        context.coordinator.thumbnails = thumbnails
        NotificationCenter.default.addObserver(
            context.coordinator, selector: #selector(Coordinator.selectionChanged),
            name: .PDFViewSelectionChanged, object: pdf)
        return stack
    }

    func updateNSView(_ stack: NSStackView, context: Context) {
        guard let pdf = context.coordinator.pdf else { return }
        if pdf.document !== document { pdf.document = document }
        context.coordinator.thumbnails?.isHidden = !showsThumbnails
        pdf.autoScales = false
        pdf.scaleFactor = CGFloat(state.zoom)
        if context.coordinator.query != state.query || context.coordinator.url != url {
            context.coordinator.query = state.query
            context.coordinator.url = url
            context.coordinator.search?.cancel()
            let query = state.query
            let coordinator = context.coordinator
            coordinator.search = Task {
                let matches = await Self.find(query, in: url)
                guard !Task.isCancelled, coordinator.query == query, coordinator.url == url,
                    pdf.document === document
                else { return }
                let selections = matches.compactMap { match in
                    document.page(at: match.page)?.selection(
                        for: NSRange(location: match.location, length: match.length))
                }
                pdf.highlightedSelections = selections
                if let first = selections.first { pdf.go(to: first) }
            }
        }
    }

    static func dismantleNSView(_ stack: NSStackView, coordinator: Coordinator) {
        coordinator.search?.cancel()
        NotificationCenter.default.removeObserver(coordinator)
        coordinator.pdf?.document = nil
    }

    private struct Match: Sendable {
        let page: Int
        let location: Int
        let length: Int
    }

    @concurrent private static func find(_ query: String, in url: URL) async -> [Match] {
        guard !query.isEmpty, let document = PDFDocument(url: url) else { return [] }
        var matches: [Match] = []
        for pageIndex in 0..<document.pageCount {
            guard !Task.isCancelled else { return [] }
            guard let text = document.page(at: pageIndex)?.string as NSString? else { continue }
            var range = NSRange(location: 0, length: text.length)
            while range.length > 0 {
                guard !Task.isCancelled else { return [] }
                let found = text.range(of: query, options: .caseInsensitive, range: range)
                guard found.location != NSNotFound, found.length > 0 else { break }
                matches.append(Match(page: pageIndex, location: found.location, length: found.length))
                let next = NSMaxRange(found)
                range = NSRange(location: next, length: text.length - next)
            }
        }
        return matches
    }

    @MainActor final class Coordinator: NSObject {
        let state: PreviewState
        weak var pdf: PDFView?
        weak var thumbnails: PDFThumbnailView?
        var query = ""
        var url: URL?
        var search: Task<Void, Never>?

        init(state: PreviewState) { self.state = state }

        @objc func selectionChanged() {
            state.selectedText = pdf?.currentSelection?.string ?? ""
        }
    }
}

private struct PreviewMediaPlayer: View {
    let url: URL
    let state: PreviewState
    @State private var player: AVPlayer?
    @State private var waveform: [Float] = []
    @State private var speed: Float = 1

    private var isAudio: Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) == true
    }

    var body: some View {
        VStack {
            if isAudio && !waveform.isEmpty {
                Canvas { context, size in
                    let width = size.width / CGFloat(waveform.count)
                    for (index, sample) in waveform.enumerated() {
                        let height = max(1, CGFloat(sample) * size.height)
                        let rect = CGRect(
                            x: CGFloat(index) * width, y: (size.height - height) / 2,
                            width: max(1, width - 1), height: height)
                        context.fill(Path(rect), with: .foreground)
                    }
                }
                .frame(height: 80)
                .accessibilityLabel("Audio waveform")
            }
            PreviewMediaPlayerSurface(player: player)
            Picker("Playback speed", selection: $speed) {
                Text("0.5×").tag(Float(0.5))
                Text("1×").tag(Float(1))
                Text("1.5×").tag(Float(1.5))
                Text("2×").tag(Float(2))
            }
            .onChange(of: speed) { _, value in
                player?.defaultRate = value
                if player?.rate != 0 { player?.rate = value }
            }
        }
        .task(id: url) {
            stop()
            waveform = []
            let currentPlayer = AVPlayer(url: url)
            currentPlayer.defaultRate = speed
            player = currentPlayer
            state.info = url.lastPathComponent
            if isAudio {
                let samples = await Self.readWaveform(url)
                guard !Task.isCancelled, player === currentPlayer else { return }
                waveform = samples
            }
        }
        .onDisappear(perform: stop)
    }

    private func stop() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }

    @concurrent private static func readWaveform(_ url: URL) async -> [Float] {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return [] }
        let count = 160
        let framesPerBucket = max(1, Int64(file.length) / Int64(count))
        let capacity = AVAudioFrameCount(min(framesPerBucket, 4096))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: capacity)
        else { return [] }
        var samples = [Float](repeating: 0, count: count)
        var frame: Int64 = 0
        while frame < file.length && !Task.isCancelled {
            let length = AVAudioFrameCount(min(Int64(capacity), file.length - frame))
            do { try file.read(into: buffer, frameCount: length) } catch { return [] }
            guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return [] }
            for index in 0..<Int(buffer.frameLength) {
                let bucket = min(count - 1, Int((frame + Int64(index)) / framesPerBucket))
                for channel in 0..<Int(buffer.format.channelCount) {
                    samples[bucket] = max(samples[bucket], abs(channels[channel][index]))
                }
            }
            frame += Int64(buffer.frameLength)
        }
        guard !Task.isCancelled else { return [] }
        let peak = samples.max() ?? 0
        return peak > 0 ? samples.map { $0 / peak } : samples
    }
}

private struct PreviewMediaPlayerSurface: NSViewRepresentable {
    let player: AVPlayer?

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.videoGravity = .resizeAspect
        view.allowsPictureInPicturePlayback = true
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}
