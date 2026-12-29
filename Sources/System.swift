import Combine
import Darwin
import Foundation
import IOKit.ps
import SwiftUI

struct Battery: Equatable {
    var percent: Int
    var charging: Bool
    var pluggedIn: Bool
    var minutesLeft: Int?

    var icon: String {
        if charging { return "battery.100.bolt" }
        if percent > 80 { return "battery.100" }
        if percent > 55 { return "battery.75" }
        if percent > 30 { return "battery.50" }
        if percent > 10 { return "battery.25" }
        return "battery.0"
    }

    var color: Color {
        if charging { return .green }
        return percent <= 20 ? .red : .white
    }

    var detail: String {
        if let minutes = minutesLeft {
            let time = minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) m" : "\(minutes) min"
            return charging ? "\(time) to full" : "\(time) left"
        }
        return pluggedIn ? "Plugged in" : "On battery"
    }
}

@MainActor
final class SystemService: ObservableObject {
    @Published private(set) var cpu = 0.0
    @Published private(set) var memory = 0.0
    @Published private(set) var diskFree: Int64 = 0
    @Published private(set) var diskUsed = 0.0
    @Published private(set) var download = 0.0
    @Published private(set) var upload = 0.0
    @Published private(set) var battery: Battery?
    /// Recent download speeds for the little chart, oldest first.
    @Published private(set) var downloadHistory: [Double] = []

    var onAlert: (Peek) -> Void = { _ in }

    private let host = mach_host_self()
    private var lastTicks: [UInt32]?
    private var lastBytes: [String: (UInt32, UInt32)] = [:]
    private var lastSample = Date()
    private var tickCount = 0
    private var warnedLow = false
    private var bag = Set<AnyCancellable>()

    func start() {
        sample()
        Timer.publish(every: 2, tolerance: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.sample() }
            .store(in: &bag)
    }

    private func sample() {
        readCPU()
        readMemory()
        readNetwork()
        readBattery()
        if tickCount % 30 == 0 { readDisk() }
        tickCount += 1
    }

    private func readCPU() {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let capacity = Int(count)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        // Order: user, system, idle, nice
        let ticks = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]
        if let last = lastTicks {
            let delta = zip(ticks, last).map { Double($0 &- $1) }
            let total = delta.reduce(0, +)
            if total > 0 { cpu = 1 - delta[2] / total }
        }
        lastTicks = ticks
    }

    private func readMemory() {
        var info = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let capacity = Int(count)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        // Same idea as "Memory Used" in Activity Monitor.
        let app = Double(info.internal_page_count) - Double(info.purgeable_count)
        let pages = app + Double(info.wire_count) + Double(info.compressor_page_count)
        let used = pages * Double(getpagesize())
        memory = min(1, max(0, used / Double(ProcessInfo.processInfo.physicalMemory)))
    }

    private func readDisk() {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? home.resourceValues(forKeys: keys),
              let free = values.volumeAvailableCapacityForImportantUsage,
              let total = values.volumeTotalCapacity, total > 0 else { return }
        diskFree = free
        diskUsed = 1 - Double(free) / Double(total)
    }

    private func readNetwork() {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return }
        defer { freeifaddrs(list) }

        var bytes: [String: (UInt32, UInt32)] = [:]
        var received = 0.0
        var sent = 0.0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            cursor = entry.pointee.ifa_next
            let name = String(cString: entry.pointee.ifa_name)
            guard name.hasPrefix("en"),
                  let address = entry.pointee.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_LINK),
                  let raw = entry.pointee.ifa_data else { continue }
            let data = raw.assumingMemoryBound(to: if_data.self).pointee
            bytes[name] = (data.ifi_ibytes, data.ifi_obytes)
            if let last = lastBytes[name] {
                // Counters are 32 bit and wrap around, &- handles that.
                received += Double(data.ifi_ibytes &- last.0)
                sent += Double(data.ifi_obytes &- last.1)
            }
        }
        let now = Date()
        let seconds = max(0.5, now.timeIntervalSince(lastSample))
        download = received / seconds
        upload = sent / seconds
        downloadHistory = Array((downloadHistory + [download]).suffix(24))
        lastBytes = bytes
        lastSample = now
    }

    private func readBattery() {
        let current = Self.currentBattery()
        guard current != battery else { return }
        let previous = battery
        battery = current
        guard let now = current else { return }

        if let old = previous, old.pluggedIn != now.pluggedIn {
            onAlert(Peek(
                icon: now.pluggedIn ? "bolt.fill" : "powerplug",
                title: now.pluggedIn ? "Charging" : "On battery",
                detail: now.detail,
                value: "\(now.percent)%",
                color: now.pluggedIn ? .green : .white
            ))
        }
        if now.pluggedIn || now.percent > 20 {
            warnedLow = false
        } else if !warnedLow {
            warnedLow = true
            onAlert(Peek(icon: "battery.25", title: "Battery low", detail: "Plug in soon · \(now.detail)", value: "\(now.percent)%", color: .red))
        }
    }

    private static func currentBattery() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let item = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  item[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level = item[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = item[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            let charging = item[kIOPSIsChargingKey] as? Bool ?? false
            let plugged = item[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let key = charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            var minutes = item[key] as? Int
            if let value = minutes, value <= 0 { minutes = nil }
            if plugged && !charging { minutes = nil }
            return Battery(
                percent: level * 100 / maximum,
                charging: charging,
                pluggedIn: plugged,
                minutesLeft: minutes
            )
        }
        return nil
    }
}

/// Short form for the narrow space beside the notch, e.g. 12.4M or 860K.
func shortSpeed(_ bytesPerSecond: Double) -> String {
    if bytesPerSecond >= 10_000_000 { return String(format: "%.0fM", bytesPerSecond / 1_000_000) }
    if bytesPerSecond >= 1_000_000 { return String(format: "%.1fM", bytesPerSecond / 1_000_000) }
    return String(format: "%.0fK", bytesPerSecond / 1000)
}

func speedText(_ bytesPerSecond: Double) -> String {
    if bytesPerSecond >= 1_000_000 { return String(format: "%.1f MB/s", bytesPerSecond / 1_000_000) }
    return String(format: "%.0f KB/s", bytesPerSecond / 1000)
}
