import Combine
import ServiceManagement
import SwiftUI

enum MusicChoice: String, CaseIterable, Identifiable {
    case auto, spotify, music
    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Whichever is playing"
        case .spotify: return "Spotify only"
        case .music: return "Apple Music only"
        }
    }

    var players: [Player] {
        switch self {
        case .auto: return Player.allCases
        case .spotify: return [.spotify]
        case .music: return [.music]
        }
    }
}

/// What the closed island shows when nothing else is going on.
enum IdleInfo: String, CaseIterable, Identifiable {
    case weather, network
    var id: String { rawValue }
    var label: String { self == .weather ? "Weather and battery" : "Network speed" }
}

@MainActor
final class AppSettings: ObservableObject {
    @Published var city: String { didSet { save(String(city.prefix(80)), "city") } }
    @Published var fahrenheit: Bool { didSet { save(fahrenheit, "fahrenheit") } }
    @Published var idleInfo: Bool { didSet { save(idleInfo, "idleInfo") } }
    @Published var idleShows: IdleInfo { didSet { save(idleShows.rawValue, "idleShows") } }
    @Published var alerts: Bool { didSet { save(alerts, "alerts") } }
    @Published var alertMusic: Bool { didSet { save(alertMusic, "alertMusic") } }
    @Published var alertNetwork: Bool { didSet { save(alertNetwork, "alertNetwork") } }
    @Published var alertDevices: Bool { didSet { save(alertDevices, "alertDevices") } }
    @Published var hoverDelay: Double { didSet { save(hoverDelay, "hoverDelay") } }
    @Published var musicChoice: MusicChoice { didSet { save(musicChoice.rawValue, "musicChoice") } }
    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var loginError: String?

    static let hoverChoices: [Double] = [0.1, 0.2, 0.4, 0.7]

    init() {
        let store = UserDefaults.standard
        // First guess at the city comes from the Mac's time zone, e.g. Asia/Dhaka.
        let zone = TimeZone.current.identifier.split(separator: "/").last.map(String.init) ?? ""
        let guess = zone.replacingOccurrences(of: "_", with: " ")
        city = store.string(forKey: "city") ?? guess
        fahrenheit = store.bool(forKey: "fahrenheit")
        idleInfo = store.object(forKey: "idleInfo") as? Bool ?? true
        alerts = store.object(forKey: "alerts") as? Bool ?? true
        alertMusic = store.object(forKey: "alertMusic") as? Bool ?? true
        alertNetwork = store.object(forKey: "alertNetwork") as? Bool ?? true
        alertDevices = store.object(forKey: "alertDevices") as? Bool ?? true
        idleShows = IdleInfo(rawValue: store.string(forKey: "idleShows") ?? "") ?? .weather
        let delay = store.object(forKey: "hoverDelay") as? Double ?? 0.2
        hoverDelay = Self.hoverChoices.contains(delay) ? delay : 0.2
        musicChoice = MusicChoice(rawValue: store.string(forKey: "musicChoice") ?? "") ?? .auto
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func wants(_ kind: NotifyKind) -> Bool {
        guard alerts else { return false }
        switch kind {
        case .music: return alertMusic
        case .network: return alertNetwork
        case .devices: return alertDevices
        case .system: return true
        }
    }

    func temperature(_ celsius: Double) -> String {
        let value = fahrenheit ? celsius * 9 / 5 + 32 : celsius
        return "\(Int(value.rounded()))°"
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var weather: WeatherService

    private var loginBinding: Binding<Bool> {
        Binding(get: { settings.launchAtLogin }, set: { settings.setLaunchAtLogin($0) })
    }

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: loginBinding)
                if let error = settings.loginError {
                    Text(error).font(.caption).foregroundColor(.red)
                }
            }
            Section("Weather") {
                TextField("City", text: $settings.city)
                if let error = weather.error {
                    Text(error).font(.caption).foregroundColor(.red)
                } else if let now = weather.now {
                    Text("Showing \(now.place)").font(.caption).foregroundColor(.secondary)
                }
                Picker("Temperature", selection: $settings.fahrenheit) {
                    Text("°C").tag(false)
                    Text("°F").tag(true)
                }
            }
            Section("Island") {
                Picker("Music app", selection: $settings.musicChoice) {
                    ForEach(MusicChoice.allCases) { Text($0.label).tag($0) }
                }
                Picker("Open on hover after", selection: $settings.hoverDelay) {
                    ForEach(AppSettings.hoverChoices, id: \.self) { Text(String(format: "%.1f s", $0)).tag($0) }
                }
                Toggle("Alerts in the notch", isOn: $settings.alerts)
                Toggle("Show something when idle", isOn: $settings.idleInfo)
                Picker("When idle, show", selection: $settings.idleShows) {
                    ForEach(IdleInfo.allCases) { Text($0.label).tag($0) }
                }
                .disabled(!settings.idleInfo)
            }
            Section("Alerts in the notch") {
                Text("Always: charger, battery 20%, events starting, timer done, disk almost full")
                    .font(.caption).foregroundColor(.secondary)
                Toggle("New song", isOn: $settings.alertMusic)
                Toggle("Internet lost or back", isOn: $settings.alertNetwork)
                Toggle("AirPods, speakers and drives", isOn: $settings.alertDevices)
            }
            .disabled(!settings.alerts)
            Section("Privacy") {
                Text("Your calendar, music and system details stay on this Mac. Only the city name is sent to Open-Meteo for the weather, and Spotify covers are loaded from Spotify.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 640)
    }
}
