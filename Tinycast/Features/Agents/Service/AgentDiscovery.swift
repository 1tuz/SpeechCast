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
        for backend in ComputerUseBackend.builtIns {
            guard !Task.isCancelled else { break }
            tools[backend] = executableURL(await locate(backend.id))
        }
        return tools
    }

    nonisolated static func scan(_ harnesses: [AgentHarness]) async -> [AgentInstallation] {
        await scan(harnesses, locate: { command, paths in
            await ExecutableLocator.locate(command, extraHomePaths: paths)
        })
    }

    nonisolated static func scan(
        _ harnesses: [AgentHarness],
        locate: @escaping @Sendable (String, [String]) async -> URL?
    ) async -> [AgentInstallation] {
        await withTaskGroup(of: (Int, AgentInstallation).self) { group in
            for (index, harness) in harnesses.enumerated() {
                group.addTask {
                    let paths = harness.command == "kimi" ? [".kimi-code/bin/kimi"] : []
                    async let executable = resolve(harness.command, paths: paths, locate: locate)
                    async let base = locateBase(harness.baseCommand, locate: locate)
                    let (found, foundBase) = await (executable, base)
                    return (index, AgentInstallation(harness: harness, executable: found,
                                                     baseExecutable: foundBase))
                }
            }
            var results: [(Int, AgentInstallation)] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    // An absolute command is checked directly; a bare command goes through the user's shells.
    nonisolated private static func resolve(
        _ command: String, paths: [String],
        locate: @Sendable (String, [String]) async -> URL?
    ) async -> URL? {
        guard !command.isEmpty else { return nil }
        guard !command.hasPrefix("/") else { return executableURL(URL(fileURLWithPath: command)) }
        return executableURL(await locate(command, paths))
    }

    nonisolated private static func locateBase(
        _ command: String?, locate: @Sendable (String, [String]) async -> URL?
    ) async -> URL? {
        guard let command, !command.isEmpty else { return nil }
        return await resolve(command, paths: [], locate: locate)
    }

    nonisolated private static func executableURL(_ url: URL?) -> URL? {
        guard let url, url.isFileURL, FileManager.default.isExecutableFile(atPath: url.path) else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue
        else { return nil }
        return url
    }
}
