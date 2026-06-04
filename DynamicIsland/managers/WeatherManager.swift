import CoreLocation
import Foundation

// MARK: - Weather Condition

struct WeatherCondition: Equatable {
    let cloudCover: Double      // 0...100 (%)
    let windSpeed: Double       // km/h
    let weatherCode: Int        // WMO weather code
    let isDay: Bool

    /// Cloud opacity multiplier: 0.4 (clear) → 1.3 (overcast)
    var cloudOpacityMultiplier: Double {
        0.4 + (cloudCover / 100.0) * 0.9
    }

    /// Cloud drift duration in seconds: 25s (calm) → 8s (gusty)
    var driftDuration: Double {
        max(8, 25 - windSpeed * 0.5)
    }

    /// Sky dimming for precipitation/storms (0 = none, 0.25 = heavy)
    var skyDimming: Double {
        switch weatherCode {
        case 0...3: return 0            // clear to overcast
        case 45, 48: return 0.08        // fog
        case 51...57: return 0.10       // drizzle
        case 61...67: return 0.15       // rain
        case 71...77: return 0.12       // snow
        case 80...82: return 0.18       // rain showers
        case 95...99: return 0.25       // thunderstorm
        default: return 0
        }
    }
}

// MARK: - Open-Meteo API Response

private struct OpenMeteoResponse: Decodable {
    let current: CurrentWeather

    struct CurrentWeather: Decodable {
        let weather_code: Int
        let cloud_cover: Double
        let wind_speed_10m: Double
        let is_day: Int
    }
}

// MARK: - Weather Manager

@Observable
@MainActor
final class WeatherManager: NSObject, CLLocationManagerDelegate {
    static let shared = WeatherManager()

    var current: WeatherCondition?

    private let locationManager = CLLocationManager()
    private var refreshTask: Task<Void, Never>?
    private var lastLocation: CLLocation?
    private let refreshInterval: TimeInterval = 900 // 15 minutes

    private override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func startMonitoring() {
        guard refreshTask == nil else { return }
        print("[WeatherManager] Starting — auth status: \(locationManager.authorizationStatus.rawValue)")
        locationManager.requestWhenInUseAuthorization()

        // If we already have a location, fetch immediately
        if let location = lastLocation {
            Task { await fetchWeather(for: location) }
        } else {
            locationManager.requestLocation()
        }

        // Schedule periodic refresh
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self?.refreshInterval ?? 900))
                guard !Task.isCancelled else { break }
                if let location = await self?.lastLocation {
                    await self?.fetchWeather(for: location)
                } else {
                    await MainActor.run { self?.locationManager.requestLocation() }
                }
            }
        }
    }

    func stopMonitoring() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            lastLocation = location
            await fetchWeather(for: location)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("[WeatherManager] Location error: \(error.localizedDescription)")
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            switch manager.authorizationStatus {
            case .authorizedAlways, .authorized:
                manager.requestLocation()
            default:
                break
            }
        }
    }

    // MARK: - Fetch Weather

    private func fetchWeather(for location: CLLocation) async {
        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude
        let urlString = "https://api.open-meteo.com/v1/forecast"
            + "?latitude=\(lat)&longitude=\(lon)"
            + "&current=weather_code,cloud_cover,wind_speed_10m,is_day"
            + "&timezone=auto&format=json"

        guard let url = URL(string: urlString) else { return }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let response = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
            let condition = WeatherCondition(
                cloudCover: response.current.cloud_cover,
                windSpeed: response.current.wind_speed_10m,
                weatherCode: response.current.weather_code,
                isDay: response.current.is_day != 0
            )
            current = condition
            print("[WeatherManager] Weather updated — cloud: \(condition.cloudCover)%, wind: \(condition.windSpeed)km/h, code: \(condition.weatherCode)")
        } catch {
            print("[WeatherManager] Fetch failed: \(error.localizedDescription)")
        }
    }
}
