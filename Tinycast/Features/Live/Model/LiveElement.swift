import Foundation

struct LiveElement: Equatable, Sendable {
    let number: Int
    let role: String
    let label: String

    static func parse(_ raw: String) -> [Self] {
        raw.split(separator: "\n").prefix(500).compactMap { row in
            let pieces = row.split(separator: "\"", maxSplits: 2, omittingEmptySubsequences: false)
            let flags = pieces.last?.lowercased() ?? ""
            guard pieces.count == 3, pieces[0].first == "#",
                  !flags.contains("(disabled)"), !flags.contains("(secure)"),
                  pieces[2].contains(" @") else { return nil }
            let prefix = pieces[0].dropFirst().split(separator: " ")
            guard prefix.count == 2, let id = Int(prefix[0]), id > 0 else { return nil }
            let role = String(prefix[1])
            let name = String(pieces[1])
            guard !name.isEmpty, name.count <= 80, !name.contains("@"), !name.contains("://"),
                  !LiveScope.sensitive(name), !role.lowercased().contains("secure") else { return nil }
            return Self(number: id, role: role, label: name)
        }
    }
}
