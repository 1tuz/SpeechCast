import Foundation

struct VolumeSnapshot: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var freeBytes: Int64
    var totalBytes: Int64
    var isInternal: Bool
}

struct GitRepoSnapshot: Codable, Equatable, Identifiable, Sendable {
    var id: String { path }
    var path: String
    var branch: String
    var dirty: Bool
    var summary: String
}

struct WeatherSnapshot: Codable, Equatable, Sendable {
    var place: String
    var celsius: Double
    var summary: String
    var symbol: String
    var low: Double?
    var high: Double?
    var fetchedAt: Date
}

struct NowPlayingSnapshot: Codable, Equatable, Sendable {
    var title: String
    var artist: String
    var playing: Bool
    var hasItem: Bool
}

enum VolumeProbe {
    static func snapshot() -> [VolumeSnapshot] {
        let keys: [URLResourceKey] = [
            .volumeLocalizedNameKey, .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeIsInternalKey,
            .volumeIsLocalKey, .volumeIsBrowsableKey,
        ]
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            if values.volumeIsLocal == false { return nil }
            let total = Int64(values.volumeTotalCapacity ?? 0)
            guard total > 0 else { return nil }
            let free = Int64(values.volumeAvailableCapacityForImportantUsage ?? 0)
            let name = values.volumeLocalizedName ?? url.lastPathComponent
            return VolumeSnapshot(
                id: url.path, name: name, freeBytes: free, totalBytes: total,
                isInternal: values.volumeIsInternal ?? false)
        }
        .sorted { lhs, rhs in
            if lhs.isInternal != rhs.isInternal { return lhs.isInternal }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}

enum GitProbe {
    /// `git` on a background thread. A missing repo becomes a snapshot with an error summary.
    static func status(paths: [String]) -> [GitRepoSnapshot] {
        paths.map { path in
            let expanded = (path as NSString).expandingTildeInPath
            guard let branch = run(expanded, ["rev-parse", "--abbrev-ref", "HEAD"])?
                .trimmingCharacters(in: .whitespacesAndNewlines), !branch.isEmpty
            else {
                return GitRepoSnapshot(
                    path: path, branch: "—", dirty: false,
                    summary: String(localized: "Not a Git repository"))
            }
            let porcelain = run(expanded, ["status", "--porcelain"]) ?? ""
            let dirty = !porcelain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let summary = dirty
                ? String(localized: "Changes")
                : String(localized: "Clean")
            return GitRepoSnapshot(path: path, branch: branch, dirty: dirty, summary: summary)
        }
    }

    private static func run(_ path: String, _ args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", path] + args
        process.standardError = Pipe()
        let output = Pipe()
        process.standardOutput = output
        do { try process.run() } catch { return nil }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
    }
}

enum WeatherProbe {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.timeoutIntervalForRequest = 8
        return URLSession(configuration: config)
    }()

    static func fetch(place: String) async -> WeatherSnapshot? {
        let trimmed = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let point = await geocode(trimmed) else { return nil }
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        parts?.queryItems = [
            URLQueryItem(name: "latitude", value: String(point.latitude)),
            URLQueryItem(name: "longitude", value: String(point.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "forecast_days", value: "1"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        guard let url = parts?.url, let json = await get(url) else { return nil }
        let current = json["current"] as? [String: Any]
        let daily = json["daily"] as? [String: Any]
        guard let celsius = current?["temperature_2m"] as? Double else { return nil }
        let code = current?["weather_code"] as? Int ?? 0
        let highs = daily?["temperature_2m_max"] as? [Double]
        let lows = daily?["temperature_2m_min"] as? [Double]
        let described = describe(code)
        return WeatherSnapshot(
            place: point.name, celsius: celsius, summary: described.summary, symbol: described.symbol,
            low: lows?.first, high: highs?.first, fetchedAt: Date())
    }

    private struct Point {
        var name: String
        var latitude: Double
        var longitude: Double
    }

    private static func geocode(_ place: String) async -> Point? {
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        parts?.queryItems = [
            URLQueryItem(name: "name", value: place),
            URLQueryItem(name: "count", value: "1"),
        ]
        guard let url = parts?.url, let json = await get(url),
            let results = json["results"] as? [[String: Any]], let first = results.first,
            let latitude = first["latitude"] as? Double, let longitude = first["longitude"] as? Double
        else { return nil }
        let name = first["name"] as? String ?? place
        return Point(name: name, latitude: latitude, longitude: longitude)
    }

    private static func get(_ url: URL) async -> [String: Any]? {
        guard let (data, response) = try? await session.data(from: url),
            let http = response as? HTTPURLResponse, http.statusCode == 200
        else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func describe(_ code: Int) -> (summary: String, symbol: String) {
        switch code {
        case 0: (String(localized: "Clear"), "sun.max")
        case 1, 2: (String(localized: "Partly cloudy"), "cloud.sun")
        case 3: (String(localized: "Cloudy"), "cloud")
        case 45, 48: (String(localized: "Fog"), "cloud.fog")
        case 51, 53, 55, 56, 57: (String(localized: "Drizzle"), "cloud.drizzle")
        case 61, 63, 65, 80, 81, 82: (String(localized: "Rain"), "cloud.rain")
        case 71, 73, 75, 77, 85, 86: (String(localized: "Snow"), "cloud.snow")
        case 95, 96, 99: (String(localized: "Thunderstorm"), "cloud.bolt.rain")
        default: (String(localized: "Weather"), "cloud")
        }
    }
}

enum NowPlayingProbe {
    /// Music.app via AppleScript. `MPMusicPlayerController` is not available on macOS, and other
    /// players have no public system-wide now-playing API.
    static func snapshot() -> NowPlayingSnapshot {
        let source = """
        if application "Music" is running then
          tell application "Music"
            set trackName to name of current track
            set trackArtist to artist of current track
            set playingNow to player state is playing
            return trackName & linefeed & trackArtist & linefeed & (playingNow as text)
          end tell
        end if
        return ""
        """
        guard let output = run(source) else {
            return NowPlayingSnapshot(title: "", artist: "", playing: false, hasItem: false)
        }
        let lines = output.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count >= 3, !lines[0].isEmpty else {
            return NowPlayingSnapshot(title: "", artist: "", playing: false, hasItem: false)
        }
        return NowPlayingSnapshot(
            title: lines[0], artist: lines[1], playing: lines[2] == "true", hasItem: true)
    }

    static func toggle() {
        _ = run("tell application \"Music\" to playpause")
    }

    static func next() {
        _ = run("tell application \"Music\" to next track")
    }

    private static func run(_ source: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        process.standardError = Pipe()
        let output = Pipe()
        process.standardOutput = output
        do { try process.run() } catch { return nil }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
