import Darwin
import Foundation

enum ProjectCleanerScanner {
    static func trash(_ candidates: [ProjectCleanerCandidate]) -> Set<String> {
        var moved = Set<String>()
        for candidate in candidates {
            guard !Task<Never, Never>.isCancelled, canTrash(candidate) else { continue }
            do {
                try FileManager.default.trashItem(at: candidate.url, resultingItemURL: nil)
                moved.insert(candidate.id)
            } catch { continue }
        }
        return moved
    }

    static func scan(paths: [String], derivedDataRoot: URL? = nil) -> [ProjectCleanerCandidate] {
        var candidates: [ProjectCleanerCandidate] = []
        var seen = Set<String>()
        var roots: [URL] = []
        let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath()
        for path in paths {
            guard !Task<Never, Never>.isCancelled else { break }
            let root = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
                .resolvingSymlinksInPath().standardizedFileURL
            guard root.path != "/", root != home, seen.insert(root.path).inserted,
                FileManager.default.fileExists(atPath: root.appendingPathComponent(".git").path),
                let rootInfo = metadata(root), isDirectory(rootInfo)
            else { continue }
            roots.append(root)
            guard let entries = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: nil, options: [.skipsPackageDescendants])
            else { continue }
            for case let url as URL in entries {
                guard !Task<Never, Never>.isCancelled else { break }
                guard let info = metadata(url), isDirectory(info), info.st_dev == rootInfo.st_dev else {
                    entries.skipDescendants()
                    continue
                }
                let name = url.lastPathComponent
                if ["node_modules", "DerivedData", ".build", ".next", "dist", "target", "build", ".gradle"]
                    .contains(name)
                {
                    let siblings = Set((try? FileManager.default.contentsOfDirectory(
                        atPath: url.deletingLastPathComponent().path)) ?? [])
                    if ProjectCleanerPolicy.isArtifact(name, siblingNames: siblings) {
                        entries.skipDescendants()
                        let size = allocatedSize(url, device: info.st_dev)
                        candidates.append(ProjectCleanerCandidate(
                            url: url, root: root, boundary: root, workspace: nil,
                            bytes: size.bytes, sizeIsComplete: size.complete,
                            device: UInt64(info.st_dev), inode: info.st_ino))
                        continue
                    }
                }
                if name.hasPrefix(".") { entries.skipDescendants() }
            }
        }
        let derived = (derivedDataRoot ?? home.appendingPathComponent("Library/Developer/Xcode/DerivedData"))
            .resolvingSymlinksInPath().standardizedFileURL
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: derived, includingPropertiesForKeys: nil)) ?? []
        for url in entries {
            guard !Task<Never, Never>.isCancelled else { break }
            guard let info = metadata(url), isDirectory(info),
                let workspace = workspace(of: url),
                let root = roots.first(where: { workspace.path.hasPrefix($0.path + "/") })
            else { continue }
            let size = allocatedSize(url, device: info.st_dev)
            candidates.append(ProjectCleanerCandidate(
                url: url, root: root, boundary: derived, workspace: workspace,
                bytes: size.bytes, sizeIsComplete: size.complete,
                device: UInt64(info.st_dev), inode: info.st_ino))
        }
        var unique = Set<String>()
        return candidates.filter { unique.insert($0.id).inserted }.sorted { $0.bytes > $1.bytes }
    }

    static func canTrash(_ candidate: ProjectCleanerCandidate) -> Bool {
        let root = candidate.root.resolvingSymlinksInPath().standardizedFileURL
        let resolved = candidate.url.resolvingSymlinksInPath().standardizedFileURL
        let boundary = candidate.boundary.resolvingSymlinksInPath().standardizedFileURL
        guard resolved.path.hasPrefix(boundary.path + "/"), let info = metadata(candidate.url),
            isDirectory(info), UInt64(info.st_dev) == candidate.device, info.st_ino == candidate.inode
        else { return false }
        if let workspace = candidate.workspace {
            guard workspace.path.hasPrefix(root.path + "/"), self.workspace(of: candidate.url) == workspace
            else { return false }
        } else if boundary != root { return false }
        return true
    }

    private static func workspace(of derivedData: URL) -> URL? {
        let info = derivedData.appendingPathComponent("info.plist")
        guard let attributes = metadata(info), attributes.st_mode & S_IFMT == S_IFREG,
            attributes.st_size >= 0, attributes.st_size <= 65_536,
            let data = try? Data(contentsOf: info), data.count <= 65_536,
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
            let path = (plist as? [String: Any])?["WorkspacePath"] as? String,
            path.hasPrefix("/")
        else { return nil }
        let workspace = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
        guard ["xcodeproj", "xcworkspace"].contains(workspace.pathExtension) else { return nil }
        return workspace
    }

    private static func metadata(_ url: URL) -> stat? {
        var info = stat()
        return lstat(url.path, &info) == 0 ? info : nil
    }

    private static func isDirectory(_ info: stat) -> Bool { info.st_mode & S_IFMT == S_IFDIR }

    private static func allocatedSize(_ root: URL, device: dev_t) -> (bytes: Int64, complete: Bool) {
        var complete = true
        guard let entries = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: nil, errorHandler: { _, _ in
                complete = false
                return true
            }) else {
            return (0, false)
        }
        var bytes: Int64 = 0
        var count = 0
        for case let url as URL in entries {
            guard !Task<Never, Never>.isCancelled, count < 200_000 else { return (bytes, false) }
            count += 1
            guard let info = metadata(url) else {
                complete = false
                entries.skipDescendants()
                continue
            }
            guard info.st_dev == device else {
                entries.skipDescendants()
                continue
            }
            bytes += max(0, Int64(info.st_blocks)) * 512
        }
        return (bytes, complete)
    }
}
