import Foundation

@main
struct AgentHarnessProbeTests {
    @MainActor
    static func main() async throws {
        if CommandLine.arguments.contains("--acp") {
            FakeACPAgent.runIfRequested()
            return
        }
        try await handshake()
        try await refusesSessions()
        try await deadProcess()
        try await cancellation()
        print("Agent harness probe: passed")
    }

    @MainActor
    static func handshake() async throws {
        let folder = makeRoot("probe-handshake")
        defer { try? FileManager.default.removeItem(at: folder) }
        setenv("FAKE_ACP_SCRIPT", "probe", 1)
        let began = Date()
        let report = await AgentHarnessProbe.inspect(harnessID: "probe", executable: executable,
                                                     arguments: ["--acp"], folder: folder)
        // A healthy probe ends on the exit fact, not on a timer.
        try expect(Date().timeIntervalSince(began) < 3, "the healthy probe took \(Date().timeIntervalSince(began))s")
        try expect(report.failure == nil && report.isReachable, "failure: \(report.failure ?? "nil")")
        try expect(report.harnessID == "probe" && report.executable == executable.path)
        // The report is produced only after the fixture process is really gone.
        try expect(FileManager.default.fileExists(atPath: folder.appending(path: "fixture-exited").path))
        try expect(report.agent?.name == "fixture" && report.agent?.title == "Fixture")
        try expect(report.capabilities?.authStatus == true)
        try expect(report.capabilities?.sessionOptions == true)
        try expect(report.capabilities?.sessionResume == true)
        try expect(report.capabilities?.loadSession == false)
        try expect(report.auth?.state == .authenticated)
        try expect(report.auth?.accounts.first?.label == "Probe account")
        try expect(report.options?.mode?.id == "agent")
        try expect(report.options?.model?.currentValue == "p1")
    }

    @MainActor
    static func refusesSessions() async throws {
        let folder = makeRoot("probe-refuses")
        defer { try? FileManager.default.removeItem(at: folder) }
        setenv("FAKE_ACP_SCRIPT", "probe", 1)
        let began = Date()
        let report = await AgentHarnessProbe.inspect(harnessID: "probe", executable: executable,
                                                     arguments: ["--acp"], folder: folder)
        try expect(Date().timeIntervalSince(began) < 3, "the second probe took \(Date().timeIntervalSince(began))s")
        try expect(report.isReachable)
        try expect(!FileManager.default.fileExists(atPath: folder.appending(path: "probe-forbidden").path))
    }

    @MainActor
    static func deadProcess() async throws {
        let folder = makeRoot("probe-dead")
        defer { try? FileManager.default.removeItem(at: folder) }
        let report = await AgentHarnessProbe.inspect(harnessID: "probe",
                                                     executable: URL(fileURLWithPath: "/bin/sh"),
                                                     arguments: ["-c", "read -r request; echo probe-boom >&2; exit 1"],
                                                     folder: folder)
        try expect(!report.isReachable && report.capabilities == nil)
        let expected = String(localized: "ACP process exited with status \(Int32(1)).")
        try expect(report.failure == expected, "failure: \(report.failure ?? "nil")")
    }

    /// A cancelled probe closes its harness at once, not at the exit-wait cap with it alive.
    @MainActor
    static func cancellation() async throws {
        let folder = makeRoot("probe-cancel")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        setenv("FAKE_ACP_SCRIPT", "probeslow", 1)
        let began = Date()
        let task = Task { await AgentHarnessProbe.inspect(harnessID: "probe", executable: executable,
                                                          arguments: ["--acp"], folder: folder) }
        try await Task.sleep(for: .milliseconds(300))
        task.cancel()
        let report = await task.value
        let elapsed = Date().timeIntervalSince(began)
        try expect(elapsed < 4.5, "the cancelled probe returned after \(elapsed)s")
        try expect(!report.isReachable, "a cancelled handshake answers no capabilities")
        let deadline = ContinuousClock.now + .seconds(4)
        while !FileManager.default.fileExists(atPath: folder.appending(path: "fixture-exited").path) {
            guard ContinuousClock.now < deadline else { throw TestFailure.timeout }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    static func makeRoot(_ name: String) -> URL {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent(".build/review/\(name)-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    static func expect(_ condition: @autoclosure () -> Bool, _ note: @autoclosure () -> String = "",
                       file: StaticString = #filePath, line: UInt = #line) throws {
        guard condition() else {
            fputs("expect failed at \(file):\(line) \(note())\n", stderr)
            throw TestFailure.assertion
        }
    }

    enum TestFailure: Error { case assertion, timeout }

    static var executable: URL { URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL }
}
