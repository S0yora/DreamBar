import Foundation
import Combine
import Darwin

struct SystemHealthStats {
    // CPU
    var cpuUsage: Double = 0.0
    var cpuUser: Double = 0.0
    var cpuSystem: Double = 0.0
    var cpuIdle: Double = 0.0
    
    // Memory
    var memoryUsed: UInt64 = 0
    var memoryTotal: UInt64 = 0
    var memoryPressure: Double = 0.0
    var memoryAvailable: UInt64 {
        memoryTotal - memoryUsed
    }
    
    // Disk
    var diskUsed: UInt64 = 0
    var diskTotal: UInt64 = 0
    var diskFree: UInt64 {
        diskTotal - diskUsed
    }
    var diskUsagePercent: Double {
        guard diskTotal > 0 else { return 0 }
        return Double(diskUsed) / Double(diskTotal) * 100
    }
    
    // Formatted values
    var memoryUsedFormatted: String { formatMemoryBytes(memoryUsed) }
    var memoryTotalFormatted: String { formatMemoryBytes(memoryTotal) }
    var diskUsedFormatted: String { formatDiskBytes(diskUsed) }
    var diskTotalFormatted: String { formatDiskBytes(diskTotal) }
    var diskFreeFormatted: String { formatDiskBytes(diskFree) }

    private func formatMemoryBytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1024.0 / 1024.0 / 1024.0
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        let mb = Double(bytes) / 1024.0 / 1024.0
        return String(format: "%.0f MB", mb)
    }

    private func formatDiskBytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1000.0 / 1000.0 / 1000.0
        if gb >= 1 { return String(format: "%.1f GB", gb) }
        let mb = Double(bytes) / 1000.0 / 1000.0
        return String(format: "%.0f MB", mb)
    }
}

class SystemHealthService: ObservableObject {
    @Published var stats = SystemHealthStats()
    @Published var cpuHistory: [Double] = Array(repeating: 0, count: 20)
    @Published var memoryHistory: [Double] = Array(repeating: 0, count: 20)
    
    private var timer: Timer?
    
    init() {
        // Monitoring started externally
    }
    
    deinit {
        stopMonitoring()
    }
    
    func startMonitoring() {
        updateStats()
        timer = Timer.commonScheduled(interval: 2.0, repeats: true) { [weak self] in
            self?.updateStats()
        }
    }
    
    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }
    
    func updateStats() {
        updateCPUUsage()
        updateMemoryUsage()
        updateDiskUsage()
        
        DispatchQueue.main.async {
            self.cpuHistory.append(self.stats.cpuUsage)
            if self.cpuHistory.count > 20 {
                self.cpuHistory.removeFirst()
            }
            
            self.memoryHistory.append(self.stats.memoryPressure)
            if self.memoryHistory.count > 20 {
                self.memoryHistory.removeFirst()
            }
        }
    }
    
    private func updateCPUUsage() {
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0
        var numCPUs: natural_t = 0
        
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPUs, &cpuInfo, &numCPUInfo)
        
        guard result == KERN_SUCCESS, let cpuInfo = cpuInfo else {
            return
        }
        
        var totalUser: Double = 0
        var totalSystem: Double = 0
        var totalIdle: Double = 0
        var totalNice: Double = 0
        
        let numCPUsInt = Int(numCPUs)
        for i in 0..<numCPUsInt {
            let offset = Int(CPU_STATE_MAX) * i
            totalUser += Double(cpuInfo[offset + Int(CPU_STATE_USER)])
            totalSystem += Double(cpuInfo[offset + Int(CPU_STATE_SYSTEM)])
            totalIdle += Double(cpuInfo[offset + Int(CPU_STATE_IDLE)])
            totalNice += Double(cpuInfo[offset + Int(CPU_STATE_NICE)])
        }
        
        let total = totalUser + totalSystem + totalIdle + totalNice
        
        if total > 0 {
            stats.cpuUsage = ((totalUser + totalSystem + totalNice) / total) * 100
            stats.cpuUser = (totalUser / total) * 100
            stats.cpuSystem = (totalSystem / total) * 100
            stats.cpuIdle = (totalIdle / total) * 100
        }
        
        let cpuInfoSize = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
        vm_deallocate(mach_task_self_, vm_address_t(bitPattern: cpuInfo), cpuInfoSize)
    }
    
    private func updateMemoryUsage() {
        var stat = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        
        let result = withUnsafeMutablePointer(to: &stat) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        
        guard result == KERN_SUCCESS else { return }
        
        let pageSize = UInt64(vm_kernel_page_size)
        
        let wired = UInt64(stat.wire_count) * pageSize
        let compressed = UInt64(stat.compressor_page_count) * pageSize
        let purgeable = UInt64(stat.purgeable_count) * pageSize
        let internalPages = UInt64(stat.internal_page_count) * pageSize
        
        let appMemory = internalPages > purgeable ? internalPages - purgeable : 0
        stats.memoryUsed  = appMemory + wired + compressed
        // Use actual physical RAM as the total (not a derived sum which underestimates)
        stats.memoryTotal = ProcessInfo.processInfo.physicalMemory
        let safeTotal = max(stats.memoryTotal, 1)
        stats.memoryPressure = Double(stats.memoryUsed) / Double(safeTotal) * 100
    }
    
    private func updateDiskUsage() {
        let url = URL(fileURLWithPath: "/")
        do {
            let values = try url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
            if let total = values.volumeTotalCapacity,
               let available = values.volumeAvailableCapacityForImportantUsage {
                stats.diskTotal = UInt64(total)
                stats.diskUsed = UInt64(total - Int(available))
            }
        } catch {
            print("Failed to get disk space: \(error)")
        }
    }
}