import Foundation

enum LiveScope {
    static func allows(_ bundle: String, allowed: String, denied: String) -> Bool {
        func entries(_ text: String) -> Set<String> {
            Set(text.lowercased().split { $0 == "," || $0 == ";" || $0.isWhitespace }.map(String.init))
        }
        let allow = entries(allowed)
        let target = bundle.lowercased()
        return !target.isEmpty && !entries(denied).contains(target) && (allow.isEmpty || allow.contains(target))
    }

    static func sensitive(_ text: String) -> Bool {
        let pattern = #"(?i)(парол|секрет|токен|password|passphrase|bearer |api[ _-]?key|private key|secret|token|otp\b|\bsk-|\bghp_|\bAKIA|\b[\d -]{14,}\b|://[^\s]+@)"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }
}
