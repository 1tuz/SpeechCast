import Foundation

/// An agent reply reduced to what a voice can read: markup dropped, bounded to one breath.
enum LiveSpeechText {
    static let limit = 500

    static func speech(_ text: String) -> String? {
        let omitted = String(localized: "Code omitted.")
        let plain = text
            .replacingOccurrences(of: #"```[\s\S]*?```"#, with: " \(omitted) ", options: .regularExpression)
            .replacingOccurrences(of: #"`([^`]*)`"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(\*\*|__)(.*?)\1"#, with: "$2", options: .regularExpression)
            .replacingOccurrences(of: #"(\*|_)([^*_\n]+?)\1"#, with: "$2", options: .regularExpression)
        let lines = plain.components(separatedBy: "\n").map {
            $0.replacingOccurrences(of: #"^\s*(?:#{1,6}|[-*+]|\d+\.)\s+"#, with: "", options: .regularExpression)
        }
        let line = lines.joined(separator: " ").split { $0.isWhitespace }.joined(separator: " ")
        guard !line.isEmpty else { return nil }
        guard line.count > limit else { return line }
        let head = line.prefix(limit)
        let sentenceEnd: Set<Character> = [".", "!", "?", "…"]
        if let end = head.lastIndex(where: { sentenceEnd.contains($0) }),
           head.distance(from: head.startIndex, to: end) >= limit / 2 {
            return String(head[...end])
        }
        if let space = head.lastIndex(of: " ") { return String(head[..<space]) }
        return String(head)
    }
}
