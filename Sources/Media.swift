import AppKit
import Combine

enum Player: String, CaseIterable, Sendable {
    case spotify = "Spotify"
    case music = "Music"

    var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    var changeNotification: Notification.Name {
        Notification.Name(self == .spotify
            ? "com.spotify.client.PlaybackStateChanged"
            : "com.apple.Music.playerInfo")
    }
}

struct Track: Equatable, Sendable {
    var player: Player
    var title: String
    var artist: String
    var playing: Bool
    var duration: Double
    var position: Double
    var sampledAt: Date
    var artworkURL: String

    var key: String { "\(player.rawValue)|\(title)|\(artist)" }

    func progress(at date: Date) -> Double {
        guard duration > 0 else { return 0 }
        let extra = playing ? date.timeIntervalSince(sampledAt) : 0
        return min(1, max(0, (position + extra) / duration))
    }
}

struct MediaResult: Sendable {
    var track: Track?
    var denied = false
}

/// Reads Spotify and Apple Music. macOS 15.4 and later no longer let ordinary apps
/// read the system-wide "now playing" info, so each player is asked directly.
@MainActor
final class MediaService: ObservableObject {
    @Published private(set) var track: Track?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var denied = false

    private var busy = false
    private var again = false
    private var artworkKey = ""
    private var polling: AnyCancellable?
    /// Which players to read, from Settings. Empty means all of them.
    var allowedPlayers: () -> [Player] = { Player.allCases }
    private var bag = Set<AnyCancellable>()

    func start() {
        for player in Player.allCases {
            DistributedNotificationCenter.default()
                .publisher(for: player.changeNotification)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.refresh() }
                .store(in: &bag)
        }
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didTerminateApplicationNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
        refresh()
    }

    func setPolling(_ on: Bool) {
        guard on else { polling = nil; return }
        refresh()
        polling = Timer.publish(every: 4, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.refresh() }
    }

    func playPause() { send("playpause") }
    func next() { send("next track") }
    func previous() { send("previous track") }

    private func send(_ command: String) {
        guard let player = track?.player else { return }
        let source = "tell application \"\(player.rawValue)\" to \(command)"
        Task { [weak self] in
            _ = await Task.detached { runAppleScript(source) }.value
            self?.refresh()
        }
    }

    private func refresh() {
        if busy { again = true; return }
        // Only talk to players that are already open, otherwise macOS would launch them.
        let running = allowedPlayers().filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID).isEmpty
        }
        guard !running.isEmpty else {
            track = nil
            artwork = nil
            artworkKey = ""
            return
        }
        busy = true
        Task { [weak self] in
            let result = await Task.detached { queryPlayers(running) }.value
            self?.apply(result)
        }
    }

    private func apply(_ result: MediaResult) {
        busy = false
        denied = result.denied
        track = result.track
        if let track = result.track {
            if track.key != artworkKey { loadArtwork(for: track) }
        } else {
            artwork = nil
            artworkKey = ""
        }
        if again {
            again = false
            refresh()
        }
    }

    private func loadArtwork(for track: Track) {
        let key = track.key
        artworkKey = key
        artwork = nil
        Task { [weak self] in
            var data: Data?
            if track.player == .spotify {
                if let url = spotifyArtworkURL(track.artworkURL) {
                    data = try? await Net.data(from: url, maxBytes: 3_000_000)
                }
            } else {
                data = await Task.detached { musicArtwork() }.value
            }
            guard let self = self, self.artworkKey == key else { return }
            self.artwork = data.flatMap { NSImage(data: $0) }
        }
    }
}

private func queryPlayers(_ players: [Player]) -> MediaResult {
    var result = MediaResult()
    for player in players {
        let seconds = player == .spotify ? "((duration of t) div 1000)" : "((duration of t) div 1)"
        let art = player == .spotify ? "(artwork url of t)" : "\"\""
        let source = """
        set sep to character id 31
        tell application "\(player.rawValue)"
            set playerMode to player state as text
            if playerMode is "stopped" then return "stopped"
            set t to current track
            return playerMode & sep & (name of t) & sep & (artist of t) & sep & \(seconds) & sep & ((player position) div 1) & sep & \(art)
        end tell
        """
        let answer = runAppleScript(source)
        // -1743 means the user has not allowed Automation for this player.
        if answer.error.contains("-1743") { result.denied = true }
        let parts = answer.output.components(separatedBy: "\u{1F}")
        guard parts.count == 6 else { continue }
        let track = Track(
            player: player,
            title: parts[1],
            artist: parts[2],
            playing: parts[0] == "playing",
            duration: Double(parts[3]) ?? 0,
            position: Double(parts[4]) ?? 0,
            sampledAt: Date(),
            artworkURL: parts[5]
        )
        if track.playing {
            result.track = track
            return result
        }
        if result.track == nil { result.track = track }
    }
    return result
}

/// Spotify hands back a cover link. Only fetch it when it is HTTPS on Spotify's own image hosts,
/// so a strange value can never make the app open a local file or some other server.
func spotifyArtworkURL(_ text: String) -> URL? {
    guard let url = URL(string: text), url.scheme == "https", let host = url.host?.lowercased() else { return nil }
    let allowed = ["scdn.co", "spotifycdn.com"]
    return allowed.contains { host == $0 || host.hasSuffix("." + $0) } ? url : nil
}

private func musicArtwork() -> Data? {
    // A fresh name in the user's private temp folder, removed straight after reading.
    let file = FileManager.default.temporaryDirectory
        .appendingPathComponent("notchboard-artwork-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: file) }
    let source = """
    tell application "Music" to set d to raw data of artwork 1 of current track
    set f to open for access (POSIX file "\(file.path)") with write permission
    write d to f
    close access f
    """
    _ = runAppleScript(source)
    guard let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int,
          size > 0, size <= 10_000_000 else { return nil }
    return try? Data(contentsOf: file)
}

/// Runs a fixed script with the system's osascript. The scripts are built only from
/// constants in this file, never from track names or other outside text.
/// A player that hangs is stopped after a few seconds, so the island never freezes.
private func runAppleScript(_ source: String, timeout: TimeInterval = 5) -> (output: String, error: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    process.arguments = ["-e", source]
    let out = Pipe()
    let err = Pipe()
    process.standardOutput = out
    process.standardError = err
    let finished = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in finished.signal() }
    do { try process.run() } catch { return ("", error.localizedDescription) }

    // Read both pipes at the same time so a full pipe cannot block the script.
    var errData = Data()
    let errDone = DispatchSemaphore(value: 0)
    DispatchQueue.global(qos: .utility).async {
        errData = err.fileHandleForReading.readDataToEndOfFile()
        errDone.signal()
    }
    var outData = Data()
    let outDone = DispatchSemaphore(value: 0)
    DispatchQueue.global(qos: .utility).async {
        outData = out.fileHandleForReading.readDataToEndOfFile()
        outDone.signal()
    }
    if finished.wait(timeout: .now() + timeout) == .timedOut {
        process.terminate()
        _ = finished.wait(timeout: .now() + 1)
    }
    _ = outDone.wait(timeout: .now() + 1)
    _ = errDone.wait(timeout: .now() + 1)
    let output = String(decoding: outData, as: UTF8.self).trimmingCharacters(in: .newlines)
    return (output, String(decoding: errData, as: UTF8.self))
}
