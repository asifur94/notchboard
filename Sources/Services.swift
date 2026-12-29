import AppKit
import Combine
import EventKit
import SwiftUI

// MARK: - Calendar

struct AgendaEvent: Identifiable, Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var color: Color
}

@MainActor
final class AgendaService: ObservableObject {
    @Published private(set) var events: [AgendaEvent] = []
    @Published private(set) var allowed = false

    var onAlert: (Peek) -> Void = { _ in }

    private let store = EKEventStore()
    private var announced = Set<String>()
    private var bag = Set<AnyCancellable>()

    func start() {
        requestAccess()
        NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.reload() }
            .store(in: &bag)
        Timer.publish(every: 30, tolerance: 5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.reload() }
            .store(in: &bag)
    }

    /// First event that starts within ten minutes.
    func upcoming(at date: Date) -> AgendaEvent? {
        events.first { !$0.allDay && $0.start > date && $0.start.timeIntervalSince(date) <= 600 }
    }

    private func requestAccess() {
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { [weak self] _, _ in
                Task { @MainActor in self?.reload() }
            }
        } else {
            store.requestAccess(to: .event) { [weak self] _, _ in
                Task { @MainActor in self?.reload() }
            }
        }
    }

    private func reload() {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) {
            allowed = status == .fullAccess
        } else {
            allowed = status == .authorized
        }
        guard allowed else { events = []; return }

        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        guard let end = Calendar.current.date(byAdding: .day, value: 2, to: today) else { return }
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        let found = store.events(matching: predicate)
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
        events = found.map { event in
            let start: Date = event.startDate
            let finish: Date = event.endDate
            let title: String = event.title ?? "Untitled"
            let color: NSColor = event.calendar?.color ?? NSColor.systemBlue
            return AgendaEvent(
                id: "\(event.eventIdentifier ?? title)-\(start.timeIntervalSince1970)",
                title: title,
                start: start,
                end: finish,
                allDay: event.isAllDay,
                color: Color(nsColor: color)
            )
        }
        if let next = upcoming(at: now), !announced.contains(next.id) {
            announced.insert(next.id)
            let minutes = max(1, Int((next.start.timeIntervalSince(now) / 60).rounded(.up)))
            let time = next.start.formatted(date: .omitted, time: .shortened)
            onAlert(Peek(icon: "calendar", title: next.title, detail: "Starts at \(time)", value: "\(minutes) min", color: next.color))
        }
    }
}

// MARK: - Weather (Open-Meteo, no key needed)

struct WeatherHour: Equatable, Identifiable {
    var id: Int { hour }
    var hour: Int
    var celsius: Double
    var code: Int
    var isDay: Bool
}

/// Maps an Open-Meteo weather code to an SF Symbol.
func weatherIcon(_ code: Int, day: Bool) -> String {
    switch code {
    case 0, 1: return day ? "sun.max.fill" : "moon.stars.fill"
    case 2: return day ? "cloud.sun.fill" : "cloud.moon.fill"
    case 3: return "cloud.fill"
    case 45, 48: return "cloud.fog.fill"
    case 51...57: return "cloud.drizzle.fill"
    case 61...67, 80...82: return "cloud.rain.fill"
    case 71...77, 85, 86: return "cloud.snow.fill"
    case 95...99: return "cloud.bolt.rain.fill"
    default: return "cloud.fill"
    }
}

struct WeatherNow: Equatable {
    var place: String
    var celsius: Double
    var high: Double
    var low: Double
    var code: Int
    var isDay: Bool
    var hours: [WeatherHour]

    var icon: String { weatherIcon(code, day: isDay) }

    var summary: String {
        switch code {
        case 0, 1: return "Clear"
        case 2: return "Partly cloudy"
        case 3: return "Cloudy"
        case 45, 48: return "Fog"
        case 51...57: return "Drizzle"
        case 61...67, 80...82: return "Rain"
        case 71...77, 85, 86: return "Snow"
        case 95...99: return "Thunderstorm"
        default: return "Cloudy"
        }
    }
}

private struct GeoReply: Decodable {
    struct Place: Decodable { let name: String; let latitude: Double; let longitude: Double }
    let results: [Place]?
}

private struct ForecastReply: Decodable {
    struct Current: Decodable { let temperature_2m: Double; let weather_code: Int; let is_day: Int }
    struct Daily: Decodable { let temperature_2m_max: [Double]; let temperature_2m_min: [Double] }
    struct Hourly: Decodable { let time: [String]; let temperature_2m: [Double]; let weather_code: [Int]; let is_day: [Int] }
    let current: Current
    let daily: Daily
    let hourly: Hourly?
}

/// Network access in one place: HTTPS only, no cookies or cache on disk,
/// short timeouts and a size cap, so a bad reply cannot hang or bloat the app.
enum Net {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    enum Failure: Error { case notAllowed, badReply, tooBig }

    static func data(from url: URL, maxBytes: Int = 2_000_000) async throws -> Data {
        guard url.scheme == "https" else { throw Failure.notAllowed }
        var request = URLRequest(url: url)
        request.setValue("NotchBoard", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw Failure.badReply }
        guard data.count <= maxBytes else { throw Failure.tooBig }
        return data
    }
}

@MainActor
final class WeatherService: ObservableObject {
    @Published private(set) var now: WeatherNow?
    @Published private(set) var error: String?

    private var city = ""
    private var request = 0
    private var bag = Set<AnyCancellable>()

    func start(city: String) {
        self.city = city
        Timer.publish(every: 1200, tolerance: 60, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.reload() }
            .store(in: &bag)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .delay(for: .seconds(8), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.reload() }
            .store(in: &bag)
    }

    func load(city: String) {
        self.city = city
        reload()
    }

    private func reload() {
        let name = String(city.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard !name.isEmpty else { now = nil; return }
        request += 1
        let id = request
        Task { [weak self] in
            do {
                let result = try await fetchWeather(city: name)
                guard let self = self, self.request == id else { return }
                if let result = result {
                    self.now = result
                    self.error = nil
                } else {
                    self.now = nil
                    self.error = "City not found. Check the spelling."
                }
            } catch {
                guard let self = self, self.request == id else { return }
                self.error = "Weather could not load. It will try again later."
            }
        }
    }
}

private func fetchWeather(city: String) async throws -> WeatherNow? {
    var geo = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
    geo.queryItems = [
        URLQueryItem(name: "name", value: city),
        URLQueryItem(name: "count", value: "1"),
    ]
    guard let geoURL = geo.url else { return nil }
    let geoData = try await Net.data(from: geoURL)
    guard let place = try JSONDecoder().decode(GeoReply.self, from: geoData).results?.first else { return nil }

    var forecast = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
    forecast.queryItems = [
        URLQueryItem(name: "latitude", value: String(place.latitude)),
        URLQueryItem(name: "longitude", value: String(place.longitude)),
        URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
        URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
        URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day"),
        URLQueryItem(name: "forecast_hours", value: "9"),
        URLQueryItem(name: "timezone", value: "auto"),
        URLQueryItem(name: "forecast_days", value: "1"),
    ]
    guard let forecastURL = forecast.url else { return nil }
    let data = try await Net.data(from: forecastURL)
    let reply = try JSONDecoder().decode(ForecastReply.self, from: data)
    var hours: [WeatherHour] = []
    if let hourly = reply.hourly {
        let count = min(hourly.time.count, hourly.temperature_2m.count, hourly.weather_code.count, hourly.is_day.count)
        for index in 0..<count {
            // Times look like 2027-01-06T14:00 in the city's own time zone.
            let stamp = hourly.time[index]
            guard let tIndex = stamp.firstIndex(of: "T"),
                  let hour = Int(stamp[stamp.index(after: tIndex)...].prefix(2)) else { continue }
            hours.append(WeatherHour(hour: hour, celsius: hourly.temperature_2m[index],
                                     code: hourly.weather_code[index], isDay: hourly.is_day[index] == 1))
        }
    }
    return WeatherNow(
        place: place.name,
        celsius: reply.current.temperature_2m,
        high: reply.daily.temperature_2m_max.first ?? reply.current.temperature_2m,
        low: reply.daily.temperature_2m_min.first ?? reply.current.temperature_2m,
        code: reply.current.weather_code,
        isDay: reply.current.is_day == 1,
        hours: hours
    )
}

// MARK: - Timer

@MainActor
final class TimerService: ObservableObject {
    @Published private(set) var remaining = 0
    @Published private(set) var running = false
    /// Length of the timer that is running, for the ring.
    @Published private(set) var total = 0

    var onAlert: (Peek) -> Void = { _ in }
    var active: Bool { remaining > 0 }

    private var endDate = Date()
    private var ticker: AnyCancellable?

    var text: String {
        let hours = remaining / 3600
        let minutes = remaining % 3600 / 60
        let seconds = remaining % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, seconds) }
        return String(format: "%d:%02d", minutes, seconds)
    }

    var fraction: Double { total > 0 ? Double(remaining) / Double(total) : 0 }
    var endsAt: Date { Date().addingTimeInterval(Double(remaining)) }

    /// Starts a fresh timer of this length.
    func start(minutes: Int) {
        pause()
        remaining = minutes * 60
        total = remaining
        resume()
    }

    func toggle() {
        if running { pause() } else { resume() }
    }

    func cancel() {
        pause()
        remaining = 0
        total = 0
    }

    private func pause() {
        running = false
        ticker = nil
    }

    private func resume() {
        guard remaining > 0 else { return }
        endDate = Date().addingTimeInterval(Double(remaining))
        running = true
        ticker = Timer.publish(every: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.tick() }
    }

    private func tick() {
        let left = max(0, Int(endDate.timeIntervalSinceNow.rounded(.up)))
        if left != remaining { remaining = left }
        if left == 0 {
            pause()
            NSSound(named: "Glass")?.play()
            let minutes = max(1, total / 60)
            total = 0
            onAlert(Peek(icon: "timer", title: "Time's up", detail: "\(minutes) min timer finished", value: "00:00", color: .orange))
        }
    }
}
