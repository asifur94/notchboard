import AppKit
import Combine
import CoreAudio
import Network
import SwiftUI

/// Everyday events that pop out of the notch: a new song, going on or off line,
/// headphones or speakers switching, a drive plugged in, the disk running low.
/// Everything here uses public macOS APIs and needs no extra permission.
/// (macOS does not let ordinary apps read other apps' notifications, so those stay in Notification Centre.)
@MainActor
final class NotifyService {
    var onAlert: (Peek) -> Void = { _ in }
    var wants: (NotifyKind) -> Bool = { _ in true }

    private var bag = Set<AnyCancellable>()
    private let pathMonitor = NWPathMonitor()
    private var online: Bool?
    private var outputName: String?
    private var lastSongKey = ""
    private var warnedDisk = false

    func start(media: MediaService, system: SystemService) {
        watchNetwork()
        watchDrives()
        watchOutputDevice()

        // New song: only when the track really changes while playing, not on launch.
        media.$track
            .compactMap { $0 }
            .filter { $0.playing }
            .removeDuplicates { $0.key == $1.key }
            .dropFirst()
            .sink { [weak self, weak media] track in
                guard let self = self, self.wants(.music), track.key != self.lastSongKey else { return }
                self.lastSongKey = track.key
                // Give the cover a moment to load so it can ride along.
                Task { @MainActor [weak self, weak media] in
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    guard let self = self else { return }
                    self.onAlert(Peek(icon: "music.note", title: track.title, detail: track.artist,
                                      value: "", color: Palette.music, image: media?.artwork))
                }
            }
            .store(in: &bag)
        if let track = media.track { lastSongKey = track.key }

        // Disk almost full: once, until there is room again.
        system.$diskFree
            .filter { $0 > 0 }
            .sink { [weak self] free in
                guard let self = self else { return }
                let gb = Double(free) / 1_000_000_000
                if gb >= 15 { self.warnedDisk = false; return }
                guard gb < 10, !self.warnedDisk, self.wants(.system) else { return }
                self.warnedDisk = true
                self.onAlert(Peek(icon: "internaldrive", title: "Disk almost full",
                                  detail: "Free up some space soon", value: String(format: "%.0f GB", gb),
                                  color: Palette.alert))
            }
            .store(in: &bag)
    }

    // MARK: Internet

    private func watchNetwork() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            let wifi = path.usesInterfaceType(.wifi)
            Task { @MainActor [weak self] in self?.networkChanged(up: up, wifi: wifi) }
        }
        pathMonitor.start(queue: DispatchQueue(label: "notchboard.network"))
    }

    private func networkChanged(up: Bool, wifi: Bool) {
        defer { online = up }
        // The first reading is just the starting state.
        guard let before = online, before != up, wants(.network) else { return }
        if up {
            onAlert(Peek(icon: wifi ? "wifi" : "network", title: "Back online",
                         detail: wifi ? "Connected over Wi-Fi" : "Connected", value: "", color: Palette.calm))
        } else {
            onAlert(Peek(icon: "wifi.slash", title: "No internet", detail: "Check your Wi-Fi or cable",
                         value: "", color: Palette.alert))
        }
    }

    // MARK: Drives

    private func watchDrives() {
        let center = NSWorkspace.shared.notificationCenter
        center.publisher(for: NSWorkspace.didMountNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in self?.drive(note, mounted: true) }
            .store(in: &bag)
        center.publisher(for: NSWorkspace.didUnmountNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in self?.drive(note, mounted: false) }
            .store(in: &bag)
    }

    private func drive(_ note: Notification, mounted: Bool) {
        guard wants(.devices) else { return }
        let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
        // Skip disk images and system volumes; only real drives a person plugs in.
        if let url = url,
           let values = try? url.resourceValues(forKeys: [.volumeIsRemovableKey, .volumeIsEjectableKey]),
           values.volumeIsRemovable != true && values.volumeIsEjectable != true {
            return
        }
        let name = (note.userInfo?[NSWorkspace.localizedVolumeNameUserInfoKey] as? String) ?? url?.lastPathComponent ?? "Drive"
        onAlert(Peek(icon: mounted ? "externaldrive.fill.badge.plus" : "externaldrive.badge.minus",
                     title: mounted ? "Drive connected" : "Drive removed",
                     detail: name, value: "", color: Palette.event))
    }

    // MARK: Sound output (AirPods, headphones, speakers)

    private func watchOutputDevice() {
        outputName = Self.defaultOutputName()
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.outputChanged() }
        }
    }

    private func outputChanged() {
        let name = Self.defaultOutputName()
        guard let name = name, name != outputName else { return }
        outputName = name
        guard wants(.devices) else { return }
        let lower = name.lowercased()
        let icon: String
        if lower.contains("airpods") { icon = "airpodspro" }
        else if lower.contains("headphone") || lower.contains("beats") { icon = "headphones" }
        else { icon = "hifispeaker.fill" }
        onAlert(Peek(icon: icon, title: name, detail: "Sound now plays here", value: "", color: Palette.violet))
    }

    private static func defaultOutputName() -> String? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr else { return nil }
        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address.mSelector = kAudioObjectPropertyName
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr,
              let value = name?.takeRetainedValue() else { return nil }
        return value as String
    }
}

enum NotifyKind {
    case music, network, devices, system
}
