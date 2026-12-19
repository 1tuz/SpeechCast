import Foundation

enum LiveIntent: Equatable, Sendable {
    case stop, pause, resume, recap, undo, inspect, handoff
    case create(String), append(String), guide(String), press(String), type(String, String)
    case question(String)

    static func parse(_ raw: String) -> Self {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = input.lowercased().trimmingCharacters(in: .punctuationCharacters)
        switch key {
        case "стоп", "остановись", "дальше я сам", "дальше я сама", "стоп лайв", "stop", "stop live": return .stop
        case "подожди", "погоди", "пауза", "pause", "wait": return .pause
        case "продолжай", "продолжи", "продолжить", "resume", "continue": return .resume
        case "покажи что сделал", "покажи, что ты уже сделал", "покажи что ты уже сделал", "recap": return .recap
        case "отмени последнее действие", "вернись на предыдущий шаг", "отмени", "undo": return .undo
        case "что на экране", "посмотри на экран", "inspect", "what's on screen": return .inspect
        case "передай агенту", "draft in agents": return .handoff
        default: break
        }
        let text = input.trimmingCharacters(in: CharacterSet(charactersIn: ".!? —–"))
        let lower = text.lowercased()
        func after(_ phrase: String) -> String {
            guard let part = text.range(of: phrase, options: .caseInsensitive) else { return "" }
            return String(text[part.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " ,:\"«»—–.!"))
        }
        if lower.hasPrefix("создай документ") || lower.hasPrefix("создай новый документ")
            || lower.hasPrefix("create document") {
            return .create(after(lower.hasPrefix("create") ? "with text" : "с текстом"))
        }
        for word in ["добавь текст", "добавь строку", "append text", "append "] where lower.hasPrefix(word) {
            return .append(after(word))
        }
        for word in ["покажи где ", "покажи, где ", "подсвети ", "guide ", "show me "] where lower.hasPrefix(word) {
            return .guide(after(word))
        }
        for word in ["нажми ", "press "] where lower.hasPrefix(word) { return .press(after(word)) }
        for word in ["введи ", "type "] where lower.hasPrefix(word) {
            let value = after(word)
            if let range = value.range(of: word == "type " ? " into " : " в поле ", options: .caseInsensitive) {
                return .type(String(value[..<range.lowerBound]), String(value[range.upperBound...]))
            }
        }
        return .question(input)
    }

    static func steps(_ text: String) -> [Self] {
        let separator = #"(?i)\s*[,.;]?\s+(?:затем|а потом|потом|and then|then)\s+"#
        return text.replacingOccurrences(of: separator, with: "\n", options: .regularExpression)
            .split(separator: "\n").prefix(8).map { parse(String($0)) }
    }
}
