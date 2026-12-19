import Foundation

struct ACPTranscript: Equatable, Sendable, Codable {
    enum Item: Identifiable, Equatable, Sendable, Codable {
        case user(Message)
        case message(Message)
        case thought(Thought)
        case tool(ACPToolCall)
        case notice(ACPNotice)
        case status(String, Status)

        var id: String {
            switch self {
            case .user(let message): message.id
            case .message(let message): message.id
            case .thought(let thought): thought.id
            case .tool(let call): call.id
            case .notice(let notice): notice.id
            case .status(let id, _): id
            }
        }
    }

    struct Message: Equatable, Sendable, Codable {
        var id: String
        var blocks: [ACPContentBlock]
        var isStreaming: Bool

        var text: String {
            blocks.compactMap(\.text).joined()
        }
    }

    struct Thought: Equatable, Sendable, Codable {
        var id: String
        var text: String
        var isStreaming: Bool
    }

    enum Status: Equatable, Sendable, Codable {
        case stopReason(String)
        case failure(String)
        case cancelled
        case info(String)
    }

    private(set) var items: [Item] = []

    mutating func apply(_ event: ACPEvent) {
        switch event {
        case .userMessage(let id, let block):
            mergeMessage(block, id: id, kind: isUserItem, opens: { .user($0) })
        case .agentMessage(let id, let block):
            mergeMessage(block, id: id, kind: isAgentMessageItem, opens: { .message($0) })
        case .agentThought(let id, let block):
            guard let text = block.text else { return }
            mergeThought(text, id: id)
        case .toolCall(let call):
            if let index = toolIndex(of: call.id) {
                items[index] = .tool(call)
            } else {
                open(.tool(call))
            }
        case .toolCallUpdate(let id, let patch):
            guard let index = toolIndex(of: id), case .tool(var call) = items[index] else { return }
            call.apply(patch)
            items[index] = .tool(call)
        case .notice(let notice):
            open(.notice(notice))
        case .plan, .planUpdate, .planRemoved, .currentMode, .configOptions, .sessionInfo, .usage:
            break
        }
    }

    mutating func userDidSend(_ text: String) {
        userDidSend([.text(text)])
    }

    mutating func userDidSend(_ blocks: [ACPContentBlock]) {
        items.append(.user(Message(id: UUID().uuidString, blocks: blocks, isStreaming: false)))
    }

    mutating func note(_ status: Status) {
        open(.status(UUID().uuidString, status))
    }

    mutating func endTurn() {
        for index in items.indices where isStreaming(items[index]) {
            closeStreaming(at: index)
        }
    }

    var plainText: String {
        var lines: [String] = []
        for item in items {
            switch item {
            case .user(let message): lines.append("› " + message.text)
            case .message(let message): lines.append(message.text)
            case .thought, .tool, .notice, .status: continue
            }
        }
        return lines.joined(separator: "\n\n")
    }

    var lastMessage: Message? {
        for item in items.reversed() {
            if case .message(let message) = item { return message }
        }
        return nil
    }

    var runningToolCalls: [ACPToolCall] {
        items.compactMap {
            if case .tool(let call) = $0, call.status != .completed, call.status != .failed { return call }
            return nil
        }
    }

    var changedPaths: [String] {
        var paths: [String] = []
        for item in items {
            if case .tool(let call) = item {
                for path in call.changedPaths where !paths.contains(path) { paths.append(path) }
            }
        }
        return paths
    }

    func toolCall(withID id: String) -> ACPToolCall? {
        guard let index = toolIndex(of: id), case .tool(let call) = items[index] else { return nil }
        return call
    }

    /// A storage-bound copy: the item tail, tool text truncated, oversized media elided.
    func bounded(itemCount: Int, textLimit: Int, mediaLimit: Int) -> ACPTranscript {
        var copy = self
        if copy.items.count > itemCount { copy.items.removeFirst(copy.items.count - itemCount) }
        for index in copy.items.indices {
            copy.items[index] = bounded(copy.items[index], textLimit: textLimit, mediaLimit: mediaLimit)
        }
        return copy
    }

    private func bounded(_ item: Item, textLimit: Int, mediaLimit: Int) -> Item {
        switch item {
        case .user(var message):
            message.blocks = message.blocks.map { Self.bounded($0, mediaLimit: mediaLimit) }
            return .user(message)
        case .message(var message):
            message.blocks = message.blocks.map { Self.bounded($0, mediaLimit: mediaLimit) }
            return .message(message)
        case .thought, .notice, .status:
            return item
        case .tool(var call):
            call.terminalOutput = call.terminalOutput.map { String($0.prefix(textLimit)) }
            call.rawInput = call.rawInput.map { Self.bounded($0, textLimit: textLimit) }
            if case .string(let text) = call.rawOutput, text.utf8.count > textLimit {
                call.rawOutput = .string(String(text.prefix(textLimit)))
            }
            call.content = call.content.map {
                Self.bounded($0, textLimit: textLimit, mediaLimit: mediaLimit)
            }
            return .tool(call)
        }
    }

    /// The stored input keeps its JSON shape; only its long string leaves are capped.
    private static func bounded(_ value: JSONValue, textLimit: Int) -> JSONValue {
        switch value {
        case .string(let text):
            .string(capped(text, limit: textLimit))
        case .array(let items):
            .array(items.map { Self.bounded($0, textLimit: textLimit) })
        case .object(let object):
            .object(object.mapValues { Self.bounded($0, textLimit: textLimit) })
        case .null, .bool, .number:
            value
        }
    }

    private static func bounded(
        _ content: ACPToolCall.Content, textLimit: Int, mediaLimit: Int
    ) -> ACPToolCall.Content {
        switch content {
        case .content(let block):
            .content(Self.bounded(block, textLimit: textLimit, mediaLimit: mediaLimit))
        case .diff(let path, let oldText, let newText):
            .diff(path: path, oldText: oldText.map { String($0.prefix(textLimit)) },
                  newText: String(newText.prefix(textLimit)))
        case .terminal, .session:
            content
        }
    }

    private static func bounded(_ block: ACPContentBlock, mediaLimit: Int) -> ACPContentBlock {
        switch block {
        case .image(let data, let mimeType):
            data.utf8.count > mediaLimit ? .image(data: "", mimeType: mimeType) : block
        case .audio(let data, let mimeType):
            data.utf8.count > mediaLimit ? .audio(data: "", mimeType: mimeType) : block
        case .text, .resourceLink, .embeddedResource, .embeddedBlob:
            block
        }
    }

    private static func bounded(
        _ block: ACPContentBlock, textLimit: Int, mediaLimit: Int
    ) -> ACPContentBlock {
        switch block {
        case .text(let text):
            .text(capped(text, limit: textLimit))
        case .image(let data, let mimeType):
            data.utf8.count > mediaLimit ? .image(data: "", mimeType: mimeType) : block
        case .audio(let data, let mimeType):
            data.utf8.count > mediaLimit ? .audio(data: "", mimeType: mimeType) : block
        case .resourceLink:
            block
        case .embeddedResource(let uri, let mimeType, let text):
            .embeddedResource(uri: uri, mimeType: mimeType, text: capped(text, limit: textLimit))
        case .embeddedBlob(let uri, let mimeType, let blob):
            .embeddedBlob(uri: uri, mimeType: mimeType, blob: capped(blob, limit: textLimit))
        }
    }

    private static func capped(_ text: String, limit: Int) -> String {
        text.utf8.count > limit ? String(text.prefix(limit)) : text
    }

    /// Appends to the item with that id, or the streaming tail of the same kind.
    private mutating func mergeMessage(_ block: ACPContentBlock, id: String?,
                                       kind: (Item) -> Bool, opens make: (Message) -> Item) {
        let index: Int?
        if let id {
            index = items.lastIndex { kind($0) && messageID($0) == id }
        } else if let last = items.last, kind(last), isStreaming(last) {
            index = items.count - 1
        } else {
            index = nil
        }
        if let index {
            appendToMessage(block, at: index)
        } else {
            open(make(Message(id: id ?? UUID().uuidString, blocks: [block], isStreaming: true)))
        }
    }

    private mutating func mergeThought(_ text: String, id: String?) {
        var index: Int?
        if let id {
            index = items.lastIndex {
                if case .thought(let thought) = $0 { return thought.id == id } else { return false }
            }
        } else if let last = items.last, isThoughtItem(last), isStreaming(last) {
            index = items.count - 1
        }
        if let index {
            appendToThought(text, at: index)
        } else {
            open(.thought(Thought(id: id ?? UUID().uuidString, text: text, isStreaming: true)))
        }
    }

    private func isUserItem(_ item: Item) -> Bool {
        if case .user = item { return true } else { return false }
    }

    private func isAgentMessageItem(_ item: Item) -> Bool {
        if case .message = item { return true } else { return false }
    }

    private func isThoughtItem(_ item: Item) -> Bool {
        if case .thought = item { return true } else { return false }
    }

    private func messageID(_ item: Item) -> String? {
        switch item {
        case .user(let message), .message(let message): message.id
        case .thought, .tool, .notice, .status: nil
        }
    }

    private func isStreaming(_ item: Item) -> Bool {
        switch item {
        case .user(let message): message.isStreaming
        case .message(let message): message.isStreaming
        case .thought(let thought): thought.isStreaming
        case .tool, .notice, .status: false
        }
    }

    private mutating func appendToMessage(_ block: ACPContentBlock, at index: Int) {
        switch items[index] {
        case .user(var message):
            message.blocks.append(block)
            items[index] = .user(message)
        case .message(var message):
            message.blocks.append(block)
            items[index] = .message(message)
        case .thought, .tool, .notice, .status:
            break
        }
    }

    private mutating func appendToThought(_ text: String, at index: Int) {
        guard case .thought(var thought) = items[index] else { return }
        thought.text += text
        items[index] = .thought(thought)
    }

    private mutating func open(_ item: Item) {
        if let last = items.indices.last, isStreaming(items[last]) {
            closeStreaming(at: last)
        }
        items.append(item)
    }

    private mutating func closeStreaming(at index: Int) {
        switch items[index] {
        case .user(var message):
            message.isStreaming = false
            items[index] = .user(message)
        case .message(var message):
            message.isStreaming = false
            items[index] = .message(message)
        case .thought(var thought):
            thought.isStreaming = false
            items[index] = .thought(thought)
        case .tool, .notice, .status:
            break
        }
    }

    private func toolIndex(of id: String) -> Int? {
        items.lastIndex { if case .tool(let call) = $0 { return call.id == id } else { return false } }
    }
}
