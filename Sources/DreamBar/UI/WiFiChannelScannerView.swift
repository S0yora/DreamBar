import SwiftUI

// MARK: - Scan trigger (shared from parent)

struct WiFiChannelScannerView: View {
    @ObservedObject var scanner: WiFiChannelScanner
    @State private var selectedBand: WiFiBand = .both
    @State private var selectedChannel: ChannelAnalysis?
    @State private var showingNetworkList = false

    enum WiFiBand: String, CaseIterable {
        case both = "All"; case twoGHz = "2.4 GHz"; case fiveGHz = "5 GHz"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Description
            Text("Analyze nearby networks, identify channel congestion, and optimize your Wi-Fi for best performance.".localized)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            // Error
            if let err = scanner.errorMessage {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Text(err).font(.caption2).foregroundStyle(.red)
                }
                .padding(8)
                .background(Color.red.opacity(0.08))
                .cornerRadius(7)
            }

            if scanner.isScanning {
                HStack {
                    ProgressView().scaleEffect(0.8)
                    Text("Scanning nearby networks…".localized).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            } else if let result = scanner.scanResult {
                // Band filter
                Picker("Band".localized, selection: $selectedBand) {
                    ForEach(WiFiBand.allCases, id: \.self) { Text($0.rawValue.localized).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                // Summary
                HStack(spacing: 16) {
                    summaryPill("\(result.totalNetworks)", label: "Networks".localized, color: .blue)
                    if let r2 = result.recommendedChannel2GHz,
                       selectedBand != .fiveGHz {
                        summaryPill(String(format: "Ch %d".localized, r2.channel), label: "Best 2.4 GHz".localized, color: congestionColor(r2.congestionLevel))
                    }
                    if let r5 = result.recommendedChannel5GHz,
                       selectedBand != .twoGHz {
                        summaryPill(String(format: "Ch %d".localized, r5.channel), label: "Best 5 GHz".localized, color: congestionColor(r5.congestionLevel))
                    }
                }

                // 2.4 GHz channels
                if selectedBand == .both || selectedBand == .twoGHz {
                    channelSection("2.4 GHz", channels: result.channelAnalysis2GHz)
                }
                // 5 GHz channels
                if selectedBand == .both || selectedBand == .fiveGHz {
                    channelSection("5 GHz", channels: result.channelAnalysis5GHz)
                }

                // Tapped channel network list
                if showingNetworkList, let ch = selectedChannel, !ch.networks.isEmpty {
                    networkList(ch)
                }

                if let t = scanner.lastScanTime {
                    Text(String(format: "Last scan: %@".localized, t.formatted(date: .omitted, time: .shortened)))
                        .font(.caption2).foregroundStyle(.secondary)
                }

            } else if !scanner.isScanning {
                Text("Tap Scan to analyze nearby Wi-Fi channels.".localized)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
        }
        .padding(.bottom, 4)
    }

    // MARK: Sub-views

    private func summaryPill(_ value: String, label: String, color: Color) -> some View {
        VStack(spacing: 1) {
            Text(value).font(.callout).fontWeight(.semibold).foregroundStyle(color)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.08))
        .cornerRadius(8)
    }

    private func channelSection(_ title: String, channels: [ChannelAnalysis]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2).fontWeight(.semibold).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(channels, id: \.channel) { ch in
                        channelBar(ch)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func channelBar(_ ch: ChannelAnalysis) -> some View {
        let color = congestionColor(ch.congestionLevel)
        return Button {
            if selectedChannel?.channel == ch.channel {
                showingNetworkList.toggle()
            } else {
                selectedChannel = ch
                showingNetworkList = !ch.networks.isEmpty
            }
        } label: {
            VStack(spacing: 2) {
                Text("\(ch.channel)").font(.system(size: 9)).foregroundStyle(.secondary)
                RoundedRectangle(cornerRadius: 2)
                    .fill(color)
                    .frame(width: 18,
                           height: max(10, CGFloat(ch.totalNetworks) * 6 + 10))
                if ch.totalNetworks > 0 {
                    Text("\(ch.totalNetworks)").font(.system(size: 8)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 24)
        }
        .buttonStyle(.plain)
        .help("Ch \(ch.channel) · \(ch.totalNetworks) networks · \(ch.congestionLevel.rawValue)")
    }

    private func networkList(_ ch: ChannelAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(format: "Channel %d Networks".localized, ch.channel))
                .font(.caption2).fontWeight(.semibold).foregroundStyle(.secondary)
            ForEach(ch.networks.sorted { $0.rssi > $1.rssi }) { net in
                HStack(spacing: 8) {
                    Image(systemName: rssiIcon(net.rssi))
                        .font(.system(size: 11))
                        .foregroundStyle(rssiColor(net.rssi))
                        .frame(width: 14)
                    Text(net.ssid).font(.caption).fontWeight(.medium).lineLimit(1)
                    Spacer()
                    Text("\(net.rssi) dBm")
                        .font(.caption2).foregroundStyle(rssiColor(net.rssi)).monospacedDigit()
                }
                .padding(.vertical, 3)
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.04))
        .cornerRadius(8)
    }

    private func congestionColor(_ level: ChannelAnalysis.CongestionLevel) -> Color {
        switch level {
        case .clear:     return .green
        case .moderate:  return .yellow
        case .congested: return .orange
        case .severe:    return .red
        }
    }

    private func rssiColor(_ rssi: Int) -> Color {
        if rssi >= -50 { return .green }
        if rssi >= -70 { return .yellow }
        if rssi >= -80 { return .orange }
        return .red
    }

    private func rssiIcon(_ rssi: Int) -> String {
        if rssi >= -50 { return "wifi" }
        if rssi >= -70 { return "wifi" }
        if rssi >= -80 { return "wifi.exclamationmark" }
        return "wifi.slash"
    }
}

// MARK: - Scan Button (used in section header)

struct WiFiScanButton: View {
    @ObservedObject var scanner: WiFiChannelScanner

    var body: some View {
        Button {
            Task { await scanner.scan() }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: scanner.isScanning ? "arrow.clockwise" : "dot.radiowaves.left.and.right")
                    .font(.system(size: 11))
                if !scanner.isScanning {
                    Text("Scan".localized).font(.caption2).fontWeight(.medium)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.08))
            .cornerRadius(6)
        }
        .buttonStyle(.plain)
        .disabled(scanner.isScanning)
    }
}
