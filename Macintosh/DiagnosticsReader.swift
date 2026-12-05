import Foundation
#if os(iOS)
import UIKit
#endif

// MARK: - DiagnosticsReader
//
// APP STORE LIMITS — read this before changing anything:
//  • iOS: there is NO public API for serial number, model identifier
//    (e.g. iPhone17,2), battery cycle count, battery health %, or SMART.
//    Any code that reads those uses private APIs and WILL be rejected by
//    App Store review. On iOS we use only: UIDevice (model family / system
//    version), UIDevice battery level/state (with batteryMonitoringEnabled),
//    and FileManager volume capacity. Everything else is manual entry.
//  • macOS: system_profiler and ioreg are public command-line tools.
//    A sandboxed App Store Mac app can run them via Process, but the
//    sandbox may restrict some fields. The reader below degrades
//    gracefully: if a field is unavailable it stays empty and the
//    employee fills it in manually. Never invent a value.
//  • Apple Diagnostics (hold D at startup) remains Apple's own hardware
//    test and is the most reliable deep hardware check — this app does
//    not replace it.

enum DiagnosticsReader {

    static func collect(for family: DeviceFamily) async -> DiagnosticsResult {
        #if os(macOS)
        if family == .mac { return await collectMac() }
        #endif
        return collectIOS()
    }

    // MARK: iOS — public APIs only
    static func collectIOS() -> DiagnosticsResult {
        var r = DiagnosticsResult()
        r.source = "iOS public APIs"
        #if os(iOS)
        let device = UIDevice.current
        r.modelIdentifier = device.model          // "iPhone" / "iPad" — family only, not exact model
        r.systemVersion = "\(device.systemName) \(device.systemVersion)"
        device.isBatteryMonitoringEnabled = true
        let level = device.batteryLevel
        r.batteryLevel = level < 0 ? "—" : "\(Int(level * 100))%"
        // Battery state is shown in the UI from UIDevice directly; not stored here.
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
           let total = attrs[.systemSize] as? NSNumber,
           let free = attrs[.systemFreeSize] as? NSNumber {
            r.storageTotal = ByteCountFormatter.string(fromByteCount: total.int64Value, countStyle: .file)
            r.storageFree = ByteCountFormatter.string(fromByteCount: free.int64Value, countStyle: .file)
        }
        // Serial, cycle count, battery health: NOT available on iOS. Left blank on purpose.
        r.batteryHealth = ""
        r.batteryCycleCount = ""
        #endif
        r.collectedAt = Date()
        return r
    }

    // MARK: macOS — system_profiler + ioreg via Process (public tools, user permission)
    #if os(macOS)
    static func collectMac() async -> DiagnosticsResult {
        var r = DiagnosticsResult()
        r.source = "macOS system_profiler / ioreg"
        let hw = await run("/usr/sbin/system_profiler", ["SPHardwareDataType", "-json"])
        let power = await run("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"])
        let storage = await run("/usr/sbin/system_profiler", ["SPStorageDataType", "-json"])
        let ioreg = await run("/usr/sbin/ioreg", ["-r", "-d", "1", "-k", "BatteryHealth", "-k", "CycleCount", "-k", "MaxCapacity", "-k", "DesignCapacity"])

        r.modelIdentifier = jsonString(hw, path: ["SPHardwareDataType", 0, "machine_model"]) ?? ""
        r.serialNumber = jsonString(hw, path: ["SPHardwareDataType", 0, "serial_number"]) ?? ""
        r.chip = jsonString(hw, path: ["SPHardwareDataType", 0, "chip_type"]) ?? ""
        r.memoryRAM = jsonString(hw, path: ["SPHardwareDataType", 0, "physical_memory"]) ?? ""
        r.systemVersion = jsonString(hw, path: ["SPHardwareDataType", 0, "os_version"]) ?? ""
        r.batteryHealth = jsonString(power, path: ["SPPowerDataType", 0, "sppower_battery_health_info", "sppower_battery_health"]) ?? ""
        r.batteryCycleCount = jsonString(power, path: ["SPPowerDataType", 0, "sppower_battery_health_info", "sppower_battery_cycle_count"]) ?? ""
        r.storageTotal = jsonString(storage, path: ["SPStorageDataType", 0, "spstorage_total"]) ?? ""
        r.storageFree = jsonString(storage, path: ["SPStorageDataType", 0, "spstorage_free"]) ?? ""
        r.rawSummary = "ioreg battery fields: \(ioreg.prefix(400))"
        r.collectedAt = Date()
        return r
    }

    private static func run(_ launchPath: String, _ args: [String]) async -> String {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: launchPath)
                p.arguments = args
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = Pipe()
                do {
                    try p.run()
                    p.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    cont.resume(returning: String(data: data, encoding: .utf8) ?? "")
                } catch {
                    cont.resume(returning: "")
                }
            }
        }
    }

    private static func jsonString(_ text: String, path: [Any]) -> String? {
        guard let data = text.data(using: .utf8),
              var current: Any = try? JSONSerialization.jsonObject(with: data) else { return nil }
        for step in path {
            if let key = step as? String, let dict = current as? [String: Any] {
                guard let next = dict[key] else { return nil }
                current = next
            } else if let idx = step as? Int, let arr = current as? [Any] {
                guard arr.indices.contains(idx) else { return nil }
                current = arr[idx]
            } else { return nil }
        }
        if let s = current as? String { return s }
        if let n = current as? NSNumber { return n.stringValue }
        return nil
    }
    #endif
}
