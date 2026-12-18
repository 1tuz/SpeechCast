import AppKit

struct AgentInstallation: Identifiable, Equatable, Sendable {
    let harness: AgentHarness
    let executable: URL?
    let baseExecutable: URL?
    var id: String { harness.id }
}

enum AgentDiscovery {
    nonisolated static func computerTools(
        locate: @Sendable (String) async -> URL? = { await ExecutableLocator.locate($0) }
    ) async -> [ComputerUseBackend: URL] {
        var tools: [ComputerUseBackend: URL] = [:]
        for backend in ComputerUseBackend.allCases {
            guard !Task.isCancelled else { break }
            tools[backend] = executableURL(await locate(backend.rawValue))
        }
        return tools
    }

    nonisolated static func scan() async -> [AgentInstallation] {
        let app = await MainActor.run { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "dev.zcode.app") }
        return await scan(locate: { command, paths in
            await ExecutableLocator.locate(command, extraHomePaths: paths)
        }, zcodeApp: app)
    }

    nonisolated static func scan(
        locate: @escaping @Sendable (String, [String]) async -> URL?, zcodeApp: URL?
    ) async -> [AgentInstallation] {
        await withTaskGroup(of: (Int, AgentInstallation).self) { group in
            for (index, harness) in AgentHarness.allCases.enumerated() {
                group.addTask {
                    if harness == .zcode {
                        let app = zcodeApp.flatMap(validZCodeApp)
                        return (index, AgentInstallation(harness: harness, executable: nil, baseExecutable: app))
                    }
                    let paths = harness == .kimi ? [".kimi-code/bin/kimi"] : []
                    async let executable = locate(harness.command, paths)
                    async let base = locateBase(harness.baseCommand, locate: locate)
                    let (found, foundBase) = await (executable, base)
                    return (index, AgentInstallation(harness: harness, executable: executableURL(found),
                                                     baseExecutable: executableURL(foundBase)))
                }
            }
            var results: [(Int, AgentInstallation)] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    nonisolated private static func locateBase(
        _ command: String?, locate: @Sendable (String, [String]) async -> URL?
    ) async -> URL? {
        guard let command else { return nil }
        return await locate(command, [])
    }

    nonisolated private static func executableURL(_ url: URL?) -> URL? {
        guard let url, url.isFileURL, FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue
        else { return nil }
        return url
    }

    nonisolated private static func validZCodeApp(_ url: URL) -> URL? {
        guard let bundle = Bundle(url: url), bundle.bundleIdentifier == "dev.zcode.app",
              executableURL(bundle.executableURL) != nil else { return nil }
        return url
    }
}
