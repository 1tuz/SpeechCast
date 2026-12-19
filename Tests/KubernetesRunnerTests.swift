import Foundation

@main
struct KubernetesRunnerTests {
    static func main() async {
        var profileSwitch = WidgetKubernetesProfile(kubeconfig: "/one", context: "one", namespace: "a")
        profileSwitch.saveContext()
        profileSwitch.kubeconfig = "/two"
        profileSwitch.context = "two"
        profileSwitch.namespace = "b"
        profileSwitch.saveContext()
        let saved = profileSwitch.savedContexts ?? []
        precondition(saved.count == 2)
        profileSwitch.select(saved[0])
        precondition(profileSwitch.current == saved[0])
        profileSwitch.namespace = "custom"
        profileSwitch.select(saved[1])
        precondition(profileSwitch.current == saved[1] && profileSwitch.savedContexts?.first?.namespace == "custom")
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
        let unhealthy = Data(#"""
            {
              "items": [
                {
                  "metadata": {
                    "name": "api"
                  },
                  "status": {
                    "phase": "Running",
                    "containerStatuses": [
                      {
                        "state": {
                          "waiting": {
                            "reason": "CrashLoopBackOff"
                          }
                        }
                      }
                    ]
                  }
                }
              ]
            }
            """#.utf8)
        precondition(
            KubernetesWidgetSnapshot.parse(.success(unhealthy), resource: .pods).rows.first?.summary == "CrashLoopBackOff")
        let deployment = Data(#"""
            {
              "items": [
                {
                  "metadata": {
                    "name": "api"
                  },
                  "spec": {
                    "replicas": 3
                  },
                  "status": {
                    "readyReplicas": 1,
                    "updatedReplicas": 2
                  }
                }
              ]
            }
            """#.utf8)
        precondition(
            KubernetesWidgetSnapshot.parse(.success(deployment), resource: .deployments).rows.first?.summary == "1/3 · 2/3")
        let event = Data(#"{"items":[{"metadata":{"name":"event"},"reason":"Failed","message":"pull failed"}]}"#.utf8)
        precondition(
            KubernetesWidgetSnapshot.parse(.success(event), resource: .events).rows.first?.summary == "Failed · pull failed")
        let deployments = Data(#"""
            {
              "items": [
                {
                  "metadata": {
                    "name": "api"
                  },
                  "spec": {
                    "replicas": 2,
                    "selector": {
                      "matchLabels": {
                        "app": "api"
                      },
                      "matchExpressions": [
                        {
                          "key": "tier",
                          "operator": "In",
                          "values": [
                            "backend"
                          ]
                        }
                      ]
                    }
                  },
                  "status": {
                    "readyReplicas": 1,
                    "updatedReplicas": 2
                  }
                }
              ]
            }
            """#.utf8)
        let workloadPods = Data(#"""
            {
              "items": [
                {
                  "metadata": {
                    "name": "api-1",
                    "labels": {
                      "app": "api",
                      "tier": "backend"
                    }
                  },
                  "status": {
                    "phase": "Pending"
                  }
                },
                {
                  "metadata": {
                    "name": "other",
                    "labels": {
                      "app": "api",
                      "tier": "frontend"
                    }
                  }
                }
              ]
            }
            """#.utf8)
        let workloadEvents = Data(#"""
            {
              "items": [
                {
                  "metadata": {
                    "name": "included"
                  },
                  "involvedObject": {
                    "kind": "Pod",
                    "name": "api-1"
                  },
                  "reason": "Failed"
                },
                {
                  "metadata": {
                    "name": "excluded"
                  },
                  "involvedObject": {
                    "kind": "Pod",
                    "name": "other"
                  }
                }
              ]
            }
            """#.utf8)
        let profile = WidgetKubernetesProfile(kubeconfig: "/tmp/config", context: "test", namespace: "default", workload: "api")
        let scoped = KubernetesWidgetSnapshot.fetch(profile: profile, resource: .events) { query in
            switch query {
            case .deployments: .success(deployments)
            case .pods: .success(workloadPods)
            case .events: .success(workloadEvents)
            default: .failed
            }
        }
        precondition(scoped.rows.map(\.id) == ["included"] && scoped.workloads == ["api"])
        precondition(scoped.podCounts.pending == 1 && scoped.podCounts.error == 0)
        precondition(
            scoped.rollout == .progressing
                && scoped.replicaProgress == "2 desired · 1/2 ready · 2/2 updated")
        precondition(scoped.replicas.ready == 1 && scoped.replicas.updated == 2 && scoped.replicas.desired == 2)
        let completeDeployment = Data(String(decoding: deployments, as: UTF8.self)
            .replacingOccurrences(of: "\"readyReplicas\": 1,", with: "\"replicas\": 2, \"availableReplicas\": 2, \"readyReplicas\": 2,").utf8)
        func rollout(_ deployment: Data) -> KubernetesRolloutState? {
            KubernetesWidgetSnapshot.fetch(profile: profile, resource: .pods) { query in
                switch query {
                case .deployments: .success(deployment)
                case .pods: .success(workloadPods)
                default: .failed
                }
            }.rollout
        }
        precondition(rollout(completeDeployment) == .ready)
        let oldReplicas = Data(String(decoding: completeDeployment, as: UTF8.self)
            .replacingOccurrences(of: "\"replicas\": 2, \"availableReplicas\"", with: "\"replicas\": 3, \"availableReplicas\"").utf8)
        precondition(rollout(oldReplicas) == .progressing)
        let failedPods = Data(#"""
            {
              "items": [
                {
                  "metadata": {
                    "name": "api-1",
                    "labels": {
                      "app": "api",
                      "tier": "backend"
                    }
                  },
                  "status": {
                    "phase": "Running",
                    "containerStatuses": [
                      {
                        "state": {
                          "waiting": {
                            "reason": "CrashLoopBackOff"
                          }
                        }
                      }
                    ]
                  }
                }
              ]
            }
            """#.utf8)
        let failed = KubernetesWidgetSnapshot.fetch(profile: profile, resource: .pods) { query in
            switch query {
            case .deployments: .success(deployments)
            case .pods: .success(failedPods)
            default: .failed
            }
        }
        precondition(failed.podCounts.error == 1)
        precondition(failed.rollout == .error)
        let unscoped = WidgetKubernetesProfile(kubeconfig: "/tmp/config", context: "test", namespace: "default")
        let independent = KubernetesWidgetSnapshot.fetch(profile: unscoped, resource: .pods) { query in
            query == .pods ? .success(workloadPods) : .failed
        }
        precondition(independent.error == nil && independent.rows.count == 2)
        let healthyPods = (0..<100).map { "{\"metadata\":{\"name\":\"healthy-\($0)\"},\"status\":{\"phase\":\"Running\"}}" }
        let problemPod = #"{"metadata":{"name":"problem"},"status":{"phase":"Pending"}}"#
        let manyPods = Data(("{\"items\":[" + (healthyPods + [problemPod]).joined(separator: ",") + "]}").utf8)
        let sorted = KubernetesWidgetSnapshot.parse(.success(manyPods), resource: .pods)
        precondition(sorted.rows.first?.id == "problem" && sorted.rows.count == 100 && sorted.hasMore)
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
