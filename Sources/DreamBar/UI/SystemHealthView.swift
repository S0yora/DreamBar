import SwiftUI

struct SystemHealthView: View {
    @StateObject private var healthService = SystemHealthService()
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                Text("System Health")
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundStyle(.secondary)
                
                Spacer()
                
                // Overall status indicator
                Circle()
                    .fill(overallStatusColor)
                    .frame(width: 8, height: 8)
            }
            
            // CPU Section
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "cpu")
                        .font(.caption)
                        .foregroundStyle(.blue)
                    Text("CPU")
                        .font(.caption2)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f%%", healthService.stats.cpuUsage))
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundStyle(cpuColor)
                        .monospacedDigit()
                }
                
                // CPU Progress bar
                ProgressView(value: healthService.stats.cpuUsage / 100)
                    .progressViewStyle(LinearProgressViewStyle(tint: cpuColor))
                    .scaleEffect(x: 1, y: 0.6, anchor: .leading)
                
                // CPU Mini chart
                StatGraphView(
                    data: healthService.cpuHistory,
                    color: .blue,
                    minRange: 0, maxRange: 100
                )
                .frame(height: 20)
            }
            
            // Memory Section
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "memorychip")
                        .font(.caption)
                        .foregroundStyle(.purple)
                    Text("Memory")
                        .font(.caption2)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(healthService.stats.memoryUsedFormatted) / \(healthService.stats.memoryTotalFormatted)")
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundStyle(memoryColor)
                        .monospacedDigit()
                }
                
                // Memory Progress bar
                ProgressView(value: healthService.stats.memoryPressure / 100)
                    .progressViewStyle(LinearProgressViewStyle(tint: memoryColor))
                    .scaleEffect(x: 1, y: 0.6, anchor: .leading)
                
                // Memory Mini chart
                StatGraphView(
                    data: healthService.memoryHistory,
                    color: .purple,
                    minRange: 0, maxRange: 100
                )
                .frame(height: 20)
            }
            
            // Disk Section
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "internaldrive")
                        .font(.caption)
                        .foregroundStyle(.green)
                    Text("Disk")
                        .font(.caption2)
                        .fontWeight(.medium)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(healthService.stats.diskUsedFormatted) / \(healthService.stats.diskTotalFormatted)")
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundStyle(diskColor)
                        .monospacedDigit()
                }
                
                // Disk Progress bar
                ProgressView(value: healthService.stats.diskUsagePercent / 100)
                    .progressViewStyle(LinearProgressViewStyle(tint: diskColor))
                    .scaleEffect(x: 1, y: 0.6, anchor: .leading)
            }
        }
    }
    
    private var overallStatusColor: Color {
        let cpuLevel = healthService.stats.cpuUsage
        let memLevel = healthService.stats.memoryPressure
        let diskLevel = healthService.stats.diskUsagePercent
        
        let maxLevel = max(cpuLevel, memLevel, diskLevel)
        
        if maxLevel < 70 {
            return .green
        } else if maxLevel < 85 {
            return .yellow
        } else if maxLevel < 95 {
            return .orange
        } else {
            return .red
        }
    }
    
    private var cpuColor: Color {
        let level = healthService.stats.cpuUsage
        if level < 70 { return .green }
        if level < 85 { return .yellow }
        if level < 95 { return .orange }
        return .red
    }
    
    private var memoryColor: Color {
        let level = healthService.stats.memoryPressure
        if level < 70 { return .green }
        if level < 85 { return .yellow }
        if level < 95 { return .orange }
        return .red
    }
    
    private var diskColor: Color {
        let level = healthService.stats.diskUsagePercent
        if level < 70 { return .green }
        if level < 85 { return .yellow }
        if level < 95 { return .orange }
        return .red
    }
}