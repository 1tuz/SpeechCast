import Foundation

@main
struct KubernetesRunnerTests {
    static func main() async {
        switch KubernetesCommandRunner.run(executable: "/bin/echo", arguments: ["safe", "arguments"]) {
        case .success(let data):
            precondition(String(data: data, encoding: .utf8) == "safe arguments\n")
        default: preconditionFailure("normal command failed")
        }
        if case .unavailable = KubernetesCommandRunner.run(executable: "/no/such/kubectl", arguments: []) {} else {
            preconditionFailure("missing executable was not reported")
        }
        switch KubernetesCommandRunner.run(executable: "/usr/bin/head", arguments: ["-c", "300000", "/dev/zero"]) {
        case .outputLimit: break
        default: preconditionFailure("output limit not enforced")
        }
        let json = Data(#"{"items":[{"metadata":{"name":"api"},"status":{"phase":"Running"}}]}"#.utf8)
        let pods = KubernetesWidgetSnapshot.parse(.success(json), resource: .pods)
        precondition(pods.rows.first?.id == "api" && pods.rows.first?.summary == "Running")
        let metrics = KubernetesWidgetSnapshot.parse(.success(Data("api 12m 40Mi\n".utf8)), resource: .metrics)
        precondition(metrics.rows.first?.summary == "12m · 40Mi")
        let dockerData = Data(#"{"ID":"abc","Names":"web","State":"running"}"#.utf8)
        let containers = DockerWidgetSnapshot.parse(.success(dockerData), resource: .containers)
        precondition(containers.rows.first?.name == "web" && containers.rows.first?.summary == "running")
        let metricsData = Data(#"{"Name":"web","CPUPerc":"1.0%","MemUsage":"32MiB / 1GiB"}"#.utf8)
        let dockerMetrics = DockerWidgetSnapshot.parse(.success(metricsData), resource: .metrics)
        precondition(dockerMetrics.rows.first?.summary == "1.0% · 32MiB / 1GiB")
        let contextChoices = KubernetesChoiceSnapshot.parse(.success(Data("one\ntwo\n".utf8)), namespaces: false)
        precondition(contextChoices.values == ["one", "two"])
        let namespaceJSON = Data(#"{"items":[{"metadata":{"name":"demo"}}]}"#.utf8)
        let namespaceChoices = KubernetesChoiceSnapshot.parse(.success(namespaceJSON), namespaces: true)
        precondition(namespaceChoices.values == ["demo"])
        let malformed = KubernetesWidgetSnapshot.parse(.success(Data("oops".utf8)), resource: .pods)
        precondition(malformed.error != nil)
        let started = Date()
        let task = Task.detached { KubernetesCommandRunner.run(executable: "/bin/sleep", arguments: ["30"]) }
        try? await Task.sleep(for: .milliseconds(150))
        task.cancel()
        if case .cancelled = await task.value {} else { preconditionFailure("command was not cancelled") }
        precondition(Date().timeIntervalSince(started) < 3, "cancelled process remained alive")
        print("kubernetes runner: passed")
    }
}
