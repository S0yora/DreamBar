import SwiftUI
import Charts
import AppKit

// MARK: - Main View

struct DetailedStatusView: View {
    @StateObject private var net      = NetworkStatsService()
    @StateObject private var traffic  = TrafficService.shared
    @StateObject private var vpnSvc   = VPNStatusService()
    @StateObject private var publicIP = PublicIPService()
    @StateObject private var captive  = CaptivePortalService()
    @StateObject private var netEvt   = NetworkEventsService()
    @StateObject private var proc     = ProcessorStatsService()
    @StateObject private var gpu      = GPUService()
    @StateObject private var health   = SystemHealthService()
    @StateObject private var battery  = BatteryService()
    @StateObject private var thermal  = ThermalStateService()
    @StateObject private var topProc  = TopProcessesService()
    @StateObject private var wifiScanner = WiFiChannelScanner()

    @EnvironmentObject var menuBarState: MenuBarState

    @AppStorage("sectionOrder2")    private var orderData:    Data = Data()
    @AppStorage("hiddenSections2")  private var hiddenData:   Data = Data()
    @AppStorage("collapsed_sections") private var collapsedData: Data = Data()

    @State private var sections:  [StatSection] = StatSection.defaultOrder
    @State private var hidden:    Set<StatSection> = []
    @State private var collapsed: Set<StatSection> = []
    @State private var isEditing = false

    @State private var prevRSSI: Int = 0

    var visibleSections: [StatSection] {
        sections.filter { !hidden.contains($0) }
    }

    var body: some View {
        Group {
            if isEditing { editView } else { normalView }
        }
        .frame(width: 340, height: menuBarState.panelHeight)
        .ignoresSafeArea()
        .onAppear { 
            loadState()
            prevRSSI = net.stats.rssi 
            net.startMonitoring()
            proc.startMonitoring()
            health.startMonitoring()
            topProc.startMonitoring()
            battery.startMonitoring()
            gpu.startMonitoring()
            thermal.startMonitoring()
        }
        .onDisappear {
            net.stopMonitoring()
            proc.stopMonitoring()
            health.stopMonitoring()
            topProc.stopMonitoring()
            battery.stopMonitoring()
            gpu.stopMonitoring()
            thermal.stopMonitoring()
        }
        .onChange(of: net.stats.rssi) { _, rssi in
            netEvt.recordSignal(rssi: rssi)
        }
        // Continuously publish the latest stats text into the shared holder
        // so the right-click Copy / Share menu items have something to copy
        // even when the popup panel is closed at the moment of click.
        .task {
            while !Task.isCancelled {
                StatsTextHolder.shared.text = statsText()
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
    }

    // MARK: Normal view

    private var normalView: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                insetDivider()
                ForEach(visibleSections) { section in
                    sectionView(section)
                    insetDivider()
                }
            }
        }
        .scrollIndicators(.hidden)
        .onReceive(NotificationCenter.default.publisher(for: .dreamBarCopyStats))  { _ in copyStats() }
        .onReceive(NotificationCenter.default.publisher(for: .dreamBarShareStats)) { _ in shareStats() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("DreamBar").font(.headline)
                Text("Live network diagnostics".localized).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { copyStats() } label: {
                Image(systemName: "doc.on.doc").foregroundStyle(.secondary)
            }.buttonStyle(.plain).help("Copy statistics".localized)

            Button { shareStats() } label: {
                Image(systemName: "square.and.arrow.up").foregroundStyle(.secondary)
            }.buttonStyle(.plain).help("Share statistics".localized)

            Button { withAnimation { isEditing = true } } label: {
                Image(systemName: "pencil").foregroundStyle(.secondary)
            }.buttonStyle(.plain).help("Edit Sections".localized)

            Button {
                AppKitSettingsBridge.shared.openSettings()
            } label: {
                Image(systemName: "gearshape").foregroundStyle(.secondary)
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: Edit view — full-row drag-and-drop + eye toggle

    private var editView: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Edit Sections".localized).font(.headline)
                Spacer()
                Button("Done".localized) { withAnimation { isEditing = false } }.font(.headline)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            // List + .onMove proved fiddly on macOS — drop targets were tiny
            // and the row often snapped back when the cursor wasn't on the
            // exact separator line. We instead use full-row .draggable +
            // .dropDestination so the entire visible row is a valid drag
            // source and drop target.
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(sections, id: \.self) { section in
                        EditSectionRow(
                            section: section,
                            isHidden: hidden.contains(section),
                            isDropTarget: dropTarget == section,
                            onToggle: { toggleHidden(section) },
                            onDropped: { dropped in
                                handleSectionDrop(dropped: dropped, onto: section)
                            },
                            onTargetChanged: { hovering in
                                dropTarget = hovering ? section : (dropTarget == section ? nil : dropTarget)
                            })
                        Divider().padding(.horizontal, 12)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    @State private var dropTarget: StatSection? = nil

    private func handleSectionDrop(dropped: StatSection, onto target: StatSection) {
        guard dropped != target,
              let from = sections.firstIndex(of: dropped),
              let to = sections.firstIndex(of: target) else { return }
        var newOrder = sections
        newOrder.remove(at: from)
        let insertIdx = to > from ? to : to
        newOrder.insert(dropped, at: insertIdx)
        withAnimation(.easeInOut(duration: 0.18)) { sections = newOrder }
        dropTarget = nil
        saveOrder()
    }

    // MARK: Section dispatcher

    @ViewBuilder
    private func sectionView(_ section: StatSection) -> some View {
        let isCollapsed = collapsed.contains(section)
        CollapsibleSection(
            section.displayName,
            isCollapsed: isCollapsed,
            onToggle: { toggleCollapsed(section) },
            trailingButton: trailingButton(for: section)
        ) {
            sectionContent(section)
        }
    }

    @ViewBuilder
    private func sectionContent(_ section: StatSection) -> some View {
        switch section {
        case .wifi:          wifiContent
        case .traffic:       trafficContent
        case .vpn:           vpnContent
        case .publicIP:      publicIPContent
        case .connection:    connectionContent
        case .router:        routerContent
        case .dns:           dnsContent
        case .internet:      internetContent
        case .captivePortal: captiveContent
        case .dnsSwitcher:   DNSSwitcherView().padding(.bottom, 4)
        case .wifiChannels:  WiFiChannelScannerView(scanner: wifiScanner).padding(.bottom, 4)
        case .networkEvents: networkEventsContent
        case .processor:     processorContent
        case .gpu:           gpuContent
        case .memory:        memoryContent
        case .disk:          diskContent
        case .battery:       batteryContent
        case .thermalState:  thermalContent
        case .topProcesses:  topProcessesContent
        }
    }

    private func trailingButton(for section: StatSection) -> AnyView? {
        switch section {
        case .vpn:
            return AnyView(
                Button { vpnSvc.refresh() } label: {
                    Image(systemName: "arrow.clockwise").foregroundStyle(.secondary)
                }.buttonStyle(.plain)
            )
        case .publicIP:
            return AnyView(
                Button { publicIP.refresh() } label: {
                    Image(systemName: "arrow.clockwise").foregroundStyle(.secondary)
                }.buttonStyle(.plain)
            )
        case .wifiChannels:
            return AnyView(WiFiScanButton(scanner: wifiScanner))
        default:
            return nil
        }
    }

    // MARK: - Section contents

    // Wi-Fi
    private var wifiContent: some View {
        VStack(spacing: 0) {
            let disconnected = net.stats.ssid == "Disconnected" || net.stats.ssid == "No Interface"
            // Quality is computed from a 5-sample moving average of RSSI so
            // the displayed status doesn't toggle every second when the radio
            // momentarily drops a few dBm.
            let smoothed = smoothedRSSI(samples: net.signalHistory, current: net.stats.rssi)
            SimpleRow("Wi-Fi".localized,     net.stats.ssid,
                      valueColor: disconnected ? .red : .primary, bold: true)
            SimpleRow("Band".localized,      net.stats.band)
            SimpleRow("Quality".localized,   signalQualityText(smoothed),
                      valueColor: signalQualityColor(smoothed),
                      prefix: "circle.fill", prefixColor: signalQualityColor(smoothed))
            SimpleRow("Download".localized,  traffic.formattedDownloadSpeed,
                      valueColor: .green, prefix: "arrow.down", prefixColor: .green)
            SimpleRow("Upload".localized,    traffic.formattedUploadSpeed,
                      valueColor: .blue,  prefix: "arrow.up",  prefixColor: .blue)
        }
    }

    /// Returns the average of the most recent up-to-5 RSSI samples, falling
    /// back to the current value when the history is empty (e.g. just after
    /// the popup opens for the first time). Smoothing this way keeps the
    /// "Excellent / Good / Fair" badge stable when the live RSSI value
    /// momentarily dips by a few dBm.
    private func smoothedRSSI(samples: [Int], current: Int) -> Int {
        let window = samples.suffix(5)
        guard !window.isEmpty else { return current }
        let sum = window.reduce(0, +)
        return Int((Double(sum) / Double(window.count)).rounded())
    }

    // Traffic
    private var trafficContent: some View {
        VStack(spacing: 0) {
            ChartRow("Download".localized, traffic.formatBytes(traffic.totalReceived), valueColor: .green,
                     data: traffic.downloadHistory, chartColor: .green,
                     lo: 0, hi: maxOrOne(traffic.downloadHistory))
            ChartRow("Upload".localized,   traffic.formatBytes(traffic.totalSent),    valueColor: .blue,
                     data: traffic.uploadHistory,   chartColor: .blue,
                     lo: 0, hi: maxOrOne(traffic.uploadHistory))
            let combined = zip(traffic.downloadHistory, traffic.uploadHistory).map { $0 + $1 }
            ChartRow("Total".localized,
                     traffic.formatBytes(traffic.totalReceived + traffic.totalSent),
                     valueColor: .pink,
                     data: combined, chartColor: .pink, lo: 0, hi: maxOrOne(combined))
        }
    }

    // VPN
    private var vpnContent: some View {
        Group {
            if let vpn = vpnSvc.activeConnection {
                VStack(spacing: 0) {
                    SimpleRow("Name".localized, vpn.name, bold: true)
                    SimpleRow("Type".localized, vpn.type.rawValue)
                }
            } else {
                SimpleRow("Status".localized, "Not Connected".localized, valueColor: .secondary)
            }
        }
    }

    // Public IP
    private var publicIPContent: some View {
        VStack(spacing: 0) {
            if publicIP.isLoading {
                HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }
                    .padding(.vertical, 8)
            } else {
                SimpleRow("IP Address".localized, publicIP.info.ip, bold: true)
                SimpleRow("Location".localized,   publicIP.info.location)
                SimpleRow("ISP".localized,        publicIP.info.isp)
            }
        }
    }

    // Connection
    private var connectionContent: some View {
        VStack(spacing: 0) {
            ChartRow("Signal".localized, "\(net.stats.rssi) dBm", valueColor: .orange,
                     data: net.signalHistory.map(Double.init),
                     chartColor: .orange, lo: -100, hi: -30)
            ChartRow("Noise".localized,  "\(net.stats.noise) dBm",  valueColor: .secondary,
                     data: net.noiseHistory.map(Double.init),
                     chartColor: .secondary, lo: -110, hi: -80)
            SimpleRow("Link Rate".localized, "\(Int(net.stats.txRate)) Mbps")
        }
    }

    // Router
    private var routerContent: some View {
        VStack(spacing: 0) {
            ChartRow("Ping".localized,   String(format: "%.0f ms", net.stats.routerPing), valueColor: .green,
                     data: net.routerPingHistory, chartColor: .green, lo: 0,
                     hi: maxOrOne(net.routerPingHistory, floor: 100))
            ChartRow("Jitter".localized, String(format: "%.1f ms", net.stats.routerJitter), valueColor: .yellow,
                     data: jitterHistory(net.routerPingHistory),
                     chartColor: .yellow, lo: 0, hi: 50)
            SimpleRow("Loss".localized, String(format: "%.0f%%", net.stats.routerLoss),
                      valueColor: net.stats.routerLoss > 0 ? .red : .green)
        }
    }

    // DNS
    private var dnsContent: some View {
        VStack(spacing: 0) {
            ChartRow("1.1.1.1", String(format: "%.0f ms", net.stats.ping), valueColor: .cyan,
                     data: net.pingHistory, chartColor: .cyan, lo: 0,
                     hi: maxOrOne(net.pingHistory, floor: 100))
            ChartRow("Jitter".localized, String(format: "%.1f ms", net.stats.jitter), valueColor: .purple,
                     data: jitterHistory(net.pingHistory),
                     chartColor: .purple, lo: 0, hi: 50)
        }
    }

    // Internet
    private var internetContent: some View {
        VStack(spacing: 0) {
            ChartRow("Ping".localized,   String(format: "%.0f ms", net.stats.ping),   valueColor: .yellow,
                     data: net.pingHistory, chartColor: .yellow, lo: 0,
                     hi: maxOrOne(net.pingHistory, floor: 100))
            ChartRow("Jitter".localized, String(format: "%.1f ms", net.stats.jitter), valueColor: .red,
                     data: jitterHistory(net.pingHistory),
                     chartColor: .red, lo: 0, hi: 50)
        }
    }

    // Captive Portal
    private var captiveContent: some View {
        SimpleRow("Status".localized, captive.statusText.localized,
                  valueColor: captive.isClear ? .green : .orange,
                  prefix: "circle.fill",
                  prefixColor: captive.isClear ? .green : .orange)
    }

    // Network Events
    private var networkEventsContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Recent Events".localized)
                    .font(.subheadline).fontWeight(.semibold)
                Spacer()
                Button { netEvt.clear() } label: {
                    Image(systemName: "trash").foregroundStyle(.secondary)
                }.buttonStyle(.plain)
            }
            .padding(.bottom, 6)

            if netEvt.events.isEmpty {
                Text("No events recorded".localized)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                ForEach(Array(netEvt.events.prefix(20).reversed())) { event in
                    HStack(alignment: .top, spacing: 8) {
                        Circle()
                            .fill(event.isGood ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                            .padding(.top, 4)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(event.type).fontWeight(.medium)
                            Text(event.detail).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(event.timestamp, style: .time)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(.bottom, 4)
    }

    // Processor
    private var processorContent: some View {
        VStack(spacing: 0) {
            ChartRow("Usage".localized, String(format: "%.1f%%", proc.stats.usage), valueColor: .blue,
                     data: proc.usageHistory, chartColor: .blue, lo: 0, hi: 100)
            SimpleRow("Cores".localized, "\(proc.stats.coreCount) \("Physical".localized)")
        }
    }

    // GPU
    private var gpuContent: some View {
        VStack(spacing: 0) {
            SimpleRow("Device".localized, gpu.deviceName, bold: true)
            SimpleRow("Usage".localized,  String(format: "%.1f%%", gpu.usagePercent))
            SimpleRow("Memory".localized, "\(gpu.memoryUsedMB) MB / \(gpu.memoryTotalMB) MB")
        }
    }

    // Memory
    private var memoryContent: some View {
        VStack(spacing: 0) {
            ChartRow("Usage".localized, String(format: "%.1f%%", health.stats.memoryPressure),
                     valueColor: pressureColor(health.stats.memoryPressure),
                     data: health.memoryHistory, chartColor: pressureColor(health.stats.memoryPressure),
                     lo: 0, hi: 100)
            SimpleRow("Used".localized,  "\(health.stats.memoryUsedFormatted) / \(health.stats.memoryTotalFormatted)")
        }
    }

    // Disk
    private var diskContent: some View {
        VStack(spacing: 0) {
            SimpleRow("Usage".localized, String(format: "%.1f%%", health.stats.diskUsagePercent), bold: true)
            SimpleRow("Free".localized,  health.stats.diskFreeFormatted)
            SimpleRow("Total".localized, health.stats.diskTotalFormatted)
        }
    }

    // Battery
    private var batteryContent: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Level".localized).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: battery.batteryIconName)
                    .foregroundStyle(battery.batteryLevel < 20 ? .red : .green)
                Text("\(battery.batteryLevel)%").fontWeight(.semibold)
            }
            .padding(.vertical, 4)
            SimpleRow("Status".localized, battery.isCharging ? "Charging".localized : "Discharging".localized,
                      valueColor: battery.isCharging ? .green : .primary)
            if battery.timeRemainingMinutes >= 0 {
                let hrs  = battery.timeRemainingMinutes / 60
                let mins = battery.timeRemainingMinutes % 60
                let label = battery.isCharging ? "Time to Full".localized : "Time Remaining".localized
                let value = hrs > 0 ? "\(hrs)h \(mins)m" : "\(mins)m"
                SimpleRow(label, value)
            }
        }
    }

    // Temperature
    private var thermalContent: some View {
        VStack(spacing: 0) {
            HStack {
                Text("CPU Temp".localized).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "thermometer.medium").foregroundStyle(tempColor)
                if let t = thermal.cpuTemperature {
                    Text(String(format: "%.1f °C", t))
                        .foregroundStyle(tempColor).fontWeight(.semibold)
                } else {
                    Text("N/A".localized)
                        .foregroundStyle(.secondary).fontWeight(.semibold)
                        .help("CPU temperature is unavailable on Apple Silicon via the standard SMC interface".localized)
                }
            }
            .padding(.vertical, 4)
            SimpleRow("State".localized, thermal.stateText.localized, valueColor: thermalColor)
        }
    }

    private var tempColor: Color {
        guard let t = thermal.cpuTemperature else { return .secondary }
        return t > 90 ? .red : t > 70 ? .orange : .green
    }

    private var thermalColor: Color {
        switch thermal.state {
        case .nominal:  return .green
        case .fair:     return .yellow
        case .serious:  return .orange
        case .critical: return .red
        @unknown default: return .secondary
        }
    }

    // Top Processes (by network bandwidth)
    private var topProcessesContent: some View {
        VStack(spacing: 0) {
            if topProc.processes.isEmpty {
                Text("Waiting for network activity…".localized)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                ForEach(topProc.processes) { p in
                    HStack(spacing: 8) {
                        if let icon = p.icon {
                            Image(nsImage: icon)
                                .resizable().scaledToFit()
                                .frame(width: 18, height: 18)
                                .clipShape(.rect(cornerRadius: 4))
                        } else {
                            Image(systemName: "app.dashed")
                                .frame(width: 18, height: 18)
                                .foregroundStyle(.secondary)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.name).lineLimit(1)
                            Text(p.formattedShare)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("↓ \(p.formattedRx)")
                                .foregroundStyle(.green)
                                .font(.caption)
                                .monospacedDigit()
                            Text("↑ \(p.formattedTx)")
                                .foregroundStyle(.blue)
                                .font(.caption)
                                .monospacedDigit()
                        }
                    }
                    .padding(.vertical, 3)
                    .opacity(p.isStale ? 0.55 : 1.0)
                }
                .animation(.easeInOut(duration: 0.18), value: topProc.processes.map(\.id))
            }
        }
    }

    // MARK: Helpers

    private func insetDivider() -> some View {
        Divider().padding(.horizontal, 16)
    }

    private func maxOrOne(_ arr: [Double], floor: Double = 1) -> Double {
        max(arr.max() ?? floor, floor)
    }

    private func jitterHistory(_ history: [Double]) -> [Double] {
        guard history.count > 1 else { return history }
        return (1..<history.count).map { abs(history[$0] - history[$0 - 1]) }
    }

    private func pressureColor(_ pct: Double) -> Color {
        pct > 85 ? .red : pct > 65 ? .orange : .blue
    }

    private func signalQualityText(_ rssi: Int) -> String {
        switch rssi {
        case -50...0:      return "Excellent"
        case -70 ..< -50:  return "Good"
        case -80 ..< -70:  return "Fair"
        case -90 ..< -80:  return "Weak"
        default:           return rssi == 0 ? "—" : "Poor"
        }
    }

    private func signalQualityColor(_ rssi: Int) -> Color {
        switch rssi {
        case -50...0:      return .green
        case -70 ..< -50:  return .green
        case -80 ..< -70:  return .yellow
        case -90 ..< -80:  return .orange
        default:           return rssi == 0 ? .secondary : .red
        }
    }

    // MARK: Share / Copy

    private func statsText() -> String {
        var lines = ["DreamBar — \(Date().formatted())"]
        lines.append("Wi-Fi: \(net.stats.ssid), \(net.stats.band)")
        lines.append("Signal: \(net.stats.rssi) dBm, Noise: \(net.stats.noise) dBm")
        lines.append("Router Ping: \(String(format: "%.0f ms", net.stats.routerPing))")
        lines.append("Internet Ping: \(String(format: "%.0f ms", net.stats.ping))")
        lines.append("Traffic: ↓ \(traffic.formatBytes(traffic.totalReceived))  ↑ \(traffic.formatBytes(traffic.totalSent))")
        if let vpn = vpnSvc.activeConnection { lines.append("VPN: \(vpn.name) (\(vpn.type.rawValue))") }
        lines.append("Public IP: \(publicIP.info.ip) — \(publicIP.info.location)")
        lines.append("CPU: \(String(format: "%.1f%%", proc.stats.usage)), GPU: \(String(format: "%.1f%%", gpu.usagePercent))")
        lines.append("Memory: \(health.stats.memoryUsedFormatted) / \(health.stats.memoryTotalFormatted)")
        lines.append("Disk: \(health.stats.diskUsedFormatted) / \(health.stats.diskTotalFormatted)")
        lines.append("Battery: \(battery.batteryLevel)%\(battery.isCharging ? " (charging)" : "")")
        if let temp = thermal.cpuTemperature {
            lines.append("Thermal: \(thermal.stateText), CPU \(String(format: "%.1f °C", temp))")
        } else {
            lines.append("Thermal: \(thermal.stateText)")
        }
        return lines.joined(separator: "\n")
    }

    private func copyStats() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(statsText(), forType: .string)
    }

    private func shareStats() {
        let text = statsText()
        let picker = NSSharingServicePicker(items: [text])
        if let button = NSApp.keyWindow?.contentView {
            picker.show(relativeTo: .zero, of: button, preferredEdge: .minY)
        }
    }

    // MARK: Persistence

    private func toggleCollapsed(_ section: StatSection) {
        withAnimation(.easeInOut(duration: 0.18)) {
            if collapsed.contains(section) { collapsed.remove(section) }
            else { collapsed.insert(section) }
        }
        saveCollapsed()
    }

    private func toggleHidden(_ section: StatSection) {
        if hidden.contains(section) { hidden.remove(section) }
        else if hidden.count < sections.count - 1 { hidden.insert(section) }
        saveHidden()
    }

    private func saveOrder() {
        orderData = (try? JSONEncoder().encode(sections.map(\.rawValue))) ?? Data()
    }

    private func saveHidden() {
        hiddenData = (try? JSONEncoder().encode(Array(hidden).map(\.rawValue))) ?? Data()
    }

    private func saveCollapsed() {
        collapsedData = (try? JSONEncoder().encode(Array(collapsed).map(\.rawValue))) ?? Data()
    }

    private func loadState() {
        if let vals = try? JSONDecoder().decode([String].self, from: orderData) {
            let loaded = vals.compactMap { StatSection(rawValue: $0) }
            if !loaded.isEmpty {
                let extra = StatSection.allCases.filter { !loaded.contains($0) }
                sections = loaded + extra
            }
        }
        if let vals = try? JSONDecoder().decode([String].self, from: hiddenData) {
            hidden = Set(vals.compactMap { StatSection(rawValue: $0) })
        }
        if let vals = try? JSONDecoder().decode([String].self, from: collapsedData) {
            collapsed = Set(vals.compactMap { StatSection(rawValue: $0) })
        }
    }
}

// MARK: - CollapsibleSection

struct CollapsibleSection<Content: View>: View {
    let title: String
    let isCollapsed: Bool
    let onToggle: () -> Void
    let trailingButton: AnyView?
    @ViewBuilder let content: () -> Content

    init(_ title: String,
         isCollapsed: Bool,
         onToggle: @escaping () -> Void,
         trailingButton: AnyView? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.isCollapsed = isCollapsed
        self.onToggle = onToggle
        self.trailingButton = trailingButton
        self.content = content
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 8) {
                    Text(title).font(.headline)
                    Spacer()
                    if let btn = trailingButton { btn }
                    Image(systemName: "chevron.up")
                        .font(.caption2).fontWeight(.semibold)
                        .foregroundStyle(.secondary)
                        .rotationEffect(isCollapsed ? .degrees(180) : .zero)
                        .animation(.easeInOut(duration: 0.18), value: isCollapsed)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !isCollapsed {
                VStack(spacing: 0) { content() }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }
        }
    }
}

// MARK: - Row components

struct SimpleRow: View {
    let label:       String
    let value:       String
    var valueColor:  Color   = .primary
    var bold:        Bool    = false
    var prefix:      String? = nil
    var prefixColor: Color   = .primary

    init(_ label: String, _ value: String,
         valueColor: Color = .primary, bold: Bool = false,
         prefix: String? = nil, prefixColor: Color = .primary) {
        self.label = label; self.value = value
        self.valueColor = valueColor; self.bold = bold
        self.prefix = prefix; self.prefixColor = prefixColor
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            if let sf = prefix {
                Image(systemName: sf).imageScale(.small).foregroundStyle(prefixColor)
            }
            Text(value)
                .foregroundStyle(valueColor)
                .fontWeight(bold ? .semibold : .regular)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
    }
}

struct ChartRow: View {
    let label:      String
    let value:      String
    var valueColor: Color   = .primary
    var data:       [Double]
    var chartColor: Color   = .green
    var lo:         Double  = 0
    var hi:         Double  = 100

    init(_ label: String, _ value: String,
         valueColor: Color = .primary,
         data: [Double], chartColor: Color = .green,
         lo: Double = 0, hi: Double = 100) {
        self.label = label; self.value = value
        self.valueColor = valueColor; self.data = data
        self.chartColor = chartColor; self.lo = lo; self.hi = hi
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(label)
                .foregroundStyle(.secondary)
                .fixedSize()
                .frame(minWidth: 44, alignment: .leading)
            Text(value)
                .foregroundStyle(valueColor)
                .monospacedDigit()
                .fixedSize()
            if !data.isEmpty {
                StatGraphView(data: data, color: chartColor,
                              minRange: lo, maxRange: max(hi, data.max() ?? hi))
                    .frame(maxWidth: .infinity, minHeight: 26, maxHeight: 26)
            } else {
                Spacer()
            }
        }
        .padding(.vertical, 4)
    }
}
