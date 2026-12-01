import Combine
import CoreLocation
import Foundation
import WeatherKit

@MainActor
final class WeatherService: NSObject, ObservableObject {
    enum Status: Equatable {
        case idle, loading, live, unavailable, needsPermission, denied
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var forecast: WeatherContext?
    @Published private(set) var authorization: CLAuthorizationStatus
    @Published var manualBand: TemperatureFeel? {
        didSet { storeManualBand() }
    }

    private let manager = CLLocationManager()
    private let defaults: UserDefaults
    private var locationContinuation: CheckedContinuation<CLLocation?, Never>?
    private var lastFetch: Date?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        manualBand = loadManualBand()
        if authorization == .notDetermined { status = .needsPermission }
        if authorization == .denied || authorization == .restricted { status = .denied }
    }

    /// The context recommendations should use. A manual band chosen today wins over the forecast.
    var context: WeatherContext {
        if let manualBand {
            var manual = WeatherContext.manual(manualBand)
            if let forecast {
                manual.season = forecast.season
                manual.condition = forecast.condition
                manual.precipitationChance = forecast.precipitationChance
            }
            return manual
        }
        return forecast ?? .unknown()
    }

    var isAuthorized: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }

    func requestAccess() {
        guard authorization == .notDetermined else { return }
        manager.requestWhenInUseAuthorization()
    }

    /// Returns quickly when weather is unavailable so recommendations are never blocked on it.
    @discardableResult
    func refresh(force: Bool = false) async -> WeatherContext? {
        guard isAuthorized else {
            status = authorization == .notDetermined ? .needsPermission : .denied
            return nil
        }
        if !force, let lastFetch, let forecast, Date().timeIntervalSince(lastFetch) < 30 * 60 {
            return forecast
        }
        status = .loading
        let result = await withTaskGroup(of: WeatherContext?.self) { group in
            group.addTask { await self.fetchForecast() }
            group.addTask {
                try? await Task.sleep(for: .seconds(8))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        if let result {
            forecast = result
            lastFetch = .now
            status = .live
        } else {
            status = .unavailable
        }
        return result
    }

    private func fetchForecast() async -> WeatherContext? {
        guard let location = await currentLocation() else { return nil }
        do {
            let (current, daily) = try await WeatherKit.WeatherService.shared.weather(
                for: location,
                including: .current, .daily
            )
            let today = daily.forecast.first
            let feels = current.apparentTemperature.converted(to: .celsius).value
            let temperature = current.temperature.converted(to: .celsius).value
            let high = today?.highTemperature.converted(to: .celsius).value
            let low = today?.lowTemperature.converted(to: .celsius).value
            let daytime = [feels, high.map { ($0 + feels) / 2 }].compactMap { $0 }.reduce(0, +) / Double(high == nil ? 1 : 2)
            return WeatherContext(
                band: TemperatureFeel.from(celsius: daytime),
                season: .current(for: .now, southern: location.coordinate.latitude < 0),
                isManual: false,
                temperatureC: temperature,
                feelsLikeC: feels,
                highC: high,
                lowC: low,
                precipitationChance: today?.precipitationChance,
                windKph: current.wind.speed.converted(to: .kilometersPerHour).value,
                condition: current.condition.description
            )
        } catch {
            return nil
        }
    }

    private func currentLocation() async -> CLLocation? {
        if let recent = manager.location, Date().timeIntervalSince(recent.timestamp) < 60 * 60 {
            return recent
        }
        guard locationContinuation == nil else { return manager.location }
        return await withCheckedContinuation { continuation in
            locationContinuation = continuation
            manager.requestLocation()
        }
    }

    private func resolveLocation(_ location: CLLocation?) {
        locationContinuation?.resume(returning: location)
        locationContinuation = nil
    }

    private func storeManualBand() {
        if let manualBand {
            defaults.set("\(DailyKey.day())|\(manualBand.rawValue)", forKey: Keys.manual)
        } else {
            defaults.removeObject(forKey: Keys.manual)
        }
    }

    private func loadManualBand() -> TemperatureFeel? {
        guard let stored = defaults.string(forKey: Keys.manual) else { return nil }
        let parts = stored.split(separator: "|").map(String.init)
        guard parts.count == 2, parts[0] == DailyKey.day() else { return nil }
        return TemperatureFeel(rawValue: parts[1])
    }

    private enum Keys {
        static let manual = "rotation.weather.manualBand"
    }
}

extension WeatherService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            switch status {
            case .notDetermined: self.status = .needsPermission
            case .denied, .restricted: self.status = .denied
            default: if self.status == .needsPermission || self.status == .denied { self.status = .idle }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in self.resolveLocation(location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.resolveLocation(nil) }
    }
}

extension WeatherContext {
    var summary: String {
        var parts: [String] = []
        if let feelsLikeC {
            parts.append(Self.format(feelsLikeC))
        }
        if let condition, !condition.isEmpty { parts.append(condition) }
        if let highC, let lowC {
            parts.append("H \(Self.format(highC)) · L \(Self.format(lowC))")
        }
        if let precipitationChance, precipitationChance >= 0.2 {
            parts.append("\(Int((precipitationChance * 100).rounded()))% rain")
        }
        if parts.isEmpty || isManual { return "\(band.title) · \(season.title)" }
        return parts.joined(separator: " · ")
    }

    static func format(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .narrow, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))))
    }
}
