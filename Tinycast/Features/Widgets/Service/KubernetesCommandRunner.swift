import Foundation

/// Runs a typed kubectl query in its own process group, with bounded output and lifetime.
enum KubernetesCommandResult: Sendable {
    case success(Data)
    case unavailable, failed, timedOut, cancelled, outputLimit
}

enum KubernetesCommandRunner {
    static func findExecutable(named name: String = "kubectl") -> String? {
        guard ["kubectl", "docker"].contains(name) else { return nil }
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let directories = path.split(separator: ":").map(String.init)
            + ["/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin"]
        return directories.map { ($0 as NSString).appendingPathComponent(name) }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func run(executable: String, arguments: [String]) -> KubernetesCommandResult {
        guard !Task<Never, Never>.isCancelled else { return .cancelled }
        guard FileManager.default.isExecutableFile(atPath: executable) else { return .unavailable }
        var template = Array((NSTemporaryDirectory() + "speechcast-kubectl-XXXXXX").utf8CString)
        let output = mkstemp(&template)
        guard output >= 0 else { return .failed }
        unlink(template)
        defer { close(output) }
        let null = open("/dev/null", O_RDWR)
        guard null >= 0 else { return .failed }
        defer { close(null) }

        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { return .failed }
        defer { posix_spawn_file_actions_destroy(&actions) }
        guard posix_spawnattr_init(&attributes) == 0 else { return .failed }
        defer { posix_spawnattr_destroy(&attributes) }
        guard posix_spawn_file_actions_adddup2(&actions, null, STDIN_FILENO) == 0,
              posix_spawn_file_actions_adddup2(&actions, output, STDOUT_FILENO) == 0,
              posix_spawn_file_actions_adddup2(&actions, null, STDERR_FILENO) == 0,
              posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP)) == 0,
              posix_spawnattr_setpgroup(&attributes, 0) == 0 else { return .failed }
        let allocated = ([executable] + arguments).map { strdup($0) }
        defer { allocated.forEach { free($0) } }
        guard allocated.allSatisfy({ $0 != nil }) else { return .failed }
        let environment = ProcessInfo.processInfo.environment.map { strdup("\($0.key)=\($0.value)") }
        defer { environment.forEach { free($0) } }
        guard environment.allSatisfy({ $0 != nil }) else { return .failed }
        var argv = allocated + [nil]
        var envp = environment + [nil]
        guard !Task<Never, Never>.isCancelled else { return .cancelled }
        var pid: pid_t = 0
        let code = argv.withUnsafeMutableBufferPointer { arguments in
            envp.withUnsafeMutableBufferPointer { environment in
                guard let args = arguments.baseAddress, let env = environment.baseAddress else { return EINVAL }
                return posix_spawn(&pid, executable, &actions, &attributes, args, env)
            }
        }
        guard code == 0 else { return .failed }
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        let limit: off_t = 256 * 1024
        var status: Int32 = 0
        while true {
            let result = waitpid(pid, &status, WNOHANG)
            if result == pid { break }
            if result < 0 {
                if errno == EINTR { continue }
                kill(-pid, SIGKILL)
                return .failed
            }
            var info = stat()
            let tooLarge = fstat(output, &info) == 0 && info.st_size > limit
            let cancelled = Task<Never, Never>.isCancelled
            if tooLarge || cancelled || ProcessInfo.processInfo.systemUptime >= deadline {
                kill(-pid, SIGKILL)
                _ = waitpid(pid, &status, 0)
                if cancelled { return .cancelled }
                return tooLarge ? .outputLimit : .timedOut
            }
            usleep(50_000)
        }
        // Reap any helper still in the process group after kubectl has exited.
        kill(-pid, SIGKILL)
        guard status & 0x7f == 0, (status >> 8) & 0xff == 0 else { return .failed }
        var info = stat()
        guard fstat(output, &info) == 0, info.st_size <= limit else { return .outputLimit }
        guard lseek(output, 0, SEEK_SET) >= 0 else { return .failed }
        let handle = FileHandle(fileDescriptor: dup(output), closeOnDealloc: true)
        return .success(handle.readDataToEndOfFile())
    }
}

struct KubernetesWidgetRow: Identifiable, Equatable, Sendable {
    var id: String
    var summary: String
}

struct KubernetesWidgetSnapshot: Sendable {
    var rows: [KubernetesWidgetRow]
    var error: String?
    var hasMore = false

    static func parse(_ result: KubernetesCommandResult, resource: WidgetKubernetesResource) -> Self {
        switch result {
        case .unavailable: return .init(rows: [], error: String(localized: "kubectl is not installed"))
        case .timedOut: return .init(rows: [], error: String(localized: "Request timed out"))
        case .outputLimit: return .init(rows: [], error: String(localized: "Response is too large"))
        case .failed: return .init(rows: [], error: String(localized: "Unable to read Kubernetes resources"))
        case .cancelled: return .init(rows: [], error: nil)
        case .success(let data):
            if resource == .metrics {
                let lines = (String(data: data, encoding: .utf8) ?? "").split(separator: "\n")
                let rows = lines.prefix(100).compactMap { line -> KubernetesWidgetRow? in
                    let columns = line.split(whereSeparator: \.isWhitespace)
                    guard columns.count >= 3 else { return nil }
                    return KubernetesWidgetRow(id: String(columns[0]), summary: "\(columns[1]) · \(columns[2])")
                }
                return .init(rows: rows, error: nil, hasMore: lines.count > 100)
            }
            guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let items = object["items"] as? [[String: Any]] else {
                return .init(rows: [], error: String(localized: "Invalid Kubernetes response"))
            }
            let rows = items.prefix(100).compactMap { item -> KubernetesWidgetRow? in
                guard let metadata = item["metadata"] as? [String: Any], let name = metadata["name"] as? String else {
                    return nil
                }
                let state = item["status"] as? [String: Any]
                let summary: String
                if resource == .pods { summary = state?["phase"] as? String ?? "" } else if resource == .deployments {
                    let ready = state?["readyReplicas"] as? Int ?? 0
                    let replicas = state?["replicas"] as? Int ?? 0
                    summary = "\(ready)/\(replicas)"
                } else { summary = (item["spec"] as? [String: Any])?["type"] as? String ?? "" }
                return .init(id: name, summary: summary)
            }
            return .init(rows: rows, error: nil, hasMore: items.count > 100)
        }
    }
}

/// Parsed in-memory only; kubeconfig data and logs are never written to the widget cache.
struct KubernetesChoiceSnapshot: Sendable {
    var values: [String]
    var error: String?

    static func parse(_ result: KubernetesCommandResult, namespaces: Bool) -> Self {
        switch result {
        case .success(let data):
            if namespaces {
                guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let items = object["items"] as? [[String: Any]] else {
                    return .init(values: [], error: String(localized: "Invalid Kubernetes response"))
                }
                let names = items.compactMap { ($0["metadata"] as? [String: Any])?["name"] as? String }
                return .init(values: names.sorted(), error: nil)
            }
            guard let text = String(data: data, encoding: .utf8) else {
                return .init(values: [], error: String(localized: "Invalid Kubernetes response"))
            }
            let names = text.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
            return .init(values: names.sorted(), error: nil)
        case .unavailable: return .init(values: [], error: String(localized: "kubectl is not installed"))
        case .timedOut: return .init(values: [], error: String(localized: "Request timed out"))
        case .cancelled: return .init(values: [], error: nil)
        default: return .init(values: [], error: String(localized: "Unable to read Kubernetes resources"))
        }
    }
}

struct KubernetesLogSnapshot: Sendable {
    var pod: String
    var text: String
    var error: String?
}

struct DockerWidgetRow: Identifiable, Sendable {
    var id: String
    var name: String
    var summary: String
}

struct DockerWidgetSnapshot: Sendable {
    var rows: [DockerWidgetRow]
    var error: String?
    var hasMore = false

    static func parse(_ result: KubernetesCommandResult, resource: WidgetDockerResource) -> Self {
        switch result {
        case .unavailable: return .init(rows: [], error: String(localized: "Docker CLI is not installed"))
        case .timedOut: return .init(rows: [], error: String(localized: "Request timed out"))
        case .outputLimit: return .init(rows: [], error: String(localized: "Response is too large"))
        case .failed: return .init(rows: [], error: String(localized: "Unable to read Docker data"))
        case .cancelled: return .init(rows: [], error: nil)
        case .success(let data):
            guard let text = String(data: data, encoding: .utf8) else {
                return .init(rows: [], error: String(localized: "Invalid Docker response"))
            }
            let lines = text.split(whereSeparator: \.isNewline)
            var rows: [DockerWidgetRow] = []
            for (index, line) in lines.prefix(100).enumerated() {
                // `{{json .}}` emits nulls and numbers; only require string fields we display.
                guard let object = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else {
                    return .init(rows: [], error: String(localized: "Invalid Docker response"))
                }
                let string = { (key: String) in object[key] as? String }
                let id = string("ID") ?? string("Container") ?? String(index)
                let name = string("Names") ?? string("Name") ?? string("Repository") ?? id
                let summary: String
                switch resource {
                case .containers: summary = string("State") ?? string("Status") ?? ""
                case .images: summary = string("Tag") ?? ""
                case .metrics: summary = [string("CPUPerc"), string("MemUsage")].compactMap { $0 }.joined(separator: " · ")
                }
                // Image tags can share an ID; include the line index to keep rows distinct.
                rows.append(DockerWidgetRow(id: "\(id)-\(index)", name: name, summary: summary))
            }
            return .init(rows: rows, error: nil, hasMore: lines.count > 100)
        }
    }
}
