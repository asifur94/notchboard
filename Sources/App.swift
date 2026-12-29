import AppKit
import Combine
import SwiftUI

@main
enum NotchBoardMain {
    @MainActor static let delegate = AppDelegate()

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        app.run()
    }
}

/// Holds every data source so views can share them.
@MainActor
final class AppModel {
    let settings = AppSettings()
    let island = IslandState()
    let media = MediaService()
    let system = SystemService()
    let agenda = AgendaService()
    let weather = WeatherService()
    let timer = TimerService()
    let notify = NotifyService()
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var controller: IslandController?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.island.openSettings = { [weak self] in self?.showSettings() }
        controller = IslandController(model: model)
        buildStatusItem()
        connectAlerts()

        model.system.start()
        model.media.start()
        model.agenda.start()
        model.notify.start(media: model.media, system: model.system)
        model.settings.$city
            .debounce(for: .seconds(0.8), scheduler: RunLoop.main)
            .sink { [weak self] city in self?.model.weather.load(city: city) }
            .store(in: &bag)
        model.weather.start(city: model.settings.city)
    }

    private func connectAlerts() {
        let island = model.island
        let settings = model.settings
        let show: (Peek) -> Void = { peek in if settings.alerts { island.show(peek) } }
        model.system.onAlert = show
        model.agenda.onAlert = show
        model.timer.onAlert = show
        model.media.allowedPlayers = { settings.musicChoice.players }
        model.notify.onAlert = show
        model.notify.wants = { settings.wants($0) }
        // Track position is only polled while the panel is open.
        island.$expanded
            .removeDuplicates()
            .sink { [weak self] open in self?.model.media.setPolling(open) }
            .store(in: &bag)
    }

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "NotchBoard")
        let menu = NSMenu()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let title = NSMenuItem(title: "NotchBoard \(version)", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        let prefs = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)
        let timer = NSMenuItem(title: "Start 25 min timer", action: #selector(startTimer), keyEquivalent: "")
        timer.target = self
        menu.addItem(timer)
        let music = NSMenuItem(title: "Play or pause music", action: #selector(playPause), keyEquivalent: "")
        music.target = self
        menu.addItem(music)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit NotchBoard", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        item.menu = menu
        statusItem = item
    }

    @objc private func quitApp() { NSApplication.shared.terminate(nil) }
    @objc private func startTimer() { model.timer.start(minutes: 25) }
    @objc private func playPause() { model.media.playPause() }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(settings: model.settings, weather: model.weather))
            let window = NSWindow(contentViewController: host)
            window.title = "NotchBoard Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
