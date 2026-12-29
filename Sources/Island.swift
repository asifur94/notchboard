import AppKit
import Combine
import SwiftUI

enum Metrics {
    static let ear: CGFloat = 6
    static let wing: CGFloat = 58
    static let expandedWidth: CGFloat = 680
    static let expandedBody: CGFloat = 196
    static let peekWidth: CGFloat = 480
    static let peekBody: CGFloat = 50
    static let peekSeconds: Double = 4
    static let panel = CGSize(width: 740, height: 300)
}

/// A short message the island shows by itself, then hides.
struct Peek: Equatable, Identifiable {
    let id = UUID()
    var icon: String
    var title: String
    var detail: String
    var value: String
    var color: Color
    /// A picture instead of the icon, such as the album cover for a new song.
    var image: NSImage? = nil
    /// Optional 0...1 meter under the text, such as the battery level.
    var level: Double? = nil
}

/// The sections of the open island, in the order of the tab bar.
enum IslandTab: String, CaseIterable {
    case music, calendar, weather, system, timer

    var icon: String {
        switch self {
        case .music: return "music.note"
        case .calendar: return "calendar"
        case .weather: return "sun.max"
        case .system: return "cpu"
        case .timer: return "timer"
        }
    }

    var label: String { rawValue.capitalized }
}

@MainActor
final class IslandState: ObservableObject {
    @Published var expanded = false
    @Published var tab: IslandTab = .music
    @Published var peek: Peek?
    @Published private(set) var peekStarted = Date()
    @Published var notch = CGSize(width: 190, height: 32)
    @Published var hasNotch = true
    /// True when the wings beside the notch have something in them.
    @Published var wingsVisible = true

    var openSettings: () -> Void = {}
    private var peekToken = 0
    private var waiting: [Peek] = []

    /// Alerts line up: each one gets its full time, then the next slides in.
    func show(_ message: Peek) {
        // The same alert twice in a row is noise; keep only the newest.
        waiting.removeAll { $0.title == message.title }
        if let current = peek, current.title == message.title {
            present(message)
            return
        }
        waiting.append(message)
        if waiting.count > 4 { waiting.removeFirst(waiting.count - 4) }
        if peek == nil { presentNext() }
    }

    private func presentNext() {
        guard !waiting.isEmpty else { return }
        present(waiting.removeFirst())
    }

    private func present(_ message: Peek) {
        peekToken += 1
        let token = peekToken
        peek = message
        peekStarted = Date()
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Metrics.peekSeconds * 1_000_000_000))
            guard let self = self, self.peekToken == token else { return }
            self.peek = nil
            guard !self.waiting.isEmpty else { return }
            // A short breath so the island visibly closes before the next one.
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard self.peek == nil else { return }
            self.presentNext()
        }
    }

    var size: CGSize {
        if expanded {
            return CGSize(width: Metrics.expandedWidth, height: notch.height + Metrics.expandedBody)
        }
        let wings = wingsVisible ? Metrics.wing * 2 : 0
        let base = notch.width + wings + Metrics.ear * 2
        if peek != nil {
            return CGSize(width: max(base, Metrics.peekWidth), height: notch.height + Metrics.peekBody)
        }
        return CGSize(width: base, height: notch.height)
    }
}

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // macOS normally pushes windows below the menu bar; we want to sit on it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class IslandHostingView: NSHostingView<IslandView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var safeAreaInsets: NSEdgeInsets { NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0) }
}

@MainActor
final class IslandController {
    private let model: AppModel
    private let island: IslandState
    private let panel: IslandPanel
    private var screenFrame = NSRect.zero
    private var hoverTicks = 0
    private var bag = Set<AnyCancellable>()

    init(model: AppModel) {
        self.model = model
        island = model.island
        panel = IslandPanel(
            contentRect: NSRect(origin: .zero, size: Metrics.panel),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let container = NSView(frame: NSRect(origin: .zero, size: Metrics.panel))
        let host = IslandHostingView(rootView: IslandView(model: model))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        panel.contentView = container

        place()
        panel.orderFrontRegardless()

        NotificationCenter.default
            .publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.place() }
            .store(in: &bag)

        Timer.publish(every: 0.1, tolerance: 0.03, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.trackMouse() }
            .store(in: &bag)
    }

    private func place() {
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? screens.first else { return }
        screenFrame = screen.frame

        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            island.hasNotch = true
            island.notch = CGSize(
                width: screen.frame.width - left.width - right.width,
                height: screen.safeAreaInsets.top
            )
        } else {
            let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
            island.hasNotch = false
            island.notch = CGSize(width: 90, height: max(24, min(menuBar, 38)))
        }

        let origin = NSPoint(
            x: screen.frame.midX - Metrics.panel.width / 2,
            y: screen.frame.maxY - Metrics.panel.height
        )
        panel.setFrame(NSRect(origin: origin, size: Metrics.panel), display: true)
    }

    /// The panel ignores clicks while closed, so the menu bar under it keeps working.
    private func trackMouse() {
        let size = island.size
        // Extra height covers the very top pixel row of the screen.
        let rect = NSRect(
            x: screenFrame.midX - size.width / 2,
            y: screenFrame.maxY - size.height,
            width: size.width,
            height: size.height + 4
        )
        let mouse = NSEvent.mouseLocation

        if island.expanded {
            if rect.insetBy(dx: -12, dy: -12).contains(mouse) {
                hoverTicks = 0
            } else {
                hoverTicks += 1
                if hoverTicks >= 3 { setExpanded(false) }
            }
        } else if rect.contains(mouse) {
            hoverTicks += 1
            // One tick is 0.1 s; the wait comes from Settings.
            let needed = max(1, Int((model.settings.hoverDelay * 10).rounded()))
            if hoverTicks >= needed { setExpanded(true) }
        } else {
            hoverTicks = 0
        }
    }

    private func setExpanded(_ open: Bool) {
        hoverTicks = 0
        if open { island.tab = bestTab() }
        island.expanded = open
        panel.ignoresMouseEvents = !open
        if open {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    /// Opens on whatever is happening right now, the same order as the closed island.
    private func bestTab() -> IslandTab {
        if model.timer.active { return .timer }
        if model.agenda.upcoming(at: Date()) != nil { return .calendar }
        if model.media.track?.playing == true { return .music }
        return island.tab
    }
}
