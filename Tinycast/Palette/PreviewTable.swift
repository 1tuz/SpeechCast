import Foundation
import SwiftUI

struct PreviewTable: View {
    let url: URL
    @Bindable var state: PreviewState
    @State private var rows: [[String]] = []
    @State private var error: String?
    @State private var sortColumn = -1
    @State private var ascending = true

    private var filtered: [[String]] {
        let query = state.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = rows.filter {
            query.isEmpty || $0.contains { $0.localizedCaseInsensitiveContains(query) }
        }
        guard sortColumn >= 0 else { return matching }
        return matching.sorted { left, right in
            let a = sortColumn < left.count ? left[sortColumn] : ""
            let b = sortColumn < right.count ? right[sortColumn] : ""
            let comparison = a.localizedStandardCompare(b)
            return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
        }
    }

    var body: some View {
        VStack(alignment: .leading) {
            if let error {
                Text(error).foregroundStyle(.secondary).textSelection(.enabled)
            } else {
                ScrollView([.horizontal, .vertical]) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if let first = rows.first {
                            HStack {
                                ForEach(first.indices, id: \.self) { column in
                                    Button("Column \(column + 1)") {
                                        if sortColumn == column {
                                            ascending.toggle()
                                        } else {
                                            sortColumn = column; ascending = true
                                        }
                                    }.frame(width: 180, alignment: .leading)
                                }
                            }.font(.caption.bold())
                        }
                        ForEach(Array(filtered.enumerated()), id: \.offset) { _, row in
                            HStack {
                                ForEach(row.indices, id: \.self) { column in
                                    Text(row[column]).lineLimit(1).textSelection(.enabled)
                                        .frame(width: 180, alignment: .leading)
                                }
                            }
                            .font(.system(size: 12 * state.zoom))
                            .padding(.vertical, 3)
                        }
                    }.padding()
                }
            }
        }
        .task(id: url) {
            let source = url
            let cancellation = PreviewTableCancellation()
            let task = Task.detached(priority: .userInitiated) {
                PreviewTableLoader.load(source, cancellation: cancellation)
            }
            let result = await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                cancellation.cancel()
                task.cancel()
            }
            guard !Task.isCancelled, source == url else { return }
            rows = result.rows
            error = result.error
            state.info = result.info
        }
    }
}

private final class PreviewTableCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    nonisolated func start(_ process: Process) throws -> ProcessExit {
        lock.lock()
        defer { lock.unlock() }
        guard !cancelled else { throw CancellationError() }
        let exit = try process.runObservingExit()
        self.process = process
        return exit
    }

    nonisolated func cancel() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        if let process, process.isRunning { process.terminate() }
    }
}

private enum PreviewTableLoader {
    struct Result: Sendable {
        let rows: [[String]]
        let info: String
        let error: String?
    }

    nonisolated static func load(_ url: URL, cancellation: PreviewTableCancellation) -> Result {
        do {
            let values = try url.resourceValues(forKeys: [.isDirectoryKey])
            if values.isDirectory == true { return try directory(url) }
            if ["csv", "tsv"].contains(url.pathExtension.lowercased()) { return try delimited(url) }
            return try archive(url, cancellation: cancellation)
        } catch {
            return Result(rows: [], info: "", error: error.localizedDescription)
        }
    }

    nonisolated private static func directory(_ url: URL) throws -> Result {
        let children = try FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey], options: [])
        var total: Int64 = 0
        let rows = children.prefix(10_000).map { child in
            let values = try? child.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            if values?.isDirectory == false { total += Int64(values?.fileSize ?? 0) }
            let size =
                values?.isDirectory == true
                ? "—"
                : ByteCountFormatter.string(
                    fromByteCount: Int64(values?.fileSize ?? 0), countStyle: .file)
            return [child.lastPathComponent, size]
        }
        let size = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
        return Result(rows: rows, info: "\(rows.count) / \(children.count) · \(size)", error: nil)
    }

    nonisolated private static func delimited(_ url: URL) throws -> Result {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 2_000_000) ?? Data()
        guard let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        let delimiter: Character = url.pathExtension.lowercased() == "tsv" ? "\t" : ","
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var iterator = text.makeIterator()
        var pending: Character?
        while let character = pending ?? iterator.next() {
            pending = nil
            if character == "\"" {
                if quoted, let next = iterator.next() {
                    if next == "\"" { field.append("\"") } else { quoted = false; pending = next }
                } else {
                    quoted.toggle()
                }
            } else if character == delimiter && !quoted {
                guard row.count < 255 else { throw CocoaError(.fileReadTooLarge) }
                row.append(field); field = ""
            } else if character.isNewline && !quoted {
                row.append(field); rows.append(row); row = []; field = ""
                if rows.count == 10_000 { break }
            } else {
                field.append(character)
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return Result(rows: rows, info: "\(rows.count) × \(rows.first?.count ?? 0)", error: nil)
    }

    nonisolated private static func archive(
        _ url: URL, cancellation: PreviewTableCancellation
    ) throws -> Result {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/tar")
        process.arguments = ["-tf", url.path]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let exit = try cancellation.start(process)
        var data = Data()
        while data.count < 2_000_000 {
            let chunk =
                try pipe.fileHandleForReading.read(upToCount: min(65_536, 2_000_000 - data.count)) ?? Data()
            if chunk.isEmpty { break }
            data.append(chunk)
        }
        let truncated = data.count == 2_000_000
        if truncated && process.isRunning { process.terminate() }
        exit.wait()
        try Task.checkCancellation()
        if process.terminationStatus != 0 && !truncated {
            throw CocoaError(.fileReadCorruptFile)
        }
        let text = String(bytes: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        let rows = text.split(whereSeparator: \.isNewline).prefix(10_000).map { [String($0)] }
        return Result(rows: rows, info: "Σ \(rows.count)", error: nil)
    }
}
