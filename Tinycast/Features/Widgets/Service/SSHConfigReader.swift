import Darwin
import Foundation

enum SSHConfigReader {
    static func hosts(config: URL, home: URL) -> [String] {
        var pending = [config]
        var visited = Set<String>()
        var seen = Set<String>()
        var hosts: [String] = []
        var totalBytes = 0
        while let file = pending.popLast(), visited.count < 128, totalBytes < 4_194_304 {
            guard !Task<Never, Never>.isCancelled else { break }
            let file = file.resolvingSymlinksInPath().standardizedFileURL
            guard visited.insert(file.path).inserted,
                let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                values.isRegularFile == true, let size = values.fileSize, size <= 1_048_576,
                totalBytes + size <= 4_194_304,
                let data = try? Data(contentsOf: file), data.count <= 1_048_576,
                totalBytes + data.count <= 4_194_304, let text = String(data: data, encoding: .utf8)
            else { continue }
            totalBytes += data.count
            for directive in SSHConfigParser.parse(text) {
                switch directive {
                case .hosts(let names):
                    for name in names where hosts.count < 1_000 {
                        if seen.insert(name.lowercased()).inserted { hosts.append(name) }
                    }
                case .includes(let patterns):
                    for pattern in patterns.reversed().prefix(128) {
                        guard pending.count < 128 else { break }
                        var expanded = pattern.replacingOccurrences(of: "%d", with: home.path)
                        if expanded == "~" { expanded = home.path }
                        if expanded.hasPrefix("~/") { expanded = home.path + expanded.dropFirst() }
                        if !expanded.hasPrefix("/") { expanded = home.appendingPathComponent(".ssh").path + "/" + expanded }
                        var matches = glob_t()
                        defer { globfree(&matches) }
                        guard glob(expanded, 0, nil, &matches) == 0, let paths = matches.gl_pathv else { continue }
                        for index in (0..<min(Int(matches.gl_pathc), 128)).reversed() {
                            guard pending.count < 128 else { break }
                            if let path = paths[index] { pending.append(URL(fileURLWithPath: String(cString: path))) }
                        }
                    }
                }
            }
        }
        return hosts
    }
}
