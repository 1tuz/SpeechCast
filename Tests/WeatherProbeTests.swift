import Foundation

@main
struct WeatherProbeTests {
    static func main() {
        for place in ["Ессентуки", "ессентуки"] {
            guard let url = WeatherProbe.geocodingURL(place),
                  let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
                preconditionFailure("Missing geocoding query")
            }
            precondition(query.contains(URLQueryItem(name: "name", value: place)))
            precondition(query.contains(URLQueryItem(name: "language", value: "ru")))
        }
        precondition(WeatherProbe.geocodingURL("Paris")?.query?.contains("language=ru") == false)
    }
}
