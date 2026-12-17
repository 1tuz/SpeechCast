import Foundation
import Synchronization
import UniformTypeIdentifiers

final class FileIndex: Sendable {
    /// Past this many changes since the snapshot, a rebuild is cheaper than carrying them.
    static let rebuildThreshold = 100_000

    fileprivate struct Added: Sendable {
        let name: String
        let isDirectory: Bool
        let mtime: UInt32
        let prior: Int8
        let mask: UInt64

        var isRecent: Bool { prior == 2 && !isDirectory }
    }

    fileprivate struct State: Sendable {
        var contentEpoch = UUID()
        var contentRevision = 0
        var contentJournal: [FileContentChange] = []
        var contentJournalWeight = 0
        var contentJournalFloor = 0
        var snapshot: FileIndexSnapshot?
        var policy: FileSearchPolicy?
        var dead: [UInt64] = []
        var deadCount = 0
        var added: [String: Added] = [:]
        var addedChildren: [String: Set<String>] = [:]
        var recentRevision = 0

        var changeCount: Int { deadCount + added.count }

        mutating func recordContent(removed: [String], added: [FileContentCandidate]) {
            let weight = removed.count + added.count
            guard weight > 0 else { return }
            contentRevision &+= 1
            if weight > 8_192 {
                contentJournal.removeAll()
                contentJournalWeight = 0
                contentJournalFloor = contentRevision
                return
            }
            contentJournal.append(FileContentChange(revision: contentRevision, removed: removed, added: added))
            contentJournalWeight += weight
            while contentJournal.count > 256 || contentJournalWeight > 8_192 {
                let discarded = contentJournal.removeFirst()
                contentJournalWeight -= discarded.removed.count + discarded.added.count
                contentJournalFloor = discarded.revision
            }
        }

        func isDead(_ index: Int) -> Bool { dead[index >> 6] & (1 << UInt64(index & 63)) != 0 }

        mutating func kill(_ index: Int, in snapshot: FileIndexSnapshot) {
            markDead(index, in: snapshot)
            guard snapshot.isDirectory(index) else { return }
            for descendant in snapshot.subtree(of: index) { markDead(descendant, in: snapshot) }
        }

        private mutating func markDead(_ index: Int, in snapshot: FileIndexSnapshot) {
            let bit: UInt64 = 1 << UInt64(index & 63)
            guard dead[index >> 6] & bit == 0 else { return }
            dead[index >> 6] |= bit
            deadCount += 1
            if snapshot.prior[index] == 2, !snapshot.isDirectory(index) { recentRevision &+= 1 }
        }

        mutating func add(_ path: String, _ child: FileIndexCrawler.Child) {
            var name = child.name
            let mask = name.withUTF8(FileSearchQuery.nameMask)
            let entry = Added(
                name: child.name, isDirectory: child.isDirectory, mtime: child.mtime,
                prior: child.prior, mask: mask)
            added[path] = entry
            addedChildren[parentPath(of: path), default: []].insert(child.name)
            if entry.isRecent { recentRevision &+= 1 }
        }

        mutating func remove(_ path: String, isDirectory: Bool) {
            if let entry = added.removeValue(forKey: path) {
                addedChildren[parentPath(of: path)]?.remove(entry.name)
                if entry.isRecent { recentRevision &+= 1 }
            }
            guard isDirectory else { return }
            let prefix = path == "/" ? "/" : path + "/"
            for key in added.keys.filter({ $0.hasPrefix(prefix) }) {
                let entry = added.removeValue(forKey: key)
                if entry?.isRecent == true { recentRevision &+= 1 }
            }
            for key in addedChildren.keys.filter({ $0 == path || $0.hasPrefix(prefix) }) {
                addedChildren.removeValue(forKey: key)
            }
        }
    }

    private let state = Mutex(State())
    private let lister = Mutex(FileIndexCrawler.Lister())

    var snapshot: FileIndexSnapshot? { state.withLock { $0.snapshot } }

    var contentScanStamp: FileContentScanStamp? {
        state.withLock {
            guard $0.snapshot != nil else { return nil }
            return FileContentScanStamp(epoch: $0.contentEpoch, revision: $0.contentRevision)
        }
    }

    struct ContentScan: Sendable {
        fileprivate let captured: State

        var stamp: FileContentScanStamp {
            FileContentScanStamp(epoch: captured.contentEpoch, revision: captured.contentRevision)
        }

        func batch(offset: Int, limit: Int = 1_024) -> FileContentBatch? {
            FileIndex.contentBatch(captured, offset: offset, limit: limit)
        }
    }

    func beginContentScan() -> ContentScan? {
        state.withLock { state in
            guard state.snapshot != nil else { return nil }
            return ContentScan(captured: state)
        }
    }

    func contentChanges(after stamp: FileContentScanStamp) -> FileContentChanges? {
        state.withLock { state in
            guard state.snapshot != nil, state.contentEpoch == stamp.epoch,
                stamp.revision >= state.contentJournalFloor, stamp.revision <= state.contentRevision
            else { return nil }
            return FileContentChanges(
                stamp: FileContentScanStamp(epoch: state.contentEpoch, revision: state.contentRevision),
                changes: state.contentJournal.filter { $0.revision > stamp.revision })
        }
    }

    func contentBatch(stamp: FileContentScanStamp, offset: Int, limit: Int = 1_024) -> FileContentBatch? {
        let current = state.withLock { $0 }
        guard current.snapshot != nil,
            stamp == FileContentScanStamp(epoch: current.contentEpoch, revision: current.contentRevision),
            offset >= 0, limit > 0 else { return nil }
        return Self.contentBatch(current, offset: offset, limit: limit)
    }

    private static func contentBatch(_ current: State, offset: Int, limit: Int) -> FileContentBatch? {
        guard let snapshot = current.snapshot, offset >= 0, limit > 0 else { return nil }
        let total = snapshot.entryCount + current.added.count
        guard offset <= total else { return nil }
        let end = min(total, offset + min(limit, 4_096))
        var candidates: [FileContentCandidate] = []
        if offset < snapshot.entryCount {
            for entry in offset..<min(end, snapshot.entryCount)
            where !snapshot.isDirectory(entry) && !current.isDead(entry) {
                let name = snapshot.nameString(entry)
                guard let kind = FileContentKind.classify(name) else { continue }
                let path = snapshot.path(of: entry)
                if current.added[path] == nil { candidates.append(FileContentCandidate(path: path, kind: kind)) }
            }
        }
        if end > snapshot.entryCount {
            let start = max(0, offset - snapshot.entryCount)
            let count = end - max(offset, snapshot.entryCount)
            for (path, entry) in current.added.dropFirst(start).prefix(count) where !entry.isDirectory {
                if let kind = FileContentKind.classify(entry.name) {
                    candidates.append(FileContentCandidate(path: path, kind: kind))
                }
            }
        }
        return FileContentBatch(candidates: candidates, nextOffset: end, isFinished: end == total)
    }

    func contentResults(_ hits: [FileContentHit], filter: FileSearchFilter) -> [FileSearchResult] {
        let current = state.withLock { $0 }
        guard let snapshot = current.snapshot, let policy = current.policy else { return [] }
        var types = TypeFilter(filter: filter)
        return hits.compactMap { hit in
            let isIndexed: Bool
            if let entry = current.added[hit.path] {
                isIndexed = !entry.isDirectory
            } else if let entry = snapshot.lookup(hit.path) {
                isIndexed = !snapshot.isDirectory(entry) && !current.isDead(entry)
            } else {
                isIndexed = false
            }
            guard isIndexed, FileContentText.fingerprint(hit.path) == hit.fingerprint else { return nil }
            let url = URL(fileURLWithPath: hit.path)
            var name = url.lastPathComponent
            guard name.withUTF8({ types.accepts(name: $0, isDirectory: false) }) else { return nil }
            return FileSearchResult(url: url, isDirectory: false, homeDirectory: policy.homeDirectory)
        }
    }

    var itemCount: Int {
        state.withLock { state in
            guard let snapshot = state.snapshot else { return 0 }
            return snapshot.entryCount - snapshot.rootCount - state.deadCount + state.added.count
        }
    }

    /// Moves only when a file Recent can list comes, goes or is saved.
    var recentRevision: Int { state.withLock { $0.recentRevision } }

    func replace(with snapshot: FileIndexSnapshot?, policy: FileSearchPolicy?) {
        let words = ((snapshot?.entryCount ?? 0) + 63) / 64
        state.withLock {
            $0 = State(snapshot: snapshot, policy: policy, dead: [UInt64](repeating: 0, count: words))
        }
    }

    func search(_ query: FileSearchQuery.Prepared, filter: FileSearchFilter) -> [FileSearchResult] {
        let state = state.withLock { $0 }
        guard let policy = state.policy else { return [] }
        let place = query.location.flatMap { Self.place($0, filter: filter, home: policy.homeDirectory) }
        let isBrowsing = query.location.map { $0.hasSuffix("/") || $0 == "~" || place == nil } ?? false
        if let location = query.location, isBrowsing,
            let snapshot = state.snapshot,
            let browsed = Self.browse(location, filter: filter, state: state, snapshot: snapshot, policy: policy)
        {
            return browsed
        }
        guard let snapshot = state.snapshot, !query.terms.isEmpty else {
            return place.map { [$0] } ?? []
        }
        var found = Self.indexed(query, filter: filter, state: state, snapshot: snapshot, policy: policy)
        guard let place else { return found }
        found.removeAll { $0.id == place.id }
        if found.count == FileSearchQuery.resultLimit { found.removeLast() }
        found.insert(place, at: 0)
        return found
    }

    private static func browse(
        _ location: String, filter: FileSearchFilter, state: State,
        snapshot: FileIndexSnapshot, policy: FileSearchPolicy
    ) -> [FileSearchResult]? {
        guard !location.utf8.contains(0), location.hasPrefix("/") || location == "~" || location.hasPrefix("~/")
        else { return nil }
        let expanded = location.hasPrefix("~") ? policy.homeDirectory.path + location.dropFirst() : location
        let browsingFolder = location.hasSuffix("/") || location == "~"
        let path = String(expanded)
        let folderInput = browsingFolder ? path : (path as NSString).deletingLastPathComponent
        guard let resolved = realpath(folderInput, nil) else { return nil }
        defer { free(resolved) }
        let folder = String(cString: resolved)
        let prefix = browsingFolder ? "" : FileSearchQuery.fold((path as NSString).lastPathComponent)
        let overlay = state.added[folder]
        let base = overlay == nil ? snapshot.lookup(folder) : nil
        guard overlay?.isDirectory == true || base.map({ snapshot.isDirectory($0) && !state.isDead($0) }) == true
        else { return nil }
        var matches: [FileSearchResult] = []
        var types = TypeFilter(filter: filter)
        func precedes(_ lhs: FileSearchResult, _ rhs: FileSearchResult) -> Bool {
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        func append(_ name: String, isDirectory: Bool) {
            guard FileSearchQuery.fold(name).hasPrefix(prefix) else { return }
            var name = name
            guard name.withUTF8({ types.accepts(name: $0, isDirectory: isDirectory) }) else { return }
            let path = FileIndexCrawler.path(folder, name)
            let result = FileSearchResult(
                url: URL(fileURLWithPath: path, isDirectory: isDirectory),
                isDirectory: isDirectory, homeDirectory: policy.homeDirectory)
            if matches.count == FileSearchQuery.resultLimit, let last = matches.last, !precedes(result, last) {
                return
            }
            var lower = 0
            var upper = matches.count
            while lower < upper {
                let middle = (lower + upper) / 2
                if precedes(result, matches[middle]) { upper = middle } else { lower = middle + 1 }
            }
            matches.insert(result, at: lower)
            if matches.count > FileSearchQuery.resultLimit { matches.removeLast() }
        }
        if let base {
            for index in snapshot.children(of: base) where !state.isDead(index) {
                let name = snapshot.nameString(index)
                if state.added[FileIndexCrawler.path(folder, name)] == nil {
                    append(name, isDirectory: snapshot.isDirectory(index))
                }
            }
        }
        for name in state.addedChildren[folder] ?? [] {
            if let entry = state.added[FileIndexCrawler.path(folder, name)] {
                append(name, isDirectory: entry.isDirectory)
            }
        }
        return matches
    }

    private static func indexed(
        _ query: FileSearchQuery.Prepared, filter: FileSearchFilter, state: State,
        snapshot: FileIndexSnapshot, policy: FileSearchPolicy
    ) -> [FileSearchResult] {
        let limit = FileSearchQuery.resultLimit
        let named = Self.results(
            Self.named(query, filter: filter, state: state, snapshot: snapshot, limit: limit),
            limit: limit, policy: policy)
        guard query.reachesFolders, named.count < limit else { return named }
        let throughFolders = Self.throughFolders(
            query, filter: filter, state: state, snapshot: snapshot, limit: limit - named.count)
        return named + Self.results(throughFolders, limit: limit - named.count, policy: policy)
    }

    private static func place(
        _ location: String, filter: FileSearchFilter, home: URL
    ) -> FileSearchResult? {
        let path = location.hasPrefix("~") ? home.path + location.dropFirst() : location
        guard !path.utf8.contains(0) else { return nil }
        let typedURL = URL(filePath: path, directoryHint: .notDirectory)
        guard
            let values = try? typedURL.resourceValues(
                forKeys: [.canonicalPathKey, .isDirectoryKey, .isSymbolicLinkKey]),
            let canonical = values.canonicalPath, let isDirectory = values.isDirectory
        else { return nil }
        if !isDirectory, path.hasSuffix("/") || values.isSymbolicLink == true,
            !FileManager.default.fileExists(atPath: path)
        {
            return nil
        }
        let url = URL(filePath: canonical, directoryHint: isDirectory ? .isDirectory : .notDirectory)
        var types = TypeFilter(filter: filter)
        var name = url.lastPathComponent
        guard name.withUTF8({ types.accepts(name: $0, isDirectory: isDirectory) }) else { return nil }
        return FileSearchResult(url: url, isDirectory: isDirectory, homeDirectory: home)
    }

    func recent(filter: FileSearchFilter) -> [FileSearchResult] {
        let state = state.withLock { $0 }
        guard let snapshot = state.snapshot, let policy = state.policy else { return [] }
        let limit = FileSearchQuery.recentLimit
        let base = Self.collect(snapshot.rootCount..<snapshot.entryCount, limit: limit) { range, top in
            var types = TypeFilter(filter: filter)
            for index in range where snapshot.prior[index] == 2 && !snapshot.isDirectory(index) {
                guard !state.isDead(index),
                    types.accepts(name: snapshot.name(index), isDirectory: false)
                else { continue }
                top.insert(Int(snapshot.mtime[index]), index)
            }
        }
        var ranked = Self.ranked(base, in: snapshot)
        var types = TypeFilter(filter: filter)
        for (path, entry) in state.added where entry.isRecent {
            var name = entry.name
            guard name.withUTF8({ types.accepts(name: $0, isDirectory: false) }) else { continue }
            ranked.append(Ranked(score: Int(entry.mtime), path: path, isDirectory: false))
        }
        return Self.results(ranked, limit: limit, policy: policy)
    }

    private static func named(
        _ query: FileSearchQuery.Prepared, filter: FileSearchFilter, state: State,
        snapshot: FileIndexSnapshot, limit: Int
    ) -> [Ranked] {
        let names = NameScores(count: snapshot.nameCount)
        chunked(0..<snapshot.nameCount, alignment: 64) { range in
            for id in range where snapshot.nameMask[id] & query.mask == query.mask {
                let score = FileSearchQuery.score(
                    query, name: snapshot.name(id: id), mask: snapshot.nameMask[id], prior: 0)
                if let score { names.set(id, score) }
            }
        }
        let base =
            names.isEmpty
            ? []
            : collect(snapshot.rootCount..<snapshot.entryCount, limit: limit) { range, top in
                var types = TypeFilter(filter: filter)
                for index in range {
                    let id = Int(snapshot.nameID[index])
                    guard let score = names.score(id), !state.isDead(index),
                        types.accepts(name: snapshot.name(id: id), isDirectory: snapshot.isDirectory(index))
                    else { continue }
                    top.insert(score + FileSearchQuery.priorWeight * Int(snapshot.prior[index]), index)
                }
            }
        var ranked = Self.ranked(base, in: snapshot)
        var types = TypeFilter(filter: filter)
        for (path, entry) in state.added where entry.mask & query.mask == query.mask {
            var name = entry.name
            let score = name.withUTF8 { name -> Int? in
                guard
                    let score = FileSearchQuery.score(
                        query, name: name, mask: entry.mask, prior: entry.prior),
                    types.accepts(name: name, isDirectory: entry.isDirectory)
                else { return nil }
                return score
            }
            guard let score else { continue }
            ranked.append(Ranked(score: score, path: path, isDirectory: entry.isDirectory))
        }
        return ranked
    }

    private static func throughFolders(
        _ query: FileSearchQuery.Prepared, filter: FileSearchFilter, state: State,
        snapshot: FileIndexSnapshot, limit: Int
    ) -> [Ranked] {
        let every = query.everyTerm
        let names = SharedBuffer(repeating: FileSearchQuery.TermHits(), count: snapshot.nameCount)
        chunked(0..<snapshot.nameCount) { range in
            for id in range {
                names[id] = FileSearchQuery.hits(
                    query, name: snapshot.name(id: id), mask: snapshot.nameMask[id])
            }
        }
        let folders = folderTerms(snapshot, names: names)
        let base = collect(0..<snapshot.folderCount, limit: limit) { range, top in
            var types = TypeFilter(filter: filter)
            for folder in range where folders[folder] != 0 {
                let inherited = folders[folder]
                for index in snapshot.children(ofFolder: folder) {
                    let id = Int(snapshot.nameID[index])
                    let held = names[id].held
                    guard held != 0, held != every, held | inherited == every, !state.isDead(index)
                    else { continue }
                    let name = snapshot.name(id: id)
                    guard types.accepts(name: name, isDirectory: snapshot.isDirectory(index)),
                        let score = FileSearchQuery.score(
                            query, name: name, mask: snapshot.nameMask[id], holding: held,
                            prior: snapshot.prior[index])
                    else { continue }
                    top.insert(score, index)
                }
            }
        }
        var ranked = Self.ranked(base, in: snapshot)
        let roots = snapshot.roots
        var types = TypeFilter(filter: filter)
        for (path, entry) in state.added {
            var name = entry.name
            let score = name.withUTF8 { name -> Int? in
                let held = FileSearchQuery.hits(query, name: name, mask: entry.mask).held
                guard held != 0, held != every,
                    held | folderTerms(of: path, roots: roots, query: query) == every,
                    types.accepts(name: name, isDirectory: entry.isDirectory)
                else { return nil }
                return FileSearchQuery.score(
                    query, name: name, mask: entry.mask, holding: held, prior: entry.prior)
            }
            guard let score else { continue }
            ranked.append(Ranked(score: score, path: path, isDirectory: entry.isDirectory))
        }
        return ranked
    }

    /// A parent's number is below its children's, so one forward pass completes every folder.
    private static func folderTerms(
        _ snapshot: FileIndexSnapshot, names: SharedBuffer<FileSearchQuery.TermHits>
    ) -> SharedBuffer<UInt8> {
        let terms = SharedBuffer<UInt8>(repeating: 0, count: snapshot.folderCount)
        chunked(snapshot.rootCount..<snapshot.entryCount) { range in
            snapshot.forEachFolder(in: range) { index, folder in
                terms[folder] = names[Int(snapshot.nameID[index])].startingWords
            }
        }
        for folder in 0..<snapshot.folderCount {
            let inherited = terms[folder]
            guard inherited != 0 else { continue }
            for child in snapshot.folders(in: snapshot.children(ofFolder: folder)) {
                terms[child] |= inherited
            }
        }
        return terms
    }

    private static func folderTerms(
        of path: String, roots: [String], query: FileSearchQuery.Prepared
    ) -> UInt8 {
        guard let root = roots.first(where: { FileSearchScope.contains($0, path) }) else { return 0 }
        var terms: UInt8 = 0
        for var folder in path.dropFirst(root.count).split(separator: "/").dropLast() {
            terms |= folder.withUTF8 { name in
                FileSearchQuery.hits(query, name: name, mask: FileSearchQuery.nameMask(name)).startingWords
            }
        }
        return terms
    }

    private struct Ranked {
        let score: Int
        let path: String
        let isDirectory: Bool
    }

    private static func ranked(_ hits: [TopHits.Hit], in snapshot: FileIndexSnapshot) -> [Ranked] {
        hits.map { hit in
            Ranked(
                score: hit.score, path: snapshot.path(of: hit.index),
                isDirectory: snapshot.isDirectory(hit.index))
        }
    }

    private static func results(
        _ ranked: [Ranked], limit: Int, policy: FileSearchPolicy
    ) -> [FileSearchResult] {
        ranked.sorted { left, right in
            if left.score != right.score { return left.score > right.score }
            if left.path.count != right.path.count { return left.path.count < right.path.count }
            return left.path < right.path
        }
        .prefix(limit)
        .map { hit in
            FileSearchResult(
                url: URL(filePath: hit.path, directoryHint: hit.isDirectory ? .isDirectory : .notDirectory),
                isDirectory: hit.isDirectory, homeDirectory: policy.homeDirectory)
        }
    }

    /// Only the overall best come back, so no more paths are built than can be shown.
    private static func collect(
        _ range: Range<Int>, limit: Int, _ scan: @Sendable (Range<Int>, inout TopHits) -> Void
    ) -> [TopHits.Hit] {
        let gathered = Gathered()
        chunked(range) { range in
            var top = TopHits(limit: limit)
            scan(range, &top)
            gathered.append(top.best)
        }
        let hits = gathered.hits.sorted { left, right in
            left.score != right.score ? left.score > right.score : left.index < right.index
        }
        return Array(hits.prefix(limit))
    }

    /// Splits `range` across the cores; `alignment` keeps chunks off each other's bitset words.
    private static func chunked(
        _ range: Range<Int>, alignment: Int = 1, _ body: @Sendable (Range<Int>) -> Void
    ) {
        let chunks = max(1, min(ProcessInfo.processInfo.activeProcessorCount, range.count / 32_768))
        let size = ((range.count + chunks - 1) / chunks + alignment - 1) / alignment * alignment
        DispatchQueue.concurrentPerform(iterations: chunks) { chunk in
            let lower = range.lowerBound + chunk * size
            let upper = min(range.upperBound, lower + size)
            if lower < upper { body(lower..<upper) }
        }
    }

    /// Idempotent, so a replayed or duplicate event is harmless; true asks for a rebuild.
    @discardableResult
    func apply(folder path: String, recursive: Bool = false) -> Bool {
        guard let (snapshot, changes) = diff(folder: path, recursive: recursive) else {
            noteContentEvent(folder: path, recursive: recursive)
            return false
        }
        let needsRebuild = state.withLock { state in
            // A rebuild landed meanwhile; it replays this event from its own start.
            guard state.snapshot === snapshot else { return false }
            for index in changes.kills { state.kill(index, in: snapshot) }
            for removal in changes.removals { state.remove(removal.path, isDirectory: removal.isDirectory) }
            for (childPath, child) in changes.additions { state.add(childPath, child) }
            let removed = changes.kills.compactMap { index -> String? in
                let path = snapshot.path(of: index)
                return snapshot.isDirectory(index) || FileContentKind.classify(snapshot.nameString(index)) != nil
                    ? path : nil
            } + changes.removals.compactMap { removal -> String? in
                removal.isDirectory || FileContentKind.classify((removal.path as NSString).lastPathComponent) != nil
                    ? removal.path : nil
            }
            let added = changes.additions.compactMap { path, child -> FileContentCandidate? in
                guard !child.isDirectory, let kind = FileContentKind.classify(child.name) else { return nil }
                return FileContentCandidate(path: path, kind: kind)
            }
            state.recordContent(removed: removed, added: added)
            return state.changeCount > Self.rebuildThreshold
        }
        noteContentEvent(folder: path, recursive: recursive)
        return needsRebuild
    }

    private func noteContentEvent(folder: String, recursive: Bool) {
        state.withLock { state in
            guard let snapshot = state.snapshot else { return }
            let overlay = state.added[folder]
            let base = overlay == nil ? snapshot.lookup(folder) : nil
            guard overlay?.isDirectory == true || base.map({ snapshot.isDirectory($0) && !state.isDead($0) }) == true
            else { return }
            var candidates: [FileContentCandidate] = []
            if let base {
                let range = recursive ? snapshot.subtree(of: base) : snapshot.children(of: base)
                for entry in range where !snapshot.isDirectory(entry) && !state.isDead(entry) {
                    guard let kind = FileContentKind.classify(snapshot.nameString(entry)) else { continue }
                    let path = snapshot.path(of: entry)
                    if state.added[path] == nil { candidates.append(FileContentCandidate(path: path, kind: kind)) }
                    if candidates.count > 8_192 { break }
                }
            }
            if candidates.count <= 8_192 {
                if recursive {
                    let prefix = folder == "/" ? "/" : folder + "/"
                    for (path, entry) in state.added where !entry.isDirectory && path.hasPrefix(prefix) {
                        guard let kind = FileContentKind.classify(entry.name) else { continue }
                        candidates.append(FileContentCandidate(path: path, kind: kind))
                        if candidates.count > 8_192 { break }
                    }
                } else {
                    for name in state.addedChildren[folder] ?? [] {
                        let path = FileIndexCrawler.path(folder, name)
                        guard let entry = state.added[path], !entry.isDirectory,
                            let kind = FileContentKind.classify(name) else { continue }
                        candidates.append(FileContentCandidate(path: path, kind: kind))
                        if candidates.count > 8_192 { break }
                    }
                }
            }
            state.recordContent(removed: [], added: candidates)
        }
    }

    /// Its copy of the state dies on return, so `apply` writes the overlay without copying it.
    private func diff(
        folder path: String, recursive: Bool
    ) -> (FileIndexSnapshot, FolderDiff.Changes)? {
        let current = state.withLock { $0 }
        guard let snapshot = current.snapshot, let policy = current.policy else { return nil }
        let overlay = current.added[path]
        let base =
            overlay == nil
            ? snapshot.lookup(path).flatMap { index in
                snapshot.isDirectory(index) && !current.isDead(index) ? index : nil
            } : nil
        guard
            let prior = overlay?.isDirectory == true ? overlay?.prior : base.map({ snapshot.prior[$0] })
        else { return nil }

        var diff = FolderDiff(folder: path, state: current, snapshot: snapshot, policy: policy)
        let listed = lister.withLock { lister in
            recursive
                ? diff.rescan(base: base, prior: prior, using: lister)
                : diff.compare(base: base, prior: prior, using: lister)
        }
        guard listed, !diff.changes.isEmpty else { return nil }
        return (snapshot, diff.changes)
    }

    /// One folder's changes. A row that did not change costs a `memcmp` and allocates nothing.
    private struct FolderDiff {
        struct Changes {
            var kills: [Int] = []
            var removals: [(path: String, isDirectory: Bool)] = []
            var additions: [(String, FileIndexCrawler.Child)] = []

            var isEmpty: Bool { kills.isEmpty && removals.isEmpty && additions.isEmpty }
        }

        let folder: String
        let state: State
        let snapshot: FileIndexSnapshot
        let policy: FileSearchPolicy
        private(set) var changes = Changes()
        /// Walked once the listing is released, since walking reuses the same lister.
        private var newFolders: [(path: String, prior: Int8)] = []

        init(folder: String, state: State, snapshot: FileIndexSnapshot, policy: FileSearchPolicy) {
            self.folder = folder
            self.state = state
            self.snapshot = snapshot
            self.policy = policy
        }

        /// Both sides are sorted by name bytes, so one merge pass finds every difference.
        mutating func compare(base: Int?, prior: Int8, using lister: FileIndexCrawler.Lister) -> Bool {
            let overlayNames = state.addedChildren[folder] ?? []
            let listed: Void? = lister.list(folder, prior: prior, policy: policy) { entries, order, name in
                let rows = base.map(snapshot.children(of:)) ?? 0..<0
                var row = rows.lowerBound
                var overlaySeen = 0
                for position in order {
                    let entry = entries[position]
                    let entryName = name(entry)
                    while row < rows.upperBound, FileIndexCrawler.compare(snapshot.name(row), entryName) < 0 {
                        killIfAlive(row)
                        row += 1
                    }
                    if row < rows.upperBound, FileIndexCrawler.compare(snapshot.name(row), entryName) == 0 {
                        let matched = row
                        row += 1
                        if !state.isDead(matched) {
                            if hasChanged(matched, to: entry) {
                                kill(matched)
                                add(entry, named: String(decoding: entryName, as: UTF8.self))
                            }
                            continue
                        }
                    }
                    let text = String(decoding: entryName, as: UTF8.self)
                    guard overlayNames.contains(text) else {
                        add(entry, named: text)
                        continue
                    }
                    overlaySeen += 1
                    update(text, to: entry)
                }
                while row < rows.upperBound {
                    killIfAlive(row)
                    row += 1
                }
                guard overlaySeen < overlayNames.count else { return }
                let onDisk = Set(order.map { String(decoding: name(entries[$0]), as: UTF8.self) })
                for gone in overlayNames where !onDisk.contains(gone) { removeAdded(gone) }
            }
            guard listed != nil else { return false }
            walkNewFolders(using: lister)
            return true
        }

        /// For an event that lost its detail: everything beneath the folder is listed afresh.
        mutating func rescan(base: Int?, prior: Int8, using lister: FileIndexCrawler.Lister) -> Bool {
            if let base {
                for row in snapshot.children(of: base) { killIfAlive(row) }
            }
            for name in state.addedChildren[folder] ?? [] { removeAdded(name) }
            let listed: Void? = lister.list(folder, prior: prior, policy: policy) { entries, _, name in
                for entry in entries { add(entry, named: String(decoding: name(entry), as: UTF8.self)) }
            }
            guard listed != nil else { return false }
            walkNewFolders(using: lister)
            return true
        }

        /// Only Recent reads a date, and it lists home files alone, so other churn is ignored.
        private func hasChanged(_ row: Int, to entry: FileIndexCrawler.Entry) -> Bool {
            if snapshot.isDirectory(row) != entry.isDirectory { return true }
            return !entry.isDirectory && snapshot.prior[row] == 2 && snapshot.mtime[row] != entry.mtime
        }

        private mutating func update(_ name: String, to entry: FileIndexCrawler.Entry) {
            let path = FileIndexCrawler.path(folder, name)
            guard let added = state.added[path] else {
                add(entry, named: name)
                return
            }
            if added.isDirectory != entry.isDirectory {
                changes.removals.append((path, added.isDirectory))
                add(entry, named: name)
            } else if !entry.isDirectory, added.prior == 2, added.mtime != entry.mtime {
                add(entry, named: name)
            }
        }

        private mutating func killIfAlive(_ row: Int) {
            if !state.isDead(row) { kill(row) }
        }

        /// A vanished folder also takes whatever the overlay added beneath it.
        private mutating func kill(_ row: Int) {
            changes.kills.append(row)
            guard snapshot.isDirectory(row) else { return }
            changes.removals.append((FileIndexCrawler.path(folder, snapshot.nameString(row)), true))
        }

        private mutating func removeAdded(_ name: String) {
            let path = FileIndexCrawler.path(folder, name)
            changes.removals.append((path, state.added[path]?.isDirectory ?? false))
        }

        private mutating func add(_ entry: FileIndexCrawler.Entry, named name: String) {
            let child = FileIndexCrawler.Child(entry, name: name, parent: folder, policy: policy)
            let path = FileIndexCrawler.path(folder, name)
            changes.additions.append((path, child))
            if child.isDirectory { newFolders.append((path, child.prior)) }
        }

        private mutating func walkNewFolders(using lister: FileIndexCrawler.Lister) {
            for (path, prior) in newFolders {
                changes.additions += lister.walk(path, prior: prior, policy: policy)
            }
            newFolders = []
        }
    }
}

private func parentPath(of path: String) -> String {
    guard let slash = path.lastIndex(of: "/") else { return path }
    return slash == path.startIndex ? "/" : String(path[..<slash])
}

private struct TopHits {
    struct Hit: Sendable {
        let score: Int
        let index: Int
    }

    let limit: Int
    private var hits: [Hit] = []
    private var floor = Int.min

    init(limit: Int) { self.limit = limit }

    mutating func insert(_ score: Int, _ index: Int) {
        guard score > floor else { return }
        hits.append(Hit(score: score, index: index))
        guard hits.count >= limit * 4 else { return }
        hits.sort { $0.score > $1.score }
        hits.removeSubrange(limit...)
        floor = hits[limit - 1].score
    }

    var best: [Hit] { Array(hits.sorted { $0.score > $1.score }.prefix(limit)) }
}

/// Unchecked: each chunk writes only its own 64-aligned range of names.
private final class NameScores: @unchecked Sendable {
    private let matched: UnsafeMutableBufferPointer<UInt64>
    private let scores: UnsafeMutableBufferPointer<Int32>

    init(count: Int) {
        matched = .allocate(capacity: (count + 63) / 64)
        matched.initialize(repeating: 0)
        scores = .allocate(capacity: max(count, 1))
    }

    deinit {
        matched.deallocate()
        scores.deallocate()
    }

    var isEmpty: Bool { !matched.contains { $0 != 0 } }

    func set(_ id: Int, _ score: Int) {
        scores[id] = Int32(clamping: score)
        matched[id >> 6] |= 1 << UInt64(id & 63)
    }

    func score(_ id: Int) -> Int? {
        matched[id >> 6] & (1 << UInt64(id & 63)) != 0 ? Int(scores[id]) : nil
    }
}

/// Unchecked: concurrent chunks write disjoint elements, and nothing reads until they finish.
private final class SharedBuffer<Element: BitwiseCopyable>: @unchecked Sendable {
    private let storage: UnsafeMutableBufferPointer<Element>

    init(repeating value: Element, count: Int) {
        storage = .allocate(capacity: max(count, 1))
        storage.initialize(repeating: value)
    }

    deinit {
        storage.deallocate()
    }

    subscript(index: Int) -> Element {
        get { storage[index] }
        set { storage[index] = newValue }
    }
}

private final class Gathered: Sendable {
    private let storage = Mutex<[TopHits.Hit]>([])

    func append(_ hits: [TopHits.Hit]) { storage.withLock { $0 += hits } }

    var hits: [TopHits.Hit] { storage.withLock { $0 } }
}

private struct TypeFilter {
    let filter: FileSearchFilter
    private var cache: [String: Bool] = [:]

    init(filter: FileSearchFilter) { self.filter = filter }

    mutating func accepts(name: UnsafeBufferPointer<UInt8>, isDirectory: Bool) -> Bool {
        guard filter != .all else { return true }
        if filter == .folders && !isDirectory { return false }
        var pathExtension = ""
        if let dot = name.lastIndex(of: 0x2E), dot > 0 {
            pathExtension = String(decoding: name[(dot + 1)...], as: UTF8.self).lowercased()
        }
        let key = isDirectory ? "/" + pathExtension : pathExtension
        if let known = cache[key] { return known }
        let type = FileSearchFilter.contentType(extension: pathExtension, isDirectory: isDirectory)
        let accepted = filter.accepts(contentType: type, isDirectory: isDirectory)
        cache[key] = accepted
        return accepted
    }
}
