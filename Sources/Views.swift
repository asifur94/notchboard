import SwiftUI

/// One colour per job, the same as the design board.
enum Palette {
    static let music = Color(red: 1.0, green: 0.48, blue: 0.71)
    static let timer = Color(red: 1.0, green: 0.71, blue: 0.28)
    static let event = Color(red: 0.35, green: 0.66, blue: 1.0)
    static let calm = Color(red: 0.49, green: 0.95, blue: 0.76)
    static let violet = Color(red: 0.71, green: 0.55, blue: 1.0)
    static let alert = Color(red: 1.0, green: 0.37, blue: 0.34)
    static let card = Color.white.opacity(0.06)
    static let dim = Color.white.opacity(0.62)
    static let faint = Color.white.opacity(0.38)
}

/// Black shape that grows out of the notch: small outward curves on top, round corners below.
struct NotchShape: Shape {
    var ear: CGFloat
    var corner: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ear, corner) }
        set { ear = newValue.first; corner = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let left = rect.minX + ear
        let right = rect.maxX - ear
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: left, y: rect.minY + ear), control: CGPoint(x: left, y: rect.minY))
        path.addLine(to: CGPoint(x: left, y: rect.maxY - corner))
        path.addQuadCurve(to: CGPoint(x: left + corner, y: rect.maxY), control: CGPoint(x: left, y: rect.maxY))
        path.addLine(to: CGPoint(x: right - corner, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: right, y: rect.maxY - corner), control: CGPoint(x: right, y: rect.maxY))
        path.addLine(to: CGPoint(x: right, y: rect.minY + ear))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: right, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

struct IslandView: View {
    let model: AppModel
    @ObservedObject var island: IslandState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(model: AppModel) {
        self.model = model
        self.island = model.island
    }

    private var motion: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.36, dampingFraction: 0.8)
    }

    /// Alerts get a little more bounce, like the island on iPhone.
    private var peekMotion: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.46, dampingFraction: 0.68)
    }

    var body: some View {
        let size = island.size
        let corner: CGFloat = island.expanded ? 30 : (island.peek != nil ? 26 : 12)
        let shape = NotchShape(ear: Metrics.ear, corner: corner)
        VStack(spacing: 0) {
            content
                .frame(width: size.width, height: size.height, alignment: .top)
                .background(shape.fill(Color.black))
                .clipShape(shape)
                .shadow(color: .black.opacity(island.expanded ? 0.45 : 0), radius: 18, y: 10)
                .shadow(color: (island.peek?.color ?? .clear).opacity(island.peek != nil && !island.expanded ? 0.35 : 0),
                        radius: 22, y: 6)
            Spacer(minLength: 0)
        }
        .frame(width: Metrics.panel.width, height: Metrics.panel.height, alignment: .top)
        .animation(motion, value: island.expanded)
        .animation(peekMotion, value: island.peek)
        .animation(motion, value: island.wingsVisible)
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    @ViewBuilder private var content: some View {
        if island.expanded {
            ExpandedView(model: model)
                .transition(.opacity)
        } else {
            VStack(spacing: 0) {
                CompactView(model: model)
                    .frame(height: island.notch.height)
                if let peek = island.peek {
                    PeekView(peek: peek, started: island.peekStarted)
                        .frame(height: Metrics.peekBody)
                        .id(peek.id)
                        .transition(.asymmetric(
                            insertion: .opacity,
                            removal: .opacity.combined(with: .scale(scale: 0.94, anchor: .top))
                        ))
                }
            }
            .transition(.opacity)
        }
    }
}

// MARK: - Alert that grows out by itself

/// The island springs open, the icon pops in with a soft pulse of its colour,
/// the words slide in one after another, and a thin line runs out the time.
/// Motion is worked out from the time since the alert began, so no view state is needed.
struct PeekView: View {
    let peek: Peek
    let started: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
            let t = context.date.timeIntervalSince(started)
            frame(t: reduceMotion ? 10 : t, left: 1 - t / Metrics.peekSeconds)
        }
        .accessibilityElement(children: .combine)
    }

    private func frame(t: Double, left: Double) -> some View {
        let pop = spring(t, delay: 0.05, speed: 11, wobble: 0.38)
        let words = spring(t, delay: 0.12, speed: 13, wobble: 0.15)
        let value = spring(t, delay: 0.2, speed: 12, wobble: 0.3)
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                badge(t: t, pop: pop)
                VStack(alignment: .leading, spacing: 1) {
                    Text(peek.title).font(.system(size: 13.5, weight: .semibold))
                    Text(peek.detail).font(.system(size: 11.5)).foregroundColor(Palette.dim)
                }
                .lineLimit(1)
                .opacity(min(1, words))
                .offset(x: (1 - words) * 16)
                Spacer(minLength: 8)
                if !peek.value.isEmpty {
                    Text(peek.value)
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundColor(peek.color)
                        .monospacedDigit()
                        .opacity(min(1, value))
                        .scaleEffect(0.6 + 0.4 * value, anchor: .trailing)
                }
            }
            .padding(.horizontal, 22)
            Spacer(minLength: 4)
            Bar(value: left, color: peek.color.opacity(0.75), height: 2.5)
                .padding(.horizontal, 26)
                .padding(.bottom, 6)
                .opacity(min(1, max(0, (t - 0.25) * 4)))
        }
    }

    private func badge(t: Double, pop: Double) -> some View {
        ZStack {
            // Two rings of the alert's colour ripple out once from behind the icon.
            ForEach(0..<2, id: \.self) { ring in
                let p = min(1, max(0, (t - 0.12 - Double(ring) * 0.22) / 0.9))
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(peek.color, lineWidth: 2)
                    .scaleEffect(1 + 0.9 * easeOut(p))
                    .opacity(p > 0 && p < 1 ? 0.7 * (1 - p) : 0)
            }
            if let image = peek.image {
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else {
                Image(systemName: peek.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(peek.color)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(peek.color.opacity(0.16)))
            }
        }
        .frame(width: 32, height: 32)
        .scaleEffect(0.3 + 0.7 * pop)
        .rotationEffect(.degrees(-25 * (1 - pop)))
        .opacity(min(1, pop * 2))
    }

    /// 0 before the delay, then a springy rise to 1 with a little overshoot.
    private func spring(_ t: Double, delay: Double, speed: Double, wobble: Double) -> Double {
        let x = t - delay
        guard x > 0 else { return 0 }
        return 1 - exp(-x * speed * (1 - wobble) * 0.9) * cos(x * speed * wobble * 2.2)
    }

    private func easeOut(_ p: Double) -> Double { 1 - pow(1 - p, 3) }
}

// MARK: - Closed island

struct CompactView: View {
    let model: AppModel
    @ObservedObject private var island: IslandState
    @ObservedObject private var settings: AppSettings
    @ObservedObject private var media: MediaService
    @ObservedObject private var system: SystemService
    @ObservedObject private var agenda: AgendaService
    @ObservedObject private var weather: WeatherService
    @ObservedObject private var timer: TimerService

    init(model: AppModel) {
        self.model = model
        island = model.island
        settings = model.settings
        media = model.media
        system = model.system
        agenda = model.agenda
        weather = model.weather
        timer = model.timer
    }

    private enum Mode: Equatable { case timer, event, music, idle, empty }

    /// The most urgent thing wins the space beside the notch.
    private var mode: Mode {
        if timer.active { return .timer }
        if agenda.upcoming(at: Date()) != nil { return .event }
        if media.track?.playing == true { return .music }
        return settings.idleInfo ? .idle : .empty
    }

    var body: some View {
        let current = mode
        HStack(spacing: 0) {
            if current != .empty {
                leading(current).frame(width: Metrics.wing)
            }
            Group {
                if island.hasNotch {
                    Color.clear
                } else {
                    TimelineView(.periodic(from: .now, by: 10)) { context in
                        Text(context.date, style: .time).font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                }
            }
            .frame(width: island.notch.width)
            if current != .empty {
                trailing(current).frame(width: Metrics.wing)
            }
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .onAppear { island.wingsVisible = current != .empty }
        .task(id: current) { island.wingsVisible = current != .empty }
    }

    @ViewBuilder private func leading(_ mode: Mode) -> some View {
        switch mode {
        case .timer:
            Image(systemName: timer.running ? "timer" : "pause.fill").foregroundColor(Palette.timer)
        case .event:
            Circle().fill(Palette.event).frame(width: 8, height: 8)
        case .music:
            ArtworkView(image: media.artwork, size: 20, corner: 5)
        case .idle where settings.idleShows == .network:
            HStack(spacing: 2) {
                Image(systemName: "arrow.down").font(.system(size: 9, weight: .bold))
                Text(shortSpeed(system.download))
            }
            .foregroundColor(Palette.timer)
            .accessibilityLabel("Download \(speedText(system.download))")
        case .idle:
            if let now = weather.now {
                HStack(spacing: 4) {
                    Image(systemName: now.icon).symbolRenderingMode(.multicolor)
                    Text(settings.temperature(now.celsius))
                }
            } else {
                Image(systemName: "cloud").foregroundColor(.gray)
            }
        case .empty:
            EmptyView()
        }
    }

    @ViewBuilder private func trailing(_ mode: Mode) -> some View {
        switch mode {
        case .timer:
            Text(timer.text).foregroundColor(Palette.timer)
        case .event:
            TimelineView(.periodic(from: .now, by: 10)) { context in
                Text(minutesUntilEvent(context.date)).foregroundColor(Palette.event)
            }
        case .music:
            EqualizerView()
        case .idle where settings.idleShows == .network:
            HStack(spacing: 2) {
                Image(systemName: "arrow.up").font(.system(size: 9, weight: .bold))
                Text(shortSpeed(system.upload))
            }
            .foregroundColor(Palette.calm)
            .accessibilityLabel("Upload \(speedText(system.upload))")
        case .idle:
            if let battery = system.battery {
                HStack(spacing: 2) {
                    if battery.charging { Image(systemName: "bolt.fill").font(.system(size: 9)) }
                    Text("\(battery.percent)%")
                }
                .foregroundColor(battery.percent <= 20 && !battery.charging ? Palette.alert : Palette.calm)
            } else {
                Text("\(Int(system.cpu * 100))%")
            }
        case .empty:
            EmptyView()
        }
    }

    private func minutesUntilEvent(_ date: Date) -> String {
        guard let event = agenda.upcoming(at: date) else { return "now" }
        return "in \(max(1, Int((event.start.timeIntervalSince(date) / 60).rounded(.up)))) min"
    }
}

struct EqualizerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: reduceMotion ? 3600 : 0.25)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule()
                        .fill(Palette.music)
                        .frame(width: 3, height: barHeight(time, index))
                }
            }
            .animation(.linear(duration: 0.25), value: time)
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }

    private func barHeight(_ time: Double, _ index: Int) -> CGFloat {
        let wave = sin(time * (4.1 + Double(index) * 1.3) + Double(index) * 1.7)
        return CGFloat(9 + wave * 5)
    }
}

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let corner: CGFloat

    var body: some View {
        ZStack {
            if let image = image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [Palette.music, Palette.violet, Palette.calm],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(0.85)
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - Open island

struct ExpandedView: View {
    let model: AppModel
    @ObservedObject private var island: IslandState

    init(model: AppModel) {
        self.model = model
        island = model.island
    }

    var body: some View {
        VStack(spacing: 0) {
            TabBar(island: island)
                .frame(height: island.notch.height)
            Group {
                switch island.tab {
                case .music: MusicTab(media: model.media)
                case .calendar: CalendarTab(agenda: model.agenda)
                case .weather: WeatherTab(weather: model.weather, settings: model.settings)
                case .system: SystemTab(system: model.system)
                case .timer: TimerTab(timer: model.timer)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.top, 14)
            .id(island.tab)
            .transition(.opacity)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 20)
        .animation(.easeOut(duration: 0.15), value: island.tab)
    }
}

struct TabBar: View {
    @ObservedObject var island: IslandState

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach([IslandTab.music, .calendar, .weather], id: \.self) { tab($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: island.notch.width)
            HStack(spacing: 4) {
                ForEach([IslandTab.system, .timer], id: \.self) { tab($0) }
                Button(action: island.openSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Palette.faint)
                        .frame(width: 32, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.top, 4)
    }

    private func tab(_ item: IslandTab) -> some View {
        let on = island.tab == item
        return Button { island.tab = item } label: {
            Image(systemName: item.icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(on ? .white : Palette.faint)
                .frame(width: 34, height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Color.white.opacity(0.12) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct MusicTab: View {
    @ObservedObject var media: MediaService

    var body: some View {
        if let track = media.track {
            VStack(spacing: 10) {
                HStack(spacing: 20) {
                    ArtworkView(image: media.artwork, size: 96, corner: 18)
                        .shadow(color: Palette.violet.opacity(0.35), radius: 16, y: 8)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Circle().fill(Palette.calm).frame(width: 6, height: 6)
                            Text((track.playing ? "Playing in " : "Paused in ") + track.player.rawValue)
                                .textCase(.uppercase)
                        }
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(Palette.calm)
                        Text(track.title).font(.system(size: 18, weight: .semibold)).padding(.top, 2)
                        Text(track.artist).font(.system(size: 13)).foregroundColor(Palette.dim)
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let progress = track.progress(at: context.date)
                            VStack(spacing: 5) {
                                Bar(value: progress, color: .white, height: 4)
                                HStack {
                                    Text(clock(progress * track.duration))
                                    Spacer()
                                    Text("-" + clock(track.duration * (1 - progress)))
                                }
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundColor(Palette.faint)
                                .monospacedDigit()
                            }
                        }
                        .padding(.top, 8)
                    }
                    .lineLimit(1)
                }
                HStack(spacing: 30) {
                    control("backward.fill", "Previous", size: 17) { media.previous() }
                    Button { media.playPause() } label: {
                        Image(systemName: track.playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(.black)
                            .frame(width: 42, height: 42)
                            .background(Circle().fill(Color.white))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(track.playing ? "Pause" : "Play")
                    control("forward.fill", "Next", size: 17) { media.next() }
                }
            }
        } else {
            EmptyNote(
                icon: "music.note",
                text: media.denied
                    ? "Allow NotchBoard under System Settings › Privacy & Security › Automation."
                    : "Play something in Spotify or Music and it shows up here."
            )
        }
    }

    private func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func control(_ icon: String, _ label: String, size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size))
                .foregroundColor(Palette.dim)
                .frame(width: 32, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct CalendarTab: View {
    @ObservedObject var agenda: AgendaService

    var body: some View {
        if !agenda.allowed {
            EmptyNote(icon: "calendar", text: "Allow NotchBoard under System Settings › Privacy & Security › Calendars.")
        } else if agenda.events.isEmpty {
            EmptyNote(icon: "calendar", text: "Nothing on your calendar today or tomorrow.")
        } else {
            VStack(alignment: .leading, spacing: 7) {
                Text("Next up · today & tomorrow")
                    .textCase(.uppercase)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(Palette.faint)
                ForEach(agenda.events.prefix(3)) { event in
                    row(event)
                }
            }
        }
    }

    private func row(_ event: AgendaEvent) -> some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(event.color).frame(width: 4, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: 13.5, weight: .semibold))
                Text(when(event)).font(.system(size: 11.5)).foregroundColor(Palette.dim)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            TimelineView(.periodic(from: .now, by: 30)) { context in
                badge(event, now: context.date)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.card))
    }

    @ViewBuilder private func badge(_ event: AgendaEvent, now: Date) -> some View {
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        if !event.allDay && minutes > 0 && minutes <= 60 {
            Text("in \(minutes) min")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundColor(Palette.event)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.event.opacity(0.18)))
        } else if Calendar.current.isDateInTomorrow(event.start) {
            Text(event.start.formatted(.dateTime.weekday(.abbreviated)))
                .font(.system(size: 12, weight: .bold, design: .rounded)).foregroundColor(Palette.dim)
        } else if !event.allDay && event.start > now {
            Text(event.start.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 12, weight: .bold, design: .rounded)).foregroundColor(Palette.dim)
        }
    }

    private func when(_ event: AgendaEvent) -> String {
        let tomorrow = Calendar.current.isDateInTomorrow(event.start)
        if event.allDay { return tomorrow ? "Tomorrow · all day" : "All day" }
        let start = event.start.formatted(date: .omitted, time: .shortened)
        let end = event.end.formatted(date: .omitted, time: .shortened)
        if event.start <= Date() { return "Now · until \(end)" }
        return tomorrow ? "Tomorrow · \(start)" : "\(start) – \(end)"
    }
}

struct WeatherTab: View {
    @ObservedObject var weather: WeatherService
    @ObservedObject var settings: AppSettings

    var body: some View {
        if let now = weather.now {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 18) {
                    Image(systemName: now.icon).symbolRenderingMode(.multicolor).font(.system(size: 40))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(settings.temperature(now.celsius))
                            .font(.system(size: 46, weight: .light, design: .rounded))
                        Text("\(now.place) · \(now.summary) · H \(settings.temperature(now.high)) L \(settings.temperature(now.low))")
                            .font(.system(size: 12.5)).foregroundColor(Palette.dim)
                    }
                    .lineLimit(1)
                }
                HStack(spacing: 6) {
                    ForEach(Array(now.hours.prefix(8).enumerated()), id: \.offset) { index, hour in
                        VStack(spacing: 4) {
                            Text(index == 0 ? "Now" : String(format: "%02d", hour.hour))
                                .font(.system(size: 11))
                                .foregroundColor(index == 0 ? Color(red: 0.75, green: 0.86, blue: 1) : Palette.dim)
                            Image(systemName: weatherIcon(hour.code, day: hour.isDay))
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 14))
                                .frame(height: 18)
                            Text(settings.temperature(hour.celsius))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(index == 0 ? Palette.event.opacity(0.2) : Palette.card))
                    }
                }
            }
        } else {
            EmptyNote(icon: "cloud.sun", text: weather.error ?? "Loading the weather…")
        }
    }
}

struct SystemTab: View {
    @ObservedObject var system: SystemService

    var body: some View {
        HStack(spacing: 10) {
            ringCard("CPU", system.cpu, "\(ProcessInfo.processInfo.activeProcessorCount) cores", Palette.calm)
            ringCard("Memory", system.memory, memoryText, Palette.violet)
            ringCard("Disk", system.diskUsed, "\(system.diskFree / 1_000_000_000) GB free", Palette.event)
            card {
                Sparkline(values: system.downloadHistory, color: Palette.timer)
                    .frame(height: 62)
                    .padding(.horizontal, 4)
                Text("↓ " + speedText(system.download)).font(.system(size: 12, weight: .semibold))
                Text("↑ " + speedText(system.upload)).font(.system(size: 11)).foregroundColor(Palette.dim)
                    .accessibilityLabel("Network: download \(speedText(system.download)), upload \(speedText(system.upload))")
            }
            if let battery = system.battery {
                ringCard("Battery", Double(battery.percent) / 100, battery.detail,
                         battery.percent <= 20 && !battery.charging ? Palette.alert : Palette.calm)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxHeight: .infinity)
    }

    private var memoryText: String {
        let total = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        return String(format: "%.1f of %.0f GB", system.memory * total, total)
    }

    private func ringCard(_ name: String, _ value: Double, _ detail: String, _ color: Color) -> some View {
        card {
            Ring(value: value, color: color)
                .frame(width: 58, height: 58)
                .overlay(Text("\(Int((value * 100).rounded()))%").font(.system(size: 14, weight: .bold, design: .rounded)))
                .padding(.bottom, 4)
            Text(name).font(.system(size: 12, weight: .semibold))
            Text(detail).font(.system(size: 11)).foregroundColor(Palette.dim)
        }
        .accessibilityElement(children: .combine)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 3) { content() }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.card))
    }
}

struct TimerTab: View {
    @ObservedObject var timer: TimerService

    var body: some View {
        HStack(spacing: 28) {
            Ring(value: timer.active ? timer.fraction : 0, color: Palette.timer, width: 8)
                .frame(width: 138, height: 138)
                .overlay(
                    VStack(spacing: 2) {
                        Text(timer.active ? timer.text : "0:00")
                            .font(.system(size: 34, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text(timer.active ? "of \(timer.total / 60) min" : "ready")
                            .font(.system(size: 11.5)).foregroundColor(Palette.dim)
                    }
                )
            VStack(alignment: .leading, spacing: 4) {
                Text("Focus timer").font(.system(size: 18, weight: .semibold))
                Text(timer.active
                     ? (timer.running ? "Ends at \(timer.endsAt.formatted(date: .omitted, time: .shortened)) · the notch will tell you" : "Paused")
                     : "Pick a length to start")
                    .font(.system(size: 13)).foregroundColor(Palette.dim)
                HStack(spacing: 8) {
                    ForEach([5, 15, 25], id: \.self) { minutes in
                        let on = timer.active && timer.total == minutes * 60
                        Button { timer.start(minutes: minutes) } label: {
                            VStack(spacing: 0) {
                                Text("\(minutes)").font(.system(size: 15, weight: .bold, design: .rounded))
                                Text("min").font(.system(size: 10, weight: .semibold)).opacity(0.65)
                            }
                            .foregroundColor(on ? Color(red: 0.1, green: 0.07, blue: 0) : .white)
                            .frame(width: 52, height: 42)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(on ? Palette.timer : Color.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Start \(minutes) minute timer")
                    }
                }
                .padding(.top, 10)
                if timer.active {
                    HStack(spacing: 8) {
                        pill(timer.running ? "Pause" : "Resume", icon: timer.running ? "pause.fill" : "play.fill", strong: true) { timer.toggle() }
                        pill("Reset", icon: nil, strong: false) { timer.cancel() }
                    }
                    .padding(.top, 8)
                }
            }
        }
    }

    private func pill(_ title: String, icon: String?, strong: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon = icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)) }
                Text(title).font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundColor(strong ? .black : .white)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(strong ? Color.white : Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Small parts

struct Ring: View {
    let value: Double
    let color: Color
    var width: CGFloat = 6

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.09), lineWidth: width)
            Circle()
                .trim(from: 0, to: CGFloat(min(1, max(0, value))))
                .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(width / 2)
        .animation(.easeOut(duration: 0.4), value: value)
    }
}

struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let points = self.points(in: proxy.size)
            ZStack {
                if points.count > 1 {
                    Path { path in
                        path.move(to: CGPoint(x: points[0].x, y: proxy.size.height))
                        points.forEach { path.addLine(to: $0) }
                        path.addLine(to: CGPoint(x: points[points.count - 1].x, y: proxy.size.height))
                        path.closeSubpath()
                    }
                    .fill(color.opacity(0.16))
                    Path { path in
                        path.move(to: points[0])
                        points.dropFirst().forEach { path.addLine(to: $0) }
                    }
                    .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func points(in size: CGSize) -> [CGPoint] {
        guard values.count > 1 else { return [] }
        let top = max(values.max() ?? 1, 50_000)
        let step = size.width / CGFloat(values.count - 1)
        return values.enumerated().map { index, value in
            CGPoint(x: CGFloat(index) * step, y: size.height - CGFloat(value / top) * (size.height - 4) - 2)
        }
    }
}

struct Bar: View {
    let value: Double
    let color: Color
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.14))
                Capsule().fill(color).frame(width: proxy.size.width * CGFloat(min(1, max(0, value))))
            }
        }
        .frame(height: height)
    }
}

struct EmptyNote: View {
    let icon: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 26))
            Text(text).font(.system(size: 13)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundColor(Palette.dim)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
