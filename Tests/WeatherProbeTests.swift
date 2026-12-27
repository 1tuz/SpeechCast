import Foundation

@main
struct WeatherProbeTests {
    static func main() throws {
        for place in ["Ессентуки", "ессентуки"] {
            guard let url = WeatherProbe.geocodingURL(place),
                  let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
                preconditionFailure("Missing geocoding query")
            }
            precondition(query.contains(URLQueryItem(name: "name", value: place)))
            precondition(query.contains(URLQueryItem(name: "language", value: "ru")))
        }
        precondition(WeatherProbe.geocodingURL("Paris")?.query?.contains("language=ru") == false)
        let json: [String: Any] = [
            "timezone": "Europe/Paris", "current": ["temperature_2m": 12.0, "weather_code": 0],
            "daily": ["time": [0.0], "temperature_2m_min": [4.0], "temperature_2m_max": [14.0],
                      "weather_code": [3]] as [String: Any],
            "hourly": ["time": (0..<9).map { Double($0 * 3600) },
                       "temperature_2m": Array(repeating: 12.0, count: 9),
                       "weather_code": Array(repeating: 0, count: 9)] as [String: Any],
        ]
        let result = WeatherProbe.snapshot(json, place: "Paris", now: Date(timeIntervalSince1970: 3601))!
        precondition(result.daily.count == 1 && result.daily[0].low == 4)
        precondition(result.hourly.count == 6 && result.hourly[0].date.timeIntervalSince1970 == 7200)
        precondition(result.timeZoneIdentifier == "Europe/Paris")
        let old = Data(#"{"place":"Paris","celsius":12,"summary":"Clear","symbol":"sun.max","fetchedAt":0}"#.utf8)
        let cached = try JSONDecoder().decode(WeatherSnapshot.self, from: old)
        precondition(cached.daily.isEmpty && cached.hourly.isEmpty)
        let settings = try WidgetSlotSettings.empty.replacingJSON(
            #"{"weatherPlace":"Ессентуки","weatherForecast":"hourly","header":"title"}"#)
        precondition(settings?.weatherForecast == .hourly && settings?.header == .title)
        let roundTrip = try WidgetSlotSettings.empty.replacingJSON(settings!.editableJSON())
        precondition(roundTrip == settings)
    }
}
