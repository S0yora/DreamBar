import Foundation
import Combine
import Darwin

struct ProcessorStats {
    var usage: Double = 0.0
    var coreCount: Int = 0
}

class ProcessorStatsService: ObservableObject {
    @Published var stats = ProcessorStats()
    @Published var usageHistory: [Double] = []
    
    private var timer: Timer?
    
    // Previous CPU ticks for calculating delta
    private var prevUser: UInt64 = 0
    private var prevSystem: UInt64 = 0
    private var prevIdle: UInt64 = 0
    private var prevNice: UInt64 = 0
    private var firstReading = true
    
    init() {
        // Monitoring started externally
    }
    
    deinit {
        stopMonitoring()
    }
    
    func startMonitoring() {
        // Get initial core count (doesn't change)
        stats.coreCount = getCoreCount()
        
        // Take first reading immediately
        takeCpuReading()
        
        // Start timer for periodic updates
        timer = Timer.commonScheduled(interval: 1.0, repeats: true) { [weak self] in
            self?.updateProcessorStats()
        }
    }
    
    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }
    
    private func updateProcessorStats() {
        let usage = calculateCpuUsage()
        stats.usage = usage
        usageHistory.append(usage)
        if usageHistory.count > 60 { usageHistory.removeFirst() }
    }
    
    private func takeCpuReading() {
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0
        var numCPUs: natural_t = 0
        
        let err = host_processor_info(mach_host_self(),
                                       PROCESSOR_CPU_LOAD_INFO,
                                       &numCPUs,
                                       &cpuInfo,
                                       &numCPUInfo)
        
        guard err == KERN_SUCCESS, let cpuInfo = cpuInfo else {
            return
        }
        
        var totalUser: UInt64 = 0
        var totalSystem: UInt64 = 0
        var totalNice: UInt64 = 0
        var totalIdle: UInt64 = 0
        
        for i in 0..<Int(numCPUs) {
            let cpuOffset = Int(CPU_STATE_MAX) * i
            totalUser += UInt64(cpuInfo[cpuOffset + Int(CPU_STATE_USER)])
            totalSystem += UInt64(cpuInfo[cpuOffset + Int(CPU_STATE_SYSTEM)])
            totalNice += UInt64(cpuInfo[cpuOffset + Int(CPU_STATE_NICE)])
            totalIdle += UInt64(cpuInfo[cpuOffset + Int(CPU_STATE_IDLE)])
        }
        
        // Store as previous values
        prevUser = totalUser
        prevSystem = totalSystem
        prevNice = totalNice
        prevIdle = totalIdle
    }
    
    private func calculateCpuUsage() -> Double {
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0
        var numCPUs: natural_t = 0
        
        let err = host_processor_info(mach_host_self(),
                                       PROCESSOR_CPU_LOAD_INFO,
                                       &numCPUs,
                                       &cpuInfo,
                                       &numCPUInfo)
        
        guard err == KERN_SUCCESS, let cpuInfo = cpuInfo else {
            return 0.0
        }
        
        var totalUser: UInt64 = 0
        var totalSystem: UInt64 = 0
        var totalNice: UInt64 = 0
        var totalIdle: UInt64 = 0
        
        for i in 0..<Int(numCPUs) {
            let cpuOffset = Int(CPU_STATE_MAX) * i
            totalUser += UInt64(cpuInfo[cpuOffset + Int(CPU_STATE_USER)])
            totalSystem += UInt64(cpuInfo[cpuOffset + Int(CPU_STATE_SYSTEM)])
            totalNice += UInt64(cpuInfo[cpuOffset + Int(CPU_STATE_NICE)])
            totalIdle += UInt64(cpuInfo[cpuOffset + Int(CPU_STATE_IDLE)])
        }
        
        // Calculate deltas
        let diffUser = totalUser &- prevUser
        let diffSystem = totalSystem &- prevSystem
        let diffNice = totalNice &- prevNice
        let diffIdle = totalIdle &- prevIdle
        
        // Update previous values
        prevUser = totalUser
        prevSystem = totalSystem
        prevNice = totalNice
        prevIdle = totalIdle
        
        let totalDiff = Double(diffUser + diffSystem + diffNice + diffIdle)
        if totalDiff == 0 { return 0.0 }
        
        let usage = (Double(diffUser + diffSystem + diffNice) / totalDiff) * 100.0
        return usage
    }
    
    private func getCoreCount() -> Int {
        return ProcessInfo.processInfo.activeProcessorCount
    }
}