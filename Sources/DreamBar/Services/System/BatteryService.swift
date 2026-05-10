import Foundation
import IOKit
import IOKit.ps

final class BatteryService: ObservableObject {

    @Published var batteryLevel: Int = 0
    @Published var isCharging: Bool = false
    @Published var timeRemainingMinutes: Int = -1   // -1 = unknown

    private var timer: Timer?

    var batteryIconName: String {
        if isCharging {
            return "battery.100.bolt"
        }
        switch batteryLevel {
        case 0..<12:  return "battery.0"
        case 12..<37: return "battery.25"
        case 37..<62: return "battery.50"
        case 62..<87: return "battery.75"
        default:      return "battery.100"
        }
    }

    init() {
        // Monitoring started externally
    }

    deinit {
        timer?.invalidate()
    }

    func startMonitoring() {
        update()
        timer = Timer.commonScheduled(interval: 60, repeats: true) { [weak self] in
            self?.update()
        }
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    private func update() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return }

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue()
                                as? [String: Any]
            else { continue }

            let current  = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max      = desc[kIOPSMaxCapacityKey]     as? Int ?? 100
            let charging = desc[kIOPSIsChargingKey]      as? Bool ?? false

            let level = max > 0 ? (current * 100) / max : 0

            var minutes = -1
            if charging {
                minutes = desc[kIOPSTimeToFullChargeKey] as? Int ?? -1
            } else {
                minutes = desc[kIOPSTimeToEmptyKey] as? Int ?? -1
            }

            DispatchQueue.main.async {
                self.batteryLevel          = level
                self.isCharging            = charging
                self.timeRemainingMinutes  = minutes
            }
            break   // use first source only
        }
    }
}
