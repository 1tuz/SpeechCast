import Foundation

struct LocalPort: Identifiable, Equatable, Sendable {
    let processID: Int32
    let processName: String
    let address: String
    let port: UInt16

    var id: String { "\(processID):\(address):\(port)" }

    var browserURL: URL? {
        let host = address == "*" || address == "0.0.0.0" || address == "::" ? "localhost" : address
        var components = URLComponents()
        components.scheme = "http"
        components.host = host.contains(":") ? "[\(host)]" : host
        components.port = Int(port)
        return components.url
    }
}

enum LocalPortsParser {
    static func parse(_ output: String) -> [LocalPort] {
        var processID: Int32?
        var processName: String?
        var rows: [LocalPort] = []
        var seen = Set<String>()
        for line in output.split(separator: "\n") {
            guard let field = line.first else { continue }
            let value = String(line.dropFirst())
            switch field {
            case "p":
                processID = Int32(value).flatMap { $0 > 0 ? $0 : nil }
                processName = nil
            case "c": processName = value
            case "n":
                guard let processID, let processName, !processName.isEmpty,
                    let separator = value.lastIndex(of: ":"),
                    let port = UInt16(value[value.index(after: separator)...]), port > 0
                else { continue }
                let address = String(value[..<separator]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                guard !address.isEmpty else { continue }
                let row = LocalPort(processID: processID, processName: processName, address: address, port: port)
                if seen.insert(row.id).inserted { rows.append(row) }
            default: break
            }
        }
        return rows.sorted { ($0.port, $0.processID, $0.address) < ($1.port, $1.processID, $1.address) }
    }
}
