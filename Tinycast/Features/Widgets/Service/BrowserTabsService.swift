import AppKit
import Foundation

struct BrowserTab: Identifiable, Decodable, Sendable {
    var browser: String
    var processID: Int32
    var windowID: Int
    var index: Int
    var title: String
    var url: String
    var id: String { "\(browser)-\(processID)-\(windowID)-\(index)" }
}

struct BrowserInstance: Sendable {
    var bundleID: String
    var processID: Int32
}

enum BrowserTabsService {
    static let bundleIDs = [
        "com.apple.Safari", "com.google.Chrome", "com.brave.Browser",
        "com.microsoft.edgemac", "company.thebrowser.Browser", "com.vivaldi.Vivaldi",
    ]

    @MainActor static func running() -> [BrowserInstance] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard let id = app.bundleIdentifier, bundleIDs.contains(id), !app.isTerminated else { return nil }
            return BrowserInstance(bundleID: id, processID: app.processIdentifier)
        }
    }

    static func load(_ instances: [BrowserInstance]) -> (tabs: [BrowserTab], failures: Int) {
        var tabs: [BrowserTab] = []
        var failures = 0
        for instance in instances where !Task<Never, Never>.isCancelled {
            let result = KubernetesCommandRunner.run(executable: "/usr/bin/osascript", arguments: [
                "-l", "JavaScript", "-e", listScript, instance.bundleID, String(instance.processID),
            ])
            guard case .success(let data) = result,
                  let rows = try? JSONDecoder().decode([BrowserTab].self, from: data) else {
                failures += 1
                continue
            }
            tabs.append(contentsOf: rows)
        }
        return (Array(tabs.prefix(1000)), failures)
    }

    static func activate(_ tab: BrowserTab) -> Bool {
        guard bundleIDs.contains(tab.browser), tab.index > 0,
              let data = try? JSONEncoder().encode(Activation(tab: tab)),
              let json = String(data: data, encoding: .utf8) else { return false }
        let result = KubernetesCommandRunner.run(executable: "/usr/bin/osascript", arguments: [
            "-l", "JavaScript", "-e", activationScript, json,
        ])
        guard case .success(let output) = result else { return false }
        return String(data: output, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) == "true"
    }

    private struct Activation: Encodable {
        var browser: String
        var windowID: Int
        var index: Int
        var url: String
        init(tab: BrowserTab) {
            browser = tab.browser
            windowID = tab.windowID
            index = tab.index
            url = tab.url
        }
    }

    private static let listScript = #"""
    function run(argv) {
      const id = argv[0], pid = Number(argv[1]);
      const app = Application(id);
      if (!app.running()) return '[]';
      const safari = id === 'com.apple.Safari', rows = [];
      for (const win of app.windows()) {
        const wid = win.id(), tabs = win.tabs();
        for (let i = 0; i < tabs.length && rows.length < 1000; i++) {
          try {
            rows.push({browser:id, processID:pid, windowID:wid, index:i + 1,
              title:String(safari ? tabs[i].name() : tabs[i].title()), url:String(tabs[i].url())});
          } catch (_) {}
        }
      }
      return JSON.stringify(rows);
    }
    """#

    private static let activationScript = #"""
    function run(argv) {
      const item = JSON.parse(argv[0]), app = Application(item.browser);
      if (!app.running()) return 'false';
      for (const win of app.windows()) {
        if (win.id() !== item.windowID) continue;
        const tabs = win.tabs();
        if (item.index > tabs.length || String(tabs[item.index - 1].url()) !== item.url) return 'false';
        if (item.browser === 'com.apple.Safari') win.currentTab = tabs[item.index - 1];
        else win.activeTabIndex = item.index;
        win.index = 1;
        app.activate();
        return 'true';
      }
      return 'false';
    }
    """#
}

enum BrowserFavicons {
    static func origin(_ address: String) -> String? {
        guard let source = URLComponents(string: address),
              let scheme = source.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = source.host, !host.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.port = source.port
        return components.string
    }

    @concurrent static func fetch(
        _ origins: [String], onIcon: @escaping @MainActor @Sendable (String, Data) -> Void
    ) async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 3
        configuration.timeoutIntervalForResource = 5
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        for origin in origins.prefix(100) {
            guard !Task.isCancelled, let url = URL(string: origin + "/favicon.ico") else { break }
            do {
                var request = URLRequest(url: url)
                request.httpShouldHandleCookies = false
                let (bytes, response) = try await session.bytes(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      response.expectedContentLength <= 256 * 1024 else { continue }
                var data = Data()
                for try await byte in bytes {
                    guard data.count < 256 * 1024 else { break }
                    data.append(byte)
                }
                if !data.isEmpty, data.count < 256 * 1024 { await onIcon(origin, data) }
            } catch { continue }
        }
    }
}
