import Foundation
import JavaScriptCore

struct WidgetFailure: Error {
    var message: String
}

enum WidgetScriptRunner {
    /// User scripts return a schema-1 object. No file, network or `require` bridge.
    /// ponytail: a script that loops forever blocks only its own detached task; there is no JS interrupt. Upgrade path is a separate process with a wall-clock kill.
    static func evaluate(source: String) -> Result<JSONWidgetDocument, WidgetFailure> {
        if source.utf8.count > 16_000 {
            return .failure(WidgetFailure(message: String(localized: "Widget script is over 16 KB.")))
        }
        let banned = ["require(", "import ", "fetch(", "XMLHttpRequest", "eval(", "Function("]
        if banned.contains(where: { source.contains($0) }) {
            return .failure(WidgetFailure(
                message: String(localized: "Widget scripts cannot import, fetch, or eval. Return a JSON object.")))
        }
        let context = JSContext()
        context?.exceptionHandler = { context, _ in
            context?.exception = nil
        }
        let script = "(function(){\n\(source)\n})()"
        guard let context, let result = context.evaluateScript(script), !result.isUndefined, !result.isNull
        else {
            return .failure(WidgetFailure(message: String(localized: "Widget script did not return an object.")))
        }
        guard let object = result.toObject(), JSONSerialization.isValidJSONObject(object),
            let data = try? JSONSerialization.data(withJSONObject: object),
            let document = try? JSONDecoder().decode(JSONWidgetDocument.self, from: data)
        else {
            return .failure(WidgetFailure(
                message: String(localized: "Widget script must return schemaVersion, template and title.")))
        }
        if let reason = document.unsupportedReason { return .failure(WidgetFailure(message: reason)) }
        return .success(document)
    }

    static func loadJSON(at url: URL) -> Result<JSONWidgetDocument, WidgetFailure> {
        guard let data = try? Data(contentsOf: url),
            let document = try? JSONDecoder().decode(JSONWidgetDocument.self, from: data)
        else {
            return .failure(WidgetFailure(message: String(localized: "Widget file is not schema 1 JSON.")))
        }
        if let reason = document.unsupportedReason { return .failure(WidgetFailure(message: reason)) }
        return .success(document)
    }
}
