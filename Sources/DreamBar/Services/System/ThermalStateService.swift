//
//  ThermalStateService.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import Foundation
import IOKit

// MARK: - IOHIDEventSystem private API bindings (Apple Silicon temp sensors)

// IOHIDEventSystemClient lives in IOKit.framework but its declarations are
// not exposed in the public Swift overlay. We bind to the C symbols by name.
// These APIs are used by `powermetrics`, `iStat Menus`, and many open-source
// monitoring tools; on Apple Silicon they are the only way to read CPU/GPU
// temperatures from user-space because the historical AppleSMC keys (Tp0x)
// were removed in M1+.

@_silgen_name("IOHIDEventSystemClientCreate")
private func IOHIDEventSystemClientCreate(_ allocator: CFAllocator?) -> Unmanaged<AnyObject>?

@_silgen_name("IOHIDEventSystemClientSetMatching")
private func IOHIDEventSystemClientSetMatching(_ client: AnyObject, _ matching: CFDictionary) -> Int32

@_silgen_name("IOHIDEventSystemClientCopyServices")
private func IOHIDEventSystemClientCopyServices(_ client: AnyObject) -> CFArray?

@_silgen_name("IOHIDServiceClientCopyEvent")
private func IOHIDServiceClientCopyEvent(_ service: AnyObject,
                                         _ type: Int64,
                                         _ flags: Int32,
                                         _ timestamp: Int64) -> Unmanaged<AnyObject>?

@_silgen_name("IOHIDServiceClientCopyProperty")
private func IOHIDServiceClientCopyProperty(_ service: AnyObject,
                                            _ key: CFString) -> Unmanaged<CFTypeRef>?

@_silgen_name("IOHIDEventGetFloatValue")
private func IOHIDEventGetFloatValue(_ event: AnyObject, _ field: Int32) -> Double

private let kIOHIDEventTypeTemperature: Int64 = 15
private let kHIDPage_AppleVendor: Int64 = 0xff00
private let kHIDUsage_AppleVendor_TemperatureSensor: Int64 = 0x0005
// Field index = (eventType << 16) | 1 — IOHIDEventField encoding for the
// temperature value field. Equivalent to IOHIDEventFieldBase(15) + 1.
private let kIOHIDEventFieldTemperatureLevel: Int32 = (Int32(kIOHIDEventTypeTemperature) << 16) | 0

// MARK: - SMC reader (Intel Mac fallback)

private let kSMCReadKeyInfo: UInt8 = 9
private let kSMCReadBytes: UInt8 = 5
private let kSMCHandleYPCEvent: UInt32 = 2

private struct SMCKeyData {
    var key: UInt32 = 0
    var vers: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) =
        (0,0,0,0,0,0,0,0)
    var pLimit: (UInt32, UInt32, UInt32, UInt16, UInt16) = (0,0,0,0,0)
    var keyInfo: (UInt32, UInt32, UInt8, UInt8, UInt8, UInt8) = (0,0,0,0,0,0)
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var padding: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) =
        (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
         0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
}

private final class SMCReader {
    private var conn: io_connect_t = 0
    private var isOpen = false

    init() {
        for name in ["AppleSMC", "AppleSMCRTKit"] {
            var iter: io_iterator_t = 0
            let kr = IOServiceGetMatchingServices(kIOMainPortDefault,
                                                  IOServiceMatching(name), &iter)
            guard kr == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iter) }
            let service = IOIteratorNext(iter)
            guard service != 0 else { continue }
            defer { IOObjectRelease(service) }
            if IOServiceOpen(service, mach_task_self_, 0, &conn) == kIOReturnSuccess {
                isOpen = true
                return
            }
        }
    }
    deinit { if isOpen { IOServiceClose(conn) } }

    private func fourCC(_ s: String) -> UInt32 {
        s.utf8.prefix(4).reduce(0) { ($0 << 8) | UInt32($1) }
    }

    func readTemperature(_ key: String) -> Double? {
        guard isOpen else { return nil }
        var input = SMCKeyData()
        input.key = fourCC(key)
        input.data8 = kSMCReadKeyInfo
        var output = SMCKeyData()
        var size = MemoryLayout<SMCKeyData>.size
        let r1 = withUnsafeMutablePointer(to: &input) { i in
            withUnsafeMutablePointer(to: &output) { o in
                IOConnectCallStructMethod(conn, kSMCHandleYPCEvent,
                                          i, MemoryLayout<SMCKeyData>.size,
                                          o, &size)
            }
        }
        guard r1 == kIOReturnSuccess, output.result == 0 else { return nil }
        input.keyInfo = output.keyInfo
        input.data8 = kSMCReadBytes
        var output2 = SMCKeyData()
        var size2 = MemoryLayout<SMCKeyData>.size
        let r2 = withUnsafeMutablePointer(to: &input) { i in
            withUnsafeMutablePointer(to: &output2) { o in
                IOConnectCallStructMethod(conn, kSMCHandleYPCEvent,
                                          i, MemoryLayout<SMCKeyData>.size,
                                          o, &size2)
            }
        }
        guard r2 == kIOReturnSuccess, output2.result == 0 else { return nil }
        let raw = Double((UInt16(output2.bytes.0) << 8) | UInt16(output2.bytes.1)) / 256.0
        return (raw > 1 && raw < 200) ? raw : nil
    }
}

// MARK: - IOHID temperature reader (Apple Silicon)

private final class IOHIDTemperatureReader {
    private let client: AnyObject?

    init() {
        guard let raw = IOHIDEventSystemClientCreate(kCFAllocatorDefault) else {
            client = nil
            return
        }
        let c = raw.takeRetainedValue()
        // Match all temperature sensor services exposed by the AppleVendor
        // HID page. macOS surfaces SOC, p-cluster and e-cluster temperature
        // sensors here on Apple Silicon.
        let matching: [String: Any] = [
            "PrimaryUsagePage": kHIDPage_AppleVendor,
            "PrimaryUsage": kHIDUsage_AppleVendor_TemperatureSensor
        ]
        _ = IOHIDEventSystemClientSetMatching(c, matching as CFDictionary)
        client = c
    }

    /// Returns the median CPU sensor temperature in °C, or `nil` if no
    /// temperature events could be obtained.
    ///
    /// We restrict matching to **`pACC`** and **`eACC`** sensors (the P-cluster
    /// and E-cluster MTR sensors that report core die temperatures). Earlier
    /// versions also included `SOC` and `PMU` sensors, but those occasionally
    /// reported wildly different values (sometimes near room temperature,
    /// sometimes far above 150 °C when uncalibrated), causing the displayed
    /// reading to bounce between 62 and 180 °C. Median across only-cluster
    /// sensors with a 20…110 °C sanity band gives a stable and meaningful
    /// reading on M-series hardware.
    func readCPUTemperature() -> Double? {
        guard let client else { return nil }
        guard let services = IOHIDEventSystemClientCopyServices(client) as? [AnyObject] else {
            return nil
        }
        var values: [Double] = []
        for service in services {
            let name = (IOHIDServiceClientCopyProperty(service, "Product" as CFString)?
                .takeRetainedValue() as? String) ?? ""
            // Only the per-cluster MTR sensors. Anything else is excluded.
            let isCoreCluster = name.contains("pACC MTR")
                             || name.contains("eACC MTR")
                             || name.contains("tdie")
            guard isCoreCluster else { continue }

            guard let raw = IOHIDServiceClientCopyEvent(service, kIOHIDEventTypeTemperature, 0, 0) else {
                continue
            }
            let event = raw.takeRetainedValue()
            let value = IOHIDEventGetFloatValue(event, kIOHIDEventFieldTemperatureLevel)
            // Throttle bound is ~100 °C on Apple Silicon. Reject anything
            // outside a generous 20…110 °C window — those readings are
            // either uncalibrated sensors or transient spikes.
            if value >= 20 && value <= 110 { values.append(value) }
        }
        guard !values.isEmpty else { return nil }
        // Median rather than mean: a single outlier sensor can't yank the
        // displayed value around, which prevents the user-visible flicker.
        let sorted = values.sorted()
        if sorted.count % 2 == 1 {
            return sorted[sorted.count / 2]
        }
        let mid = sorted.count / 2
        return (sorted[mid - 1] + sorted[mid]) / 2
    }
}

// MARK: - Service

/// Publishes the system thermal state and an instantaneous CPU temperature
/// reading. Uses IOHIDEventSystem on Apple Silicon (where the SMC keys for
/// CPU temperature were removed) and falls back to the AppleSMC SMC reader on
/// Intel Macs.
final class ThermalStateService: ObservableObject {

    @Published var state: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState
    @Published var cpuTemperature: Double? = nil

    private let smc = SMCReader()
    private let hid = IOHIDTemperatureReader()
    private var timer: Timer?
    /// Exponentially-smoothed temperature so single-sample noise doesn't make
    /// the displayed number jump (e.g. from 62 to 78 in one tick).
    private var smoothed: Double?

    var stateText: String {
        switch state {
        case .nominal:  return "Normal"
        case .fair:     return "Fair"
        case .serious:  return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }

    init() {
        // Monitoring started externally
    }

    deinit { timer?.invalidate() }

    func startMonitoring() {
        update()
        timer = Timer.commonScheduled(interval: 4, repeats: true) { [weak self] in
            self?.update()
        }
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    private func update() {
        let current = ProcessInfo.processInfo.thermalState

        // Prefer the IOHID path — it works on Apple Silicon, which is the
        // overwhelmingly common case in 2026.
        var raw: Double? = hid.readCPUTemperature()

        if raw == nil {
            // Intel-Mac fallback: try the canonical SMC keys for CPU die /
            // proximity sensors.
            let intelKeys = ["TC0P", "TC0D", "TCXC", "TC0E", "TC1C", "Ts0P"]
            for key in intelKeys {
                if let t = smc.readTemperature(key) { raw = t; break }
            }
        }

        let smoothedNext: Double?
        if let r = raw {
            if let s = smoothed {
                smoothedNext = s * 0.6 + r * 0.4
            } else {
                smoothedNext = r
            }
        } else {
            smoothedNext = nil
        }
        self.smoothed = smoothedNext

        DispatchQueue.main.async {
            self.state = current
            self.cpuTemperature = smoothedNext
        }
    }
}
