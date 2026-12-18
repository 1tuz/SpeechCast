import Foundation

@main
struct ACPTransportTests {
    @MainActor static func main() async throws {
        let server = #"""
        import json, sys
        for line in sys.stdin:
            msg = json.loads(line)
            method = msg.get('method')
            if method == 'initialize':
                print(json.dumps({'jsonrpc':'2.0','method':'session/update','params':{'text':'hello'}}), flush=True)
                permission = {'jsonrpc':'2.0','id':'permission-1','method':'session/request_permission'}
                permission['params'] = {'tool':'shell'}
                print(json.dumps(permission), flush=True)
                print(json.dumps({'jsonrpc':'2.0','id':msg['id'],'result':{'ok':True}}), flush=True)
            elif msg.get('id') == 'permission-1':
                print(json.dumps({'jsonrpc':'2.0','method':'permission/received','params':msg.get('result')}), flush=True)
            elif method == 'quit':
                sys.exit(7)
            elif method == 'wait':
                pass
            elif method == 'session/cancel':
                with open(sys.argv[1], 'w') as f:
                    f.write('cancelled')
        """#
        let transport = ACPTransport()
        var updates: [String] = []
        var exited = false
        transport.onNotification = { method, _ in updates.append(method) }
        transport.onRequest = { id, method, params in
            precondition(id == .string("permission-1") && method == "session/request_permission")
            precondition(params.objectValue?["tool"] == .string("shell"))
            do { try transport.respond(id: id, result: ["allow": true]) } catch { preconditionFailure("Response failed") }
        }
        transport.onExit = { _ in exited = true }
        let marker = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/review/acp-cancel-marker")
        try? FileManager.default.removeItem(at: marker)
        defer { try? FileManager.default.removeItem(at: marker) }
        try transport.start(
            executable: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: ["-u", "-c", server, marker.path], directory: marker.deletingLastPathComponent())
        let result = try await transport.request("initialize", [:])
        precondition(result.objectValue?["ok"] == .bool(true))
        for _ in 0..<100 where !updates.contains("permission/received") {
            try await Task.sleep(for: .milliseconds(10))
        }
        precondition(updates.contains("session/update") && updates.contains("permission/received"))
        let waiting = Task { try await transport.request("wait", [:]) }
        try await Task.sleep(for: .milliseconds(50))
        waiting.cancel()
        do { _ = try await waiting.value; preconditionFailure("Cancellation was ignored") } catch is CancellationError {}
        let pending = Task { try await transport.request("wait", [:]) }
        try await Task.sleep(for: .milliseconds(50))
        try transport.notify("quit", [:])
        do { _ = try await pending.value; preconditionFailure("Exit was ignored") } catch is ACPTransport.TransportError {}
        for _ in 0..<100 where !exited { try await Task.sleep(for: .milliseconds(10)) }
        precondition(exited)
        transport.close()

        let closing = ACPTransport()
        try closing.start(
            executable: URL(fileURLWithPath: "/usr/bin/python3"),
            arguments: ["-u", "-c", server, marker.path], directory: marker.deletingLastPathComponent())
        let prompt = Task { try await closing.request("session/prompt", [:]) }
        try await Task.sleep(for: .milliseconds(50))
        prompt.cancel()
        do { _ = try await prompt.value; preconditionFailure("Cancellation was ignored") } catch is CancellationError {}
        try closing.notify("session/cancel", ["sessionId": "test"])
        closing.close()
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: marker.path) {
            try await Task.sleep(for: .milliseconds(10))
        }
        precondition(FileManager.default.fileExists(atPath: marker.path))

        if ProcessInfo.processInfo.environment["ACP_TEST_TIMEOUT"] == "1" {
            let timing = ACPTransport()
            try timing.start(
                executable: URL(fileURLWithPath: "/usr/bin/python3"),
                arguments: ["-u", "-c", server, marker.path], directory: marker.deletingLastPathComponent())
            do {
                _ = try await timing.request("session/new", [:])
                preconditionFailure("Timeout was ignored")
            } catch ACPTransport.TransportError.timedOut {}
            timing.close()
        }
    }
}
