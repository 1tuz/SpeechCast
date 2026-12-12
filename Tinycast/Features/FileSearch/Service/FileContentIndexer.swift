import Foundation

nonisolated enum FileContentIndexer {
    typealias Extract = @Sendable (FileContentCandidate) async throws -> String?
    typealias IsIdle = @Sendable () -> Bool
    typealias OnChange = @Sendable () -> Void

    @concurrent static func run(
        index: FileIndex, databaseURL: URL, fingerprint: UInt64,
        isIdle: @escaping IsIdle, extract: @escaping Extract, onChange: @escaping OnChange,
        throttle: Duration = .milliseconds(30)
    ) async throws {
        let database = try FileContentDatabase(url: databaseURL, fingerprint: fingerprint, writable: true)
        while !Task.isCancelled {
            var scan = index.beginContentScan()
            guard let stamp = scan?.stamp else { return }
            let scanID = UUID().uuidString
            var offset = 0
            var lastNotice = ContinuousClock.now
            var pendingSeen: [String] = []
            var collectingSeen = true

            func indexCandidate(_ candidate: FileContentCandidate) async throws {
                try Task.checkCancellation()
                while !isIdle() { try await Task.sleep(for: .seconds(2)) }
                guard let before = FileContentText.fingerprint(candidate.path) else { return }
                if try database.isUnchanged(path: candidate.path, fingerprint: before) {
                    if collectingSeen {
                        pendingSeen.append(candidate.path)
                        if pendingSeen.count >= 128 {
                            try database.markSeen(paths: pendingSeen, scan: scanID)
                            pendingSeen.removeAll(keepingCapacity: true)
                        }
                    }
                    return
                }
                let text: String
                do {
                    text = try await extract(candidate) ?? ""
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    return
                }
                try Task.checkCancellation()
                guard FileContentText.fingerprint(candidate.path) == before else { return }
                try database.upsert(path: candidate.path, fingerprint: before, text: text, scan: scanID)
                if lastNotice.duration(to: .now) >= .seconds(2) {
                    lastNotice = .now
                    onChange()
                }
                if throttle > .zero { try await Task.sleep(for: throttle) }
            }

            while let batch = scan?.batch(offset: offset) {
                for candidate in batch.candidates { try await indexCandidate(candidate) }
                offset = batch.nextOffset
                if batch.isFinished { break }
            }
            scan = nil
            guard index.contentChanges(after: stamp) != nil else { continue }
            try database.markSeen(paths: pendingSeen, scan: scanID)
            collectingSeen = false
            try database.finishScan(scanID)
            onChange()
            var cursor = stamp
            while !Task.isCancelled {
                guard let updates = index.contentChanges(after: cursor) else { break }
                for change in updates.changes {
                    try Task.checkCancellation()
                    try database.remove(paths: change.removed)
                    for candidate in change.added { try await indexCandidate(candidate) }
                }
                if !updates.changes.isEmpty { onChange() }
                cursor = updates.stamp
                try await Task.sleep(for: .seconds(2))
            }
        }
    }
}
