import Darwin
import Foundation
import Synchronization

private final class ACPWriter: Sendable {
    private let queue = DispatchQueue(label: "tinycast.acp.writer")
    private struct State {
        var deadline: Double?
        var queued = 0
    }
    private let state = Mutex(State())
    private let handle: FileHandle
    private let limit = 8 * 1_048_576
    private let onError: @Sendable () -> Void

    init(_ handle: FileHandle, onError: @escaping @Sendable () -> Void) {
        self.handle = handle
        self.onError = onError
        let fd = handle.fileDescriptor
        _ = fcntl(fd, F_SETNOSIGPIPE, 1)
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
    }

    func send(_ data: Data) throws {
        let accepted = state.withLock { state in
            guard state.deadline == nil, data.count <= limit - state.queued else { return false }
            state.queued += data.count
            return true
        }
        guard accepted else { throw ACPTransport.TransportError.writeFailed }
        queue.async { [self] in
            defer { state.withLock { $0.queued -= data.count } }
            var offset = 0
            while offset < data.count {
                if state.withLock({ $0.deadline.map { ProcessInfo.processInfo.systemUptime >= $0 } ?? false }) {
                    return
                }
                let written = data.withUnsafeBytes { bytes in
                    Darwin.write(handle.fileDescriptor, bytes.baseAddress!.advanced(by: offset), data.count - offset)
                }
                if written > 0 { offset += written; continue }
                if written < 0 && (errno == EAGAIN || errno == EINTR) {
                    var descriptor = pollfd(fd: handle.fileDescriptor, events: Int16(POLLOUT), revents: 0)
                    _ = poll(&descriptor, 1, 100)
                    continue
                }
                onError()
                return
            }
        }
    }

    func close() {
        state.withLock { $0.deadline = ProcessInfo.processInfo.systemUptime + 0.5 }
        queue.async { [handle] in try? handle.close() }
    }
}

@MainActor
final class ACPTransport {
    enum TransportError: LocalizedError {
        case notRunning, alreadyStarted, writeFailed, invalidMessage, timedOut, exited(String)
        case remote(code: Int, message: String)
        var errorDescription: String? {
            switch self {
            case .notRunning: String(localized: "ACP process is not running.")
            case .alreadyStarted: String(localized: "ACP process has already started.")
            case .writeFailed: String(localized: "ACP process input is unavailable or full.")
            case .invalidMessage: String(localized: "ACP process sent an invalid message.")
            case .timedOut: String(localized: "ACP process did not respond in time.")
            case .exited(let message), .remote(_, let message): message
            }
        }
    }

    var onNotification: ((String, JSONValue) -> Void)?
    var onRequest: ((JSONValue, String, JSONValue) -> Void)?
    var onExit: ((String) -> Void)?
    /// True once the process is really gone, including after a client-initiated `close()`.
    private(set) var hasExited = false
    private var process: Process?
    private var writer: ACPWriter?
    private var started = false
    private var generation = UUID()
    private var nextID = 0
    private struct Pending {
        let continuation: CheckedContinuation<JSONValue, Error>
        let timeout: Task<Void, Never>?
    }
    private var pending: [Int: Pending] = [:]
    nonisolated private static let limit = 8 * 1_048_576

    init() {}

    func start(executable: URL, arguments: [String], directory: URL) throws {
        guard !started else { throw TransportError.alreadyStarted }
        let process = Process()
        let input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = ExecutableLocator.environment(running: executable)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        let id = generation
        let group = DispatchGroup()
        let stderr = ACPStderr()
        group.enter()
        group.enter()
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            let report: @Sendable () -> Void = { [weak self] in
                // The stderr drain has finished when the group fires, so the detail is read here.
                let detail = stderr.text
                Task { @MainActor in
                    self?.hasExited = true
                    let message = detail.isEmpty
                        ? String(localized: "ACP process exited with status \(status).") : detail
                    self?.fail(.exited(message), generation: id)
                }
            }
            group.notify(queue: .main, execute: report)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: report)
        }
        try process.run()
        started = true
        self.process = process
        let writer = ACPWriter(input.fileHandleForWriting) { [weak self] in
            DispatchQueue.main.async { self?.fail(.writeFailed, generation: id) }
        }
        self.writer = writer
        DispatchQueue.global(qos: .utility).async { [weak self] in
            defer { group.leave() }
            let handle = output.fileHandleForReading
            var buffer = Data()
            while true {
                let data = handle.availableData
                if data.isEmpty { break }
                buffer.append(data)
                while let newline = buffer.firstIndex(of: 10) {
                    let line = Data(buffer[..<newline])
                    buffer.removeSubrange(...newline)
                    if line.count > Self.limit {
                        DispatchQueue.main.async { self?.fail(.invalidMessage, generation: id) }
                        return
                    }
                    if !line.isEmpty {
                        let delivered = DispatchSemaphore(value: 0)
                        DispatchQueue.main.async {
                            self?.receive(line, generation: id)
                            delivered.signal()
                        }
                        delivered.wait()
                    }
                }
                if buffer.count > Self.limit {
                    DispatchQueue.main.async { self?.fail(.invalidMessage, generation: id) }
                    return
                }
            }
        }
        DispatchQueue.global(qos: .utility).async {
            defer { group.leave() }
            while true {
                let data = errors.fileHandleForReading.availableData
                if data.isEmpty { break }
                stderr.append(data)
            }
        }
    }

    func request(_ method: String, _ params: [String: Any]) async throws -> JSONValue {
        try Task.checkCancellation()
        guard writer != nil else { throw TransportError.notRunning }
        nextID += 1
        let id = nextID
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let timeout: Task<Void, Never>?
                if ["initialize", "session/new", "session/resume", "session/load", "session/options",
                    "auth/status", "session/set_title"].contains(method) {
                    timeout = Task { [weak self] in
                        do { try await Task.sleep(for: .seconds(45)) } catch { return }
                        self?.finish(id, .failure(TransportError.timedOut))
                    }
                } else {
                    timeout = nil
                }
                pending[id] = Pending(continuation: continuation, timeout: timeout)
                do {
                    try send(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
                } catch {
                    finish(id, .failure(error))
                }
            }
        } onCancel: { [weak self] in
            Task { @MainActor in self?.finish(id, .failure(CancellationError())) }
        }
    }

    func notify(_ method: String, _ params: [String: Any]) throws {
        try send(["jsonrpc": "2.0", "method": method, "params": params])
    }

    func respond(id: JSONValue, result: [String: Any]?) throws {
        var message: [String: Any] = ["jsonrpc": "2.0", "id": id.jsonObject]
        if let result {
            message["result"] = result
        } else {
            message["error"] = ["code": -32601, "message": String(localized: "Method not found")]
        }
        try send(message)
    }

    func close() { stop(TransportError.notRunning) }

    private func send(_ message: [String: Any]) throws {
        guard let writer else { throw TransportError.notRunning }
        var data = try JSONSerialization.data(withJSONObject: message)
        guard data.count < Self.limit else { throw TransportError.writeFailed }
        data.append(10)
        try writer.send(data)
    }

    private func receive(_ data: Data, generation: UUID) {
        guard self.generation == generation else { return }
        guard let value = JSONValue(data: data)?.objectValue else { fail(.invalidMessage, generation: generation); return }
        if let method = value["method"]?.stringValue {
            let params = value["params"] ?? .null
            if let id = value["id"] {
                if let onRequest { onRequest(id, method, params) } else { try? respond(id: id, result: nil) }
            } else { onNotification?(method, params) }
        } else if case .number(let rawID) = value["id"], rawID.isFinite,
                  rawID >= 1, rawID < Double(Int.max), rawID.rounded(.towardZero) == rawID {
            let id = Int(rawID)
            if let result = value["result"] { finish(id, .success(result)) } else if let error = value["error"] {
                let code = error.objectValue?["code"]?.intValue ?? 0
                let message = error.objectValue?["message"]?.stringValue ?? String(localized: "ACP request failed.")
                finish(id, .failure(TransportError.remote(code: code, message: message)))
            }
        }
    }

    private func finish(_ id: Int, _ result: Result<JSONValue, Error>) {
        guard let request = pending.removeValue(forKey: id) else { return }
        request.timeout?.cancel()
        request.continuation.resume(with: result)
    }

    private func fail(_ error: TransportError, generation: UUID) {
        guard self.generation == generation, process != nil else { return }
        let message = error.localizedDescription
        stop(error)
        onExit?(message)
    }

    private func stop(_ error: Error) {
        generation = UUID()
        let process = self.process
        process?.terminationHandler = nil
        self.process = nil
        writer?.close()
        writer = nil
        let requests = pending
        pending.removeAll()
        for request in requests.values {
            request.timeout?.cancel()
            request.continuation.resume(throwing: error)
        }
        if let process {
            // The detached handler keeps `hasExited` honest for a close this client initiated.
            process.terminationHandler = { [weak self] _ in
                Task { @MainActor in self?.hasExited = true }
            }
            Task.detached {
                try? await Task.sleep(for: .seconds(1))
                if process.isRunning { process.terminate() }
                try? await Task.sleep(for: .seconds(1))
                if process.isRunning { _ = kill(process.processIdentifier, SIGKILL) }
            }
        }
    }
}

private final class ACPStderr: Sendable {
    private let data = Mutex(Data())

    func append(_ chunk: Data) {
        data.withLock { data in
            data.append(chunk)
            if data.count > 8192 { data.removeFirst(data.count - 8192) }
        }
    }

    var text: String {
        data.withLock { (String(data: $0, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}
