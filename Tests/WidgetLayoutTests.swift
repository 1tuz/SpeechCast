import Foundation

@main
struct WidgetLayoutTest {
    static func main() throws {
        let snapped = WidgetLayout.snap(offset: 20, widths: [100, 100], gap: 10, viewport: 150)
        precondition(snapped == 0, "near the first card")
        let tail = WidgetLayout.snap(offset: 80, widths: [100, 100], gap: 10, viewport: 150)
        precondition(tail == 60, "cannot scroll past the tail")
        let shortTail = WidgetLayout.snap(offset: 18, widths: [100, 100], gap: 10, viewport: 190)
        precondition(shortTail == 20, "the end of a short overflow is a snap target")
        let padded = WidgetLayout.snap(offset: 69, widths: [100, 100], gap: 10, viewport: 150, inset: 8)
        precondition(padded == 76, "the final snap accounts for both content insets")
        let mixed = WidgetLayout.snap(offset: 320, widths: [100, 208, 100, 100], gap: 8, viewport: 180)
        precondition(mixed == 324, "wide cards use their full width to locate the next snap")
        let wide = WidgetLayout.cardWidth(span: .wide, unit: 100, gap: 8)
        precondition(wide == 208)
        precondition(WidgetLayout.cardWidth(span: .compact, unit: 100, gap: 8) == 100)

        let four = WidgetKind.defaults.map { [WidgetSlot.builtin($0)] }
        precondition(!WidgetLayout.needsNavigation(columns: four, expandedIDs: []))
        precondition(WidgetLayout.needsNavigation(columns: four, expandedIDs: [four[0][0].id]))
        precondition(WidgetLayout.needsNavigation(columns: four + [[.builtin(.weather)]], expandedIDs: []))
        let stacked = [[WidgetSlot.builtin(.system, span: .wide), .builtin(.weather)], four[1], four[2]]
        precondition(!WidgetLayout.needsNavigation(columns: stacked, expandedIDs: []))
        precondition(WidgetLayout.needsNavigation(columns: stacked, expandedIDs: ["system"]))

        var sizes = WidgetBoard.standard
        sizes.toggleSavedExpansion("system")
        precondition(sizes.savedExpandedIDs == nil)
        sizes.savedExpandedIDs = []
        let extra = WidgetSlot.builtin(.system).duplicate()
        sizes.slots.append(extra)
        sizes.toggleSavedExpansion(extra.id)
        sizes.toggleSavedExpansion("system")
        var reopened = try JSONDecoder().decode(WidgetBoard.self, from: JSONEncoder().encode(sizes))
        precondition(reopened.savedExpandedIDs == [extra.id, "system"])
        reopened.toggleSavedExpansion("system")
        precondition(reopened.savedExpandedIDs == [extra.id])
        reopened.toggleSavedExpansion(extra.id)
        precondition(reopened.savedExpandedIDs == [])

        var profile = WidgetSlot.builtin(.system)
        precondition(WidgetLayout.width(of: profile, expanded: true, unit: 100, gap: 8) == 208)
        profile.settings.expandedSlots = 3
        precondition(WidgetLayout.width(of: profile, expanded: true, unit: 100, gap: 8) == 316)
        var second = profile.duplicate()
        second.settings.showDisk = false
        precondition(profile.settings.showsDisk && !second.settings.showsDisk)
        let hidden = try profile.settings.replacingJSON(
            #"{"showCPU":false,"showRAM":false,"showDisk":false,"showNetwork":false}"#)
        precondition(hidden == nil)
        for kind in WidgetKind.allCases {
            var settings = WidgetSlot.builtin(kind).settings
            settings.header = .icon
            settings.profileName = kind.rawValue
            let edited = try WidgetSlotSettings.empty.replacingJSON(settings.editableJSON())
            precondition(edited == settings)
        }
        second.settings.expandedSlots = 4
        precondition(second.expandedSlots == 2 && profile.expandedSlots == 3)
        second.span = .wide
        precondition(second.expandedSlots == 3)

        let widths: [CGFloat] = [100, 208, 100, 100]
        precondition(WidgetLayout.step(offset: 108, widths: widths, gap: 8, viewport: 180, inset: 36, forward: true) == 324)
        precondition(WidgetLayout.step(offset: 324, widths: widths, gap: 8, viewport: 180, inset: 36, forward: false) == 108)
        precondition(WidgetLayout.step(offset: 0, widths: [100], gap: 8, viewport: 200, inset: 36, forward: true) == 0)
        precondition(WidgetLayout.step(offset: 400, widths: widths, gap: 8, viewport: 180, inset: 36, forward: true) == 424)

        var board = WidgetBoard.standard
        precondition(board.enabled)
        precondition(board.slots.map(\.id) == ["speech", "clipboard", "calendar", "system"])
        board.slots.append(WidgetSlot(id: "json:deploy", span: .wide, settings: .empty))
        let data = try JSONEncoder().encode(board)
        let decoded = try JSONDecoder().decode(WidgetBoard.self, from: data)
        precondition(decoded == board)
        precondition(board.rowCount == 1)
        let work = WidgetProfile(id: UUID(), name: "Work", appID: "com.apple.dt.Xcode", hidden: ["speech"])
        var custom = board
        custom.profiles = [work]
        custom.rows = 2
        let restored = try JSONDecoder().decode(WidgetBoard.self, from: JSONEncoder().encode(custom))
        precondition(restored.rowCount == 2 && restored.profile(for: work.appID) == work)
        precondition(restored.profile(for: "com.apple.finder") == nil)
        custom.selectedProfile = work.id
        precondition(custom.profile(for: nil) == work)
        var privateSlot = WidgetSlot.builtin(.cicd)
        privateSlot.settings.gitPaths = ["/private"]
        privateSlot.settings.ciCredentialID = UUID()
        let imported = WidgetTransfer(slots: [privateSlot]).safeSlots
        precondition(imported.count == 1 && imported[0].id != privateSlot.id)
        precondition(imported[0].settings.ciCredentialID == nil && imported[0].settings.gitPaths.isEmpty)
        let oldBoard = Data(#"{"enabled":true,"slots":[],"scrollOffset":0}"#.utf8)
        let decodedOldBoard = try JSONDecoder().decode(WidgetBoard.self, from: oldBoard)
        precondition(decodedOldBoard.scrollDirection == nil)
        board.scrollDirection = .vertical
        let verticalBoard = try JSONDecoder().decode(WidgetBoard.self, from: JSONEncoder().encode(board))
        precondition(verticalBoard.scrollDirection == .vertical)
        let oldSlotData = Data(#"""
            {"id":"git","span":"compact","settings":{"gitPaths":[],"weatherPlace":"",
             "focusMinutes":25,"pinnedNoteIDs":[]}}
            """#.utf8)
        let oldSlot = try JSONDecoder().decode(WidgetSlot.self, from: oldSlotData)
        precondition(oldSlot.source == "git" && oldSlot.sourceID == nil)
        precondition(oldSlot.settings.translationSource == nil && oldSlot.settings.translationTarget == nil)
        var translator = WidgetSlot.builtin(.translator)
        translator.settings.translationSource = "en"
        translator.settings.translationTarget = "ru"
        let restoredTranslator = try JSONDecoder().decode(WidgetSlot.self, from: JSONEncoder().encode(translator))
        precondition(restoredTranslator.settings.translationSource == "en")
        precondition(restoredTranslator.settings.translationTarget == "ru")
        var copy = WidgetSlot(id: "independent", span: .compact, settings: oldSlot.settings, sourceID: oldSlot.source)
        copy.settings.gitPaths = ["/example"]
        let restoredCopy = try JSONDecoder().decode(WidgetSlot.self, from: JSONEncoder().encode(copy))
        precondition(restoredCopy.id == "independent" && restoredCopy.source == "git")
        precondition(restoredCopy.settings.gitPaths == ["/example"] && oldSlot.settings.gitPaths.isEmpty)
        precondition(WidgetID.jsonName("json:deploy") == "deploy")
        precondition(WidgetID.extensionWidget("ext:git/status")?.widget == "status")

        let status = JSONWidgetDocument(
            schemaVersion: 1, template: "status", title: "OK", subtitle: "up", items: nil)
        precondition(status.unsupportedReason == nil)
        let legacy = Data(#"{"schemaVersion":1,"template":"status","title":"OK","subtitle":"up"}"#.utf8)
        let legacyDocument = try JSONDecoder().decode(JSONWidgetDocument.self, from: legacy)
        precondition(legacyDocument == status)
        precondition(legacyDocument.detailDocument == legacyDocument)
        let jsonSlot = WidgetSlot(id: "json:deploy", span: .compact, settings: .empty)
        let jsonCopy = jsonSlot.duplicate()
        precondition(jsonCopy.id != jsonSlot.id && jsonCopy.source == "json:deploy")
        for template in ["stats", "chart", "media", "timer", "controls"] {
            let json = Data("{\"schemaVersion\":1,\"template\":\"\(template)\",\"title\":\"Test\"}".utf8)
            let document = try JSONDecoder().decode(JSONWidgetDocument.self, from: json)
            precondition(document.unsupportedReason == nil, "declared template must be supported")
        }
        let chartJSON = Data(#"""
            {"schemaVersion":1,"template":"chart","title":"Load","value":"42",
             "samples":[1,2,3],"url":"https://example.com"}
            """#.utf8)
        let chartDocument = try JSONDecoder().decode(JSONWidgetDocument.self, from: chartJSON)
        precondition(chartDocument.samples == [1, 2, 3] && chartDocument.value == "42")
        let detailsJSON = Data(#"""
            {"schemaVersion":1,"template":"stats","title":"Load","value":"42",
             "expanded":{"template":"list","items":[{"title":"Build"}]}}
            """#.utf8)
        let details = try JSONDecoder().decode(JSONWidgetDocument.self, from: detailsJSON)
        precondition(details.detailDocument.template == "list" && details.detailDocument.items?.first?.title == "Build")
        precondition(details.detailDocument.value == "42")
        let profilesJSON = Data(#"""
            {"schemaVersion":1,"template":"stats","title":"Builds","value":"0",
             "profiles":{"dev":{"compact":{"value":"2","url":"https://example.com/dev"},
                                  "expanded":{"template":"list","items":[{"title":"Dev build"}]}},
                         "prod":{"compact":{"value":"8"}}}}
            """#.utf8)
        let profiles = try JSONDecoder().decode(JSONWidgetDocument.self, from: profilesJSON)
        let dev = profiles.resolved(profile: "dev")
        let prod = profiles.resolved(profile: "prod")
        precondition(dev.value == "2" && dev.url == "https://example.com/dev")
        precondition(dev.detailDocument.template == "list" && dev.detailDocument.items?.first?.title == "Dev build")
        precondition(prod.value == "8" && profiles.resolved(profile: nil).value == "0")
        precondition(profiles.resolved(profile: "missing").value == "0")
        let profilesRoundTrip = try JSONDecoder().decode(JSONWidgetDocument.self, from: JSONEncoder().encode(profiles))
        precondition(profilesRoundTrip == profiles)
        let chartRoundTrip = try JSONDecoder().decode(JSONWidgetDocument.self, from: JSONEncoder().encode(chartDocument))
        precondition(chartRoundTrip == chartDocument)
        let controlsJSON = Data(#"""
            {"schemaVersion":1,"template":"controls","title":"Apps",
             "items":[{"title":"Mail","appBundleID":"com.apple.mail"}]}
            """#.utf8)
        let controlsDocument = try JSONDecoder().decode(JSONWidgetDocument.self, from: controlsJSON)
        precondition(controlsDocument.items?.first?.appBundleID == "com.apple.mail")
        let switchJSON = Data(#"""
            {"schemaVersion":1,"template":"controls","title":"Lights",
             "items":[{"id":"light","title":"Lamp","isOn":false,
                       "onURL":"https://example.com/on","offURL":"https://example.com/off"}]}
            """#.utf8)
        let switchDocument = try JSONDecoder().decode(JSONWidgetDocument.self, from: switchJSON)
        precondition(switchDocument.items?.first?.isOn == false)
        precondition(switchDocument.items?.first?.onURL == "https://example.com/on")
        precondition(switchDocument.items?.first?.offURL == "https://example.com/off")
        precondition(JSONWidgetAction.webURL("https://example.com/status") != nil)
        precondition(JSONWidgetAction.webURL("file:///etc/passwd") == nil)
        precondition(JSONWidgetAction.webURL("javascript:alert(1)") == nil)
        precondition(WidgetEndpointAddress.parse("http://localhost:8000/health")?.host == "localhost")
        precondition(WidgetEndpointAddress.parse("https://user:pass@example.com") == nil)
        precondition(WidgetEndpointAddress.parse("file:///etc/passwd") == nil)
        precondition(WidgetEndpointAddress.parse("not a url") == nil)
        let ciURL = WidgetCIAddress.parse("https://ci.example/api/runs")!
        precondition(WidgetCIAddress.credentialMatches(
            ciURL, recorded: "https://ci.example:443", protected: "https://ci.example:443"))
        precondition(!WidgetCIAddress.credentialMatches(
            ciURL, recorded: "https://ci.example:443", protected: "https://other.example:443"))
        precondition(!WidgetCIAddress.credentialMatches(ciURL, recorded: nil, protected: "https://ci.example:443"))
        precondition(WidgetCIAddress.parse("http://ci.example/api/runs") == nil)
        precondition(WidgetCIAddress.parse("https://ci.example/api?token=secret") == nil)
        precondition(WidgetCIAddress.parse("http://127.0.0.1:8080/api") != nil)
        let ghData = Data(#"""
            {"workflow_runs":[{"id":42,"name":"Build","status":"completed","conclusion":"success",
              "html_url":"https://github.com/x/y/actions/runs/42"}]}
            """#.utf8)
        let ghRuns = WidgetCIParser.runs(ghData, provider: .github)
        precondition(ghRuns?.first?.title == "Build" && ghRuns?.first?.status == "success")
        let glData = Data(#"[{"id":9,"ref":"main","status":"running","web_url":"https://gitlab.example/p/9"}]"#.utf8)
        precondition(WidgetCIParser.runs(glData, provider: .gitlab)?.first?.status == "running")
        precondition(WidgetCIParser.runs(Data("{}".utf8), provider: .gitlab) == nil)
        let ssh = WidgetSSHAddress.url(host: "example.org", user: "demo", port: 2222)
        precondition(ssh?.absoluteString == "ssh://demo@example.org:2222")
        precondition(WidgetSSHAddress.url(host: "host; touch /tmp/x", user: nil, port: nil) == nil)
        precondition(WidgetSSHAddress.url(host: "example.org", user: "-bad", port: 22) == nil)
        precondition(WidgetSSHAddress.url(host: "example.org", user: nil, port: 65536) == nil)
        var ciSlot = WidgetSlot.builtin(.cicd)
        ciSlot.settings.ciCredentialID = UUID()
        ciSlot.settings.ciCredentialOrigin = "https://example.com:443"
        ciSlot.settings.ciCredentialRevision = UUID()
        let ciCopy = ciSlot.duplicate()
        precondition(ciCopy.id != ciSlot.id && ciCopy.source == "cicd")
        precondition(ciCopy.settings.ciCredentialID == nil && ciCopy.settings.ciCredentialOrigin == nil)
        precondition(ciCopy.settings.ciCredentialRevision == nil && ciSlot.settings.ciCredentialID != nil)
        var changedCI = ciSlot.settings
        precondition(changedCI.hasSameCICredentialState(as: ciSlot.settings))
        changedCI.ciCredentialRevision = UUID()
        precondition(!changedCI.hasSameCICredentialState(as: ciSlot.settings))
        changedCI = ciSlot.settings
        changedCI.ciURL = "https://different.example/api"
        precondition(!changedCI.hasSameCICredentialState(as: ciSlot.settings))
        precondition(changedCI.hasSameCISecret(as: ciSlot.settings))
        let dockerArgs = WidgetDockerResource.containers.arguments(context: "demo") ?? []
        precondition(dockerArgs == ["--context=demo", "ps", "--all", "--format", "{{json .}}"])
        precondition(WidgetDockerResource.images.arguments(context: "") == nil)
        precondition(WidgetDockerResource.metrics.arguments(context: "demo\n--host=x") == nil)
        let kube = WidgetKubernetesProfile(kubeconfig: "/tmp/kubeconfig", context: "review", namespace: "default")
        let args = WidgetKubernetesQuery.pods.arguments(profile: kube) ?? []
        precondition(args.contains("--context=review") && args.contains("--namespace=default"))
        precondition(args.contains("--kubeconfig=/tmp/kubeconfig") && !args.contains("use-context"))
        let namespaces = WidgetKubernetesQuery.namespaces.arguments(profile: .init(
            kubeconfig: "/tmp/kubeconfig", context: "review", namespace: "")) ?? []
        precondition(namespaces.contains("--context=review") && !namespaces.contains("--namespace="))
        let logs = WidgetKubernetesQuery.logs(pod: "api-123").arguments(profile: kube) ?? []
        precondition(logs.contains("--tail=50") && logs.contains("--limit-bytes=16384"))
        precondition(WidgetKubernetesQuery.logs(pod: "--all").arguments(profile: kube) == nil)
        precondition(WidgetKubernetesQuery.pods.arguments(profile: .init(
            kubeconfig: "/tmp/kubeconfig", context: "", namespace: "default")) == nil)
        precondition(WidgetKubernetesQuery.pods.arguments(profile: .init(
            kubeconfig: "relative", context: "review", namespace: "default")) == nil)
        let invalid = JSONWidgetDocument(
            schemaVersion: 1, template: "unknown", title: "CPU", subtitle: nil, items: nil)
        precondition(invalid.unsupportedReason != nil)
        let jsonFile = WidgetCustomFile(name: "deploy", script: false)
        precondition(jsonFile.slotID == "json:deploy" && jsonFile.fileName == "deploy.widget.json")
        precondition(jsonFile.id == "json:deploy" && WidgetID.jsonName(jsonFile.slotID) == "deploy")
        let scriptFile = WidgetCustomFile(name: "deploy", script: true)
        precondition(scriptFile.slotID == "script:deploy" && scriptFile.fileName == "deploy.widget.js")
        precondition(scriptFile.id == "script:deploy" && WidgetID.scriptName(scriptFile.slotID) == "deploy")
        var weatherSlot = WidgetSlot(id: "weather", span: .compact, settings: .empty)
        precondition(!weatherSlot.hasUserSettings)
        weatherSlot.settings.profileName = "Home"
        precondition(weatherSlot.hasUserSettings)
        precondition(!WidgetSlot.builtin(.git).duplicate().hasUserSettings)
        print("widget layout: passed")
    }
}
