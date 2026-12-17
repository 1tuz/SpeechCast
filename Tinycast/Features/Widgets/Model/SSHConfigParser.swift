import Foundation

enum SSHConfigDirective: Equatable, Sendable {
    case hosts([String])
    case includes([String])
}

enum SSHConfigParser {
    static func parse(_ text: String) -> [SSHConfigDirective] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            var words = tokenize(String(line))
            guard !words.isEmpty else { return nil }
            let first = words.removeFirst().split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = first[0].lowercased()
            if first.count == 2, !first[1].isEmpty { words.insert(String(first[1]), at: 0) }
            if words.first == "=" { words.removeFirst() }
            switch key {
            case "host":
                let hosts = words.filter { value in
                    !value.isEmpty && !value.hasPrefix("-") && value.utf8.count <= 253 &&
                        value.unicodeScalars.allSatisfy {
                            $0.isASCII && (CharacterSet.alphanumerics.contains($0) || ".-_".unicodeScalars.contains($0))
                        }
                }
                return hosts.isEmpty ? nil : .hosts(hosts)
            case "include": return words.isEmpty ? nil : .includes(words)
            default: return nil
            }
        }
    }

    private static func tokenize(_ line: String) -> [String] {
        var result: [String] = []
        var word = ""
        var quote: Character?
        var escaped = false
        for character in line {
            if escaped { word.append(character); escaped = false; continue }
            if character == "\\" { escaped = true; continue }
            if let activeQuote = quote {
                if character == activeQuote { quote = nil } else { word.append(character) }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "#" {
                break
            } else if character.isWhitespace {
                if !word.isEmpty { result.append(word); word = "" }
            } else {
                word.append(character)
            }
        }
        guard quote == nil, !escaped else { return [] }
        if !word.isEmpty { result.append(word) }
        return result
    }
}
