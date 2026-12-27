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

struct WeatherDay: Codable, Equatable, Sendable {
    var date: Date
    var low: Double
    var high: Double
    var summary: String
    var symbol: String
}

struct WeatherHour: Codable, Equatable, Sendable {
    var date: Date
    var celsius: Double
    var summary: String
    var symbol: String
}

struct WeatherSnapshot: Codable, Equatable, Sendable {
    var place: String
    var celsius: Double
    var summary: String
    var symbol: String
    var low: Double?
    var high: Double?
    var fetchedAt: Date
    var daily: [WeatherDay] = []
    var hourly: [WeatherHour] = []
    var timeZoneIdentifier: String?
}

extension WeatherSnapshot {
    private enum CodingKeys: String, CodingKey {
        case place, celsius, summary, symbol, low, high, fetchedAt, daily, hourly, timeZoneIdentifier
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        place = try values.decode(String.self, forKey: .place)
        celsius = try values.decode(Double.self, forKey: .celsius)
        summary = try values.decode(String.self, forKey: .summary)
        symbol = try values.decode(String.self, forKey: .symbol)
        low = try values.decodeIfPresent(Double.self, forKey: .low)
        high = try values.decodeIfPresent(Double.self, forKey: .high)
        fetchedAt = try values.decode(Date.self, forKey: .fetchedAt)
        daily = try values.decodeIfPresent([WeatherDay].self, forKey: .daily) ?? []
        hourly = try values.decodeIfPresent([WeatherHour].self, forKey: .hourly) ?? []
        timeZoneIdentifier = try values.decodeIfPresent(String.self, forKey: .timeZoneIdentifier)
    }
}

struct NowPlayingSnapshot: Codable, Equatable, Sendable {
    var title: String
    var artist: String
    var playing: Bool
    var hasItem: Bool
    var appName: String = ""
    var accessibilityRequired: Bool?
    var metadataUnavailable: Bool?
    var elapsed: Double?
    var duration: Double?
    var canSeek: Bool?
    var trackID: String?
    var quickTimeWindow: Int?
    var quickTimeAccessRequired: Bool?

    func sameTrack(as other: Self) -> Bool {
        hasItem && other.hasItem && title == other.title && artist == other.artist
            && appName == other.appName && duration == other.duration && trackID == other.trackID
            && quickTimeWindow == other.quickTimeWindow
    }

    static func position(elapsed: Double?, duration: Double?, rate: Double?, timestamp: Date?, now: Date) -> Double? {
        guard let elapsed, elapsed.isFinite, elapsed >= 0,
              let duration, duration.isFinite, duration > 0, duration < Double(Int.max) else { return nil }
        var result = elapsed
        if let rate, rate.isFinite, rate >= 0, let timestamp {
            let age = now.timeIntervalSince(timestamp)
            if age.isFinite, age >= 0 { result += age * rate }
        }
        guard result.isFinite else { return nil }
        return min(result, duration)
    }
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
        var snapshots: [GitRepoSnapshot] = []
        for path in paths {
            guard !Task<Never, Never>.isCancelled else { break }
            let expanded = (path as NSString).expandingTildeInPath
            guard let branch = run(expanded, ["rev-parse", "--abbrev-ref", "HEAD"])?
                .trimmingCharacters(in: .whitespacesAndNewlines), !branch.isEmpty
            else {
                snapshots.append(GitRepoSnapshot(
                    path: path, branch: "—", dirty: false,
                    summary: String(localized: "Not a Git repository")))
                continue
            }
            guard let porcelain = run(expanded, ["status", "--porcelain"]) else {
                snapshots.append(GitRepoSnapshot(
                    path: path, branch: branch, dirty: false,
                    summary: String(localized: "Unavailable")))
                continue
            }
            let dirty = !porcelain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let summary = dirty
                ? String(localized: "Changes")
                : String(localized: "Clean")
            snapshots.append(GitRepoSnapshot(path: path, branch: branch, dirty: dirty, summary: summary))
        }
        return snapshots
    }

    private static func run(_ path: String, _ args: [String]) -> String? {
        let result = KubernetesCommandRunner.run(
            executable: "/usr/bin/git", arguments: ["--no-optional-locks", "-C", path] + args)
        guard case .success(let output) = result else { return nil }
        return String(data: output, encoding: .utf8)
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
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min,weather_code"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code"),
            URLQueryItem(name: "forecast_days", value: "5"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
            URLQueryItem(name: "timezone", value: "auto"),
        ]
        guard let url = parts?.url, let json = await get(url) else { return nil }
        return snapshot(json, place: point.name, now: Date())
    }

    static func snapshot(_ json: [String: Any], place: String, now: Date) -> WeatherSnapshot? {
        let current = json["current"] as? [String: Any]
        let daily = json["daily"] as? [String: Any]
        guard let celsius = current?["temperature_2m"] as? Double else { return nil }
        let code = current?["weather_code"] as? Int ?? 0
        let highs = daily?["temperature_2m_max"] as? [Double]
        let lows = daily?["temperature_2m_min"] as? [Double]
        let described = describe(code)
        let dayTimes = daily?["time"] as? [Double] ?? []
        let dayCodes = daily?["weather_code"] as? [Int] ?? []
        let dayForecast: [WeatherDay] = dayTimes.indices.compactMap { index in
            guard let lows, let highs, index < lows.count, index < highs.count, index < dayCodes.count else { return nil }
            let description = describe(dayCodes[index])
            return WeatherDay(date: Date(timeIntervalSince1970: dayTimes[index]), low: lows[index],
                              high: highs[index], summary: description.summary, symbol: description.symbol)
        }
        let hourly = json["hourly"] as? [String: Any]
        let hourTimes = hourly?["time"] as? [Double] ?? []
        let temperatures = hourly?["temperature_2m"] as? [Double] ?? []
        let hourCodes = hourly?["weather_code"] as? [Int] ?? []
        let hourForecast: [WeatherHour] = Array(hourTimes.indices.compactMap { index in
            guard index < temperatures.count, index < hourCodes.count,
                  hourTimes[index] >= now.timeIntervalSince1970 else { return nil }
            let description = describe(hourCodes[index])
            return WeatherHour(date: Date(timeIntervalSince1970: hourTimes[index]), celsius: temperatures[index],
                               summary: description.summary, symbol: description.symbol)
        }.prefix(6))
        return WeatherSnapshot(
            place: place, celsius: celsius, summary: described.summary, symbol: described.symbol,
            low: lows?.first, high: highs?.first, fetchedAt: now, daily: dayForecast, hourly: hourForecast,
            timeZoneIdentifier: json["timezone"] as? String)
    }

    private struct Point {
        var name: String
        var latitude: Double
        var longitude: Double
    }

    static func geocodingURL(_ place: String) -> URL? {
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        parts?.queryItems = [
            URLQueryItem(name: "name", value: place),
            URLQueryItem(name: "count", value: "1"),
        ]
        // Open-Meteo indexes translated place names under their search language.
        if place.range(of: #"\p{Cyrillic}"#, options: .regularExpression) != nil {
            parts?.queryItems?.append(URLQueryItem(name: "language", value: "ru"))
        }
        return parts?.url
    }

    static func suggestions(_ place: String) async -> [String] {
        guard let url = geocodingURL(place), var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return []
        }
        parts.queryItems?.removeAll { $0.name == "count" }
        parts.queryItems?.append(URLQueryItem(name: "count", value: "5"))
        guard let url = parts.url, let json = await get(url), let results = json["results"] as? [[String: Any]] else {
            return []
        }
        return Array(Set(results.compactMap { $0["name"] as? String })).sorted()
    }

    private static func geocode(_ place: String) async -> Point? {
        guard let url = geocodingURL(place), let json = await get(url),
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
    static func snapshot() -> NowPlayingSnapshot { MediaRemoteNowPlaying.capture() }

    static func toggle(_ track: NowPlayingSnapshot) {
        if track.quickTimeWindow != nil { QuickTimeNowPlaying.control(track) }
        else { _ = MediaRemoteNowPlaying.togglePlayPause() }
    }

    static func next() { _ = MediaRemoteNowPlaying.nextTrack() }

    static func previous() { _ = MediaRemoteNowPlaying.previousTrack() }

    static func seek(_ seconds: Double) { MediaRemoteNowPlaying.seek(seconds) }
}

/// A HEAD check never reads a response body or persists a URL, header or response content.
struct EndpointSnapshot: Equatable, Sendable {
    var statusCode: Int?
    var elapsed: TimeInterval
    var checkedAt: Date
    var succeeded: Bool
}

enum EndpointProbe {
    static func check(_ url: URL) async -> EndpointSnapshot {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 8
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        let started = Date()
        do {
            let (_, response) = try await session.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode
            return EndpointSnapshot(statusCode: code, elapsed: Date().timeIntervalSince(started),
                                    checkedAt: Date(), succeeded: code.map { (200..<400).contains($0) } ?? false)
        } catch {
            return EndpointSnapshot(statusCode: nil, elapsed: Date().timeIntervalSince(started),
                                    checkedAt: Date(), succeeded: false)
        }
    }
}

struct WidgetCISnapshot: Sendable {
    var runs: [WidgetCIRun]
    var error: String?
}

/// Authenticated CI requests never follow a redirect to another origin (or any redirect).
private final class WidgetCINoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

enum WidgetCIProbe {
    static func fetch(url: URL, provider: WidgetCIProvider, token: String?) async -> WidgetCISnapshot {
        if token != nil && url.scheme?.lowercased() != "https" {
            return .init(runs: [], error: String(localized: "CI tokens require HTTPS"))
        }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "per_page", value: "5")]
        guard let apiURL = components?.url else {
            return .init(runs: [], error: String(localized: "Invalid CI address"))
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 10
        let session = URLSession(configuration: configuration, delegate: WidgetCINoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: apiURL)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("SpeechCast", forHTTPHeaderField: "User-Agent")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else {
                return .init(runs: [], error: String(localized: "Unable to read CI runs"))
            }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 256 * 1024 else {
                    return .init(runs: [], error: String(localized: "Response is too large"))
                }
                data.append(byte)
            }
            guard let runs = WidgetCIParser.runs(data, provider: provider) else {
                return .init(runs: [], error: String(localized: "Invalid CI response"))
            }
            return .init(runs: runs, error: nil)
        } catch {
            return .init(runs: [], error: String(localized: "Unable to read CI runs"))
        }
    }
}
