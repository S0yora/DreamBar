import Foundation
import Metal
import IOKit

final class GPUService: ObservableObject {

    @Published var deviceName: String    = "—"
    @Published var usagePercent: Double  = 0.0
    @Published var memoryUsedMB: Int     = 0
    @Published var memoryTotalMB: Int    = 0

    private var timer: Timer?
    private var metalDevice: MTLDevice?

    init() {
        metalDevice = MTLCreateSystemDefaultDevice()
        if let dev = metalDevice {
            deviceName = dev.name
        }
    }

    deinit {
        timer?.invalidate()
    }

    func startMonitoring() {
        update()
        timer = Timer.commonScheduled(interval: 2, repeats: true) { [weak self] in
            self?.update()
        }
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    private func update() {
        let (usage, memUsed) = readIOAcceleratorStats()
        let total = Int(ProcessInfo.processInfo.physicalMemory) / 1_048_576

        DispatchQueue.main.async {
            self.usagePercent  = usage
            self.memoryUsedMB  = memUsed
            self.memoryTotalMB = total
        }
    }

    // MARK: - IOAccelerator GPU stats (usage + memory)

    private func readIOAcceleratorStats() -> (usage: Double, memoryUsedMB: Int) {
        var usage: Double = 0.0
        var memoryUsedMB: Int = 0

        let matchingDict = IOServiceMatching("IOAccelerator")
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matchingDict, &iterator) == KERN_SUCCESS else {
            return (usage, memoryUsedMB)
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }

            var props: Unmanaged<CFMutableDictionary>?
            let kr = IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0)
            guard kr == KERN_SUCCESS,
                  let cfProps = props?.takeRetainedValue() as? [String: Any],
                  let perf = cfProps["PerformanceStatistics"] as? [String: Any]
            else { continue }

            // GPU utilization
            if let v = perf["Device Utilization %"] as? Double { usage = v }
            else if let v = perf["Device Utilization %"] as? Int { usage = Double(v) }
            else if let v = perf["GPU Core Utilization"] as? Double { usage = v * 100.0 }
            else if let v = perf["GPU Core Utilization"] as? Int { usage = Double(v) * 100.0 }

            // GPU memory in use (bytes → MB)
            if let v = perf["In use system memory"] as? Int {
                memoryUsedMB = v / 1_048_576
            } else if let v = perf["In use system memory"] as? Int64 {
                memoryUsedMB = Int(v) / 1_048_576
            } else if let v = perf["inUseSystemMemory"] as? Int {
                memoryUsedMB = v / 1_048_576
            }

            if usage > 0 || memoryUsedMB > 0 { break }
        }

        return (usage, memoryUsedMB)
    }
}
