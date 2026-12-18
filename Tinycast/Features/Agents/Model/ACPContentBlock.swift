import Foundation

/// One ACP content block; unknown block types parse as nil so a sender's extension is never guessed at.
enum ACPContentBlock: Equatable, Sendable, Codable {
    case text(String)
    case image(data: String, mimeType: String)
    case audio(data: String, mimeType: String)
    case resourceLink(ResourceLink)
    case embeddedResource(uri: String, mimeType: String?, text: String)
    case embeddedBlob(uri: String, mimeType: String?, blob: String)

    struct ResourceLink: Equatable, Sendable, Codable {
        let uri: String
        let name: String
        let title: String?
        let description: String?
        let mimeType: String?
    }

    init?(_ json: JSONValue) {
        guard let object = json.objectValue else { return nil }
        switch object["type"]?.stringValue {
        case "text":
            guard let text = object["text"]?.stringValue else { return nil }
            self = .text(text)
        case "image":
            guard let data = object["data"]?.stringValue,
                  let mimeType = object["mimeType"]?.stringValue else { return nil }
            self = .image(data: data, mimeType: mimeType)
        case "audio":
            guard let data = object["data"]?.stringValue,
                  let mimeType = object["mimeType"]?.stringValue else { return nil }
            self = .audio(data: data, mimeType: mimeType)
        case "resource_link":
            guard let uri = nonempty(object["uri"]?.stringValue),
                  let name = nonempty(object["name"]?.stringValue) else { return nil }
            self = .resourceLink(ResourceLink(uri: uri, name: name, title: object["title"]?.stringValue,
                                              description: object["description"]?.stringValue,
                                              mimeType: object["mimeType"]?.stringValue))
        case "resource":
            guard let resource = object["resource"]?.objectValue,
                  let uri = nonempty(resource["uri"]?.stringValue) else { return nil }
            let mimeType = resource["mimeType"]?.stringValue
            if let text = resource["text"]?.stringValue {
                self = .embeddedResource(uri: uri, mimeType: mimeType, text: text)
            } else if let blob = resource["blob"]?.stringValue {
                self = .embeddedBlob(uri: uri, mimeType: mimeType, blob: blob)
            } else {
                return nil
            }
        default:
            return nil
        }
    }

    var text: String? {
        guard case .text(let value) = self else { return nil }
        return value
    }
}
