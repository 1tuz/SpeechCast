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

    static func run(executable: String, arguments: [String], limit: off_t = 256 * 1024) -> KubernetesCommandResult {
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
        // Finder's PATH may omit kubectl itself and its OIDC credential plugin.
        let environment = ExecutableLocator.environment(running: URL(fileURLWithPath: executable))
            .map { strdup("\($0.key)=\($0.value)") }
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

/// The deployment's one status word, derived from the rollout facts; never compared as text.
enum KubernetesRolloutState: String, Sendable {
    case ready
    case progressing
    case error

    var title: String {
        switch self {
        case .ready: String(localized: "Ready")
        case .progressing: String(localized: "Updating")
        case .error: String(localized: "Failed")
        }
    }
}

struct KubernetesWidgetSnapshot: Sendable {
    var rows: [KubernetesWidgetRow]
    var error: String?
    var hasMore = false
    var workloads: [String] = []
    var rollout: KubernetesRolloutState?
    var replicaProgress: String?
    var replicas = (ready: 0, updated: 0, desired: 0)
    var podCounts = (ready: 0, pending: 0, error: 0)

    static func fetch(executable: String, profile: WidgetKubernetesProfile, resource: WidgetKubernetesResource) -> Self {
        fetch(profile: profile, resource: resource) { query in
            guard let arguments = query.arguments(profile: profile) else { return .failed }
            let limit: off_t = query == .pods ? 24 * 1024 * 1024 : 256 * 1024
            return KubernetesCommandRunner.run(executable: executable, arguments: arguments, limit: limit)
        }
    }

    static func fetch(
        profile: WidgetKubernetesProfile, resource: WidgetKubernetesResource,
        run: (WidgetKubernetesQuery) -> KubernetesCommandResult
    ) -> Self {
        let deploymentsResult = run(.deployments)
        if profile.workload?.isEmpty != false {
            var snapshot = parse(resource == .deployments ? deploymentsResult : run(resource.query), resource: resource)
            if case .success(let data) = deploymentsResult, let deployments = items(data) {
                snapshot.workloads = deployments.compactMap {
                    ($0["metadata"] as? [String: Any])?["name"] as? String
                }.sorted()
            }
            return snapshot
        }
        guard case .success(let deploymentsData) = deploymentsResult,
              let deployments = items(deploymentsData) else {
            return parse(deploymentsResult, resource: .deployments)
        }
        let names = deployments.compactMap { ($0["metadata"] as? [String: Any])?["name"] as? String }.sorted()
        guard let workload = profile.workload else { return .init(rows: [], error: nil) }
        guard let deployment = deployments.first(where: {
            ($0["metadata"] as? [String: Any])?["name"] as? String == workload
        }), let selector = (deployment["spec"] as? [String: Any])?["selector"] as? [String: Any] else {
            return .init(rows: [], error: String(localized: "Workload not found"), workloads: names)
        }
        let podResult = run(.pods)
        guard case .success(let podData) = podResult, let allPods = items(podData) else {
            var snapshot = parse(podResult, resource: .pods)
            snapshot.workloads = names
            return snapshot
        }
        let pods = allPods.filter { matches($0, selector: selector) }
        let podNames = Set(pods.compactMap { ($0["metadata"] as? [String: Any])?["name"] as? String })
        let status = deployment["status"] as? [String: Any] ?? [:]
        let desired = (deployment["spec"] as? [String: Any])?["replicas"] as? Int ?? 1
        let ready = status["readyReplicas"] as? Int ?? 0
        let updated = status["updatedReplicas"] as? Int ?? 0
        let replicas = status["replicas"] as? Int ?? 0
        let unavailable = status["unavailableReplicas"] as? Int ?? 0
        let available = status["availableReplicas"] as? Int ?? 0
        let generation = (deployment["metadata"] as? [String: Any])?["generation"] as? Int ?? 0
        let observed = status["observedGeneration"] as? Int ?? 0
        let conditions = status["conditions"] as? [[String: Any]] ?? []
        let failedCondition = conditions.contains { ($0["type"] as? String == "Progressing" && $0["status"] as? String == "False")
            || ($0["type"] as? String == "ReplicaFailure" && $0["status"] as? String == "True") }
        let active = pods.filter { ($0["metadata"] as? [String: Any])?["deletionTimestamp"] as? String == nil }
        var counts = (ready: 0, pending: 0, error: 0)
        func failed(_ pod: [String: Any]) -> Bool {
            let state = pod["status"] as? [String: Any] ?? [:]
            if state["phase"] as? String == "Failed" { return true }
            let containers = state["containerStatuses"] as? [[String: Any]] ?? []
            return containers.contains { container in
                let state = container["state"] as? [String: Any] ?? [:]
                let waiting = (state["waiting"] as? [String: Any])?["reason"] as? String ?? ""
                let exitCode = (state["terminated"] as? [String: Any])?["exitCode"] as? Int ?? 0
                return ["CrashLoopBackOff", "ImagePullBackOff", "ErrImagePull", "CreateContainerConfigError"].contains(waiting)
                    || exitCode != 0
            }
        }
        for pod in active {
            let state = pod["status"] as? [String: Any] ?? [:]
            let conditions = state["conditions"] as? [[String: Any]] ?? []
            if failed(pod) {
                counts.error += 1
            } else if conditions.contains(where: { $0["type"] as? String == "Ready" && $0["status"] as? String == "True" }) {
                counts.ready += 1
            } else {
                counts.pending += 1
            }
        }
        let complete = observed >= generation && ready == desired && updated == desired
            && replicas == desired && available == desired && unavailable == 0
        let rollout: KubernetesRolloutState = failedCondition || counts.error > 0
            ? .error : (complete ? .ready : .progressing)
        let result: KubernetesCommandResult
        switch resource {
        case .pods: result = jsonResult(pods)
        case .deployments: result = jsonResult([deployment])
        case .events:
            let events = run(.events)
            if case .success(let data) = events, let allEvents = items(data) {
                result = jsonResult(allEvents.filter { event in
                    guard let object = event["involvedObject"] as? [String: Any],
                          let kind = object["kind"] as? String, let name = object["name"] as? String else { return false }
                    return (kind == "Pod" && podNames.contains(name)) || (kind == "Deployment" && name == workload)
                })
            } else { result = events }
        case .metrics:
            let metrics = run(.metrics)
            if case .success(let data) = metrics, let text = String(data: data, encoding: .utf8) {
                let lines = text.split(separator: "\n").filter { line in
                    line.split(whereSeparator: \.isWhitespace).first.map { podNames.contains(String($0)) } ?? false
                }
                result = .success(Data(lines.joined(separator: "\n").utf8))
            } else { result = metrics }
        case .services: result = jsonResult([])
        }
        var snapshot = parse(result, resource: resource)
        snapshot.workloads = names
        snapshot.rollout = rollout
        snapshot.replicaProgress = String(
            localized: "\(desired) desired · \(ready)/\(desired) ready · \(updated)/\(desired) updated")
        snapshot.replicas = (ready: ready, updated: updated, desired: desired)
        snapshot.podCounts = counts
        return snapshot
    }

    private static func items(_ data: Data) -> [[String: Any]]? {
        ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["items"] as? [[String: Any]]
    }

    private static func jsonResult(_ items: [[String: Any]]) -> KubernetesCommandResult {
        guard let data = try? JSONSerialization.data(withJSONObject: ["items": items]) else { return .failed }
        return .success(data)
    }

    private static func podPriority(_ pod: [String: Any]) -> Int {
        let state = pod["status"] as? [String: Any] ?? [:]
        let phase = state["phase"] as? String ?? ""
        let containers = state["containerStatuses"] as? [[String: Any]] ?? []
        if phase == "Failed" || containers.contains(where: {
            let current = $0["state"] as? [String: Any] ?? [:]
            return current["waiting"] != nil || ((current["terminated"] as? [String: Any])?["exitCode"] as? Int ?? 0) != 0
        }) { return 0 }
        if phase != "Running" || containers.contains(where: { $0["ready"] as? Bool != true }) { return 1 }
        return 2
    }

    private static func matches(_ pod: [String: Any], selector: [String: Any]) -> Bool {
        let labels = (pod["metadata"] as? [String: Any])?["labels"] as? [String: String] ?? [:]
        let required = selector["matchLabels"] as? [String: String] ?? [:]
        guard required.allSatisfy({ labels[$0.key] == $0.value }) else { return false }
        let expressions = selector["matchExpressions"] as? [[String: Any]] ?? []
        return expressions.allSatisfy { expression in
            guard let key = expression["key"] as? String, let operation = expression["operator"] as? String else { return false }
            let values = expression["values"] as? [String] ?? []
            switch operation {
            case "In": return labels[key].map { values.contains($0) } ?? false
            case "NotIn": return labels[key].map { !values.contains($0) } ?? true
            case "Exists": return labels[key] != nil
            case "DoesNotExist": return labels[key] == nil
            default: return false
            }
        }
    }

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
            let ordered = resource == .pods ? items.enumerated().sorted {
                let left = podPriority($0.element), right = podPriority($1.element)
                return left == right ? $0.offset < $1.offset : left < right
            }.map(\.element) : items
            let rows = ordered.prefix(100).compactMap { item -> KubernetesWidgetRow? in
                guard let metadata = item["metadata"] as? [String: Any], let name = metadata["name"] as? String else {
                    return nil
                }
                let state = item["status"] as? [String: Any]
                let summary: String
                if resource == .pods {
                    let containers = state?["containerStatuses"] as? [[String: Any]] ?? []
                    let waiting = containers.compactMap { ($0["state"] as? [String: Any])?["waiting"] as? [String: Any] }
                    let reason = waiting.compactMap { $0["reason"] as? String }.first
                    let phase = state?["phase"] as? String ?? ""
                    let ready = containers.filter { $0["ready"] as? Bool == true }.count
                    summary = reason ?? (containers.isEmpty ? phase : "\(phase) · \(ready)/\(containers.count)")
                } else if resource == .deployments {
                    let ready = state?["readyReplicas"] as? Int ?? 0
                    let desired = (item["spec"] as? [String: Any])?["replicas"] as? Int ?? 1
                    let updated = state?["updatedReplicas"] as? Int ?? 0
                    summary = "\(ready)/\(desired) · \(updated)/\(desired)"
                } else if resource == .events {
                    summary = [item["reason"] as? String, item["message"] as? String]
                        .compactMap { $0 }.joined(separator: " · ")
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
