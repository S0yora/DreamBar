import Foundation
import CoreWLAN
import Combine

struct WiFiNetworkInfo: Identifiable, Hashable {
    let id = UUID()
    let ssid: String
    let bssid: String
    let rssi: Int
    let channel: Int
    let band: String // "2.4 GHz" or "5 GHz"
    let security: String
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
    
    static func == (lhs: WiFiNetworkInfo, rhs: WiFiNetworkInfo) -> Bool {
        lhs.id == rhs.id
    }
}

struct ChannelAnalysis {
    let channel: Int
    let band: String
    var networks: [WiFiNetworkInfo] = []
    var totalNetworks: Int { networks.count }
    var averageRSSI: Int {
        guard !networks.isEmpty else { return 0 }
        return networks.reduce(0) { $0 + $1.rssi } / networks.count
    }
    
    var congestionLevel: CongestionLevel {
        let count = networks.count
        let avgRSSI = averageRSSI
        
        if count == 0 { return .clear }
        if count <= 2 && avgRSSI < -70 { return .clear }
        if count <= 4 && avgRSSI < -60 { return .moderate }
        if count <= 6 { return .congested }
        return .severe
    }
    
    enum CongestionLevel: String, CaseIterable {
        case clear = "Clear"
        case moderate = "Moderate"
        case congested = "Congested"
        case severe = "Severe"
        
        var color: String {
            switch self {
            case .clear: return "green"
            case .moderate: return "yellow"
            case .congested: return "orange"
            case .severe: return "red"
            }
        }
    }
}

struct WiFiScanResult {
    let timestamp: Date
    let networks: [WiFiNetworkInfo]
    let channelAnalysis2GHz: [ChannelAnalysis]
    let channelAnalysis5GHz: [ChannelAnalysis]
    let recommendedChannel2GHz: ChannelAnalysis?
    let recommendedChannel5GHz: ChannelAnalysis?
    
    var totalNetworks: Int { networks.count }
}

class WiFiChannelScanner: ObservableObject, @unchecked Sendable {
    @Published var isScanning = false
    @Published var scanResult: WiFiScanResult?
    @Published var lastScanTime: Date?
    @Published var errorMessage: String?
    
    private let wifiClient = CWWiFiClient.shared()
    
    // 2.4 GHz channels (1-14, but typically 1-11 in most regions)
    private let channels2GHz = Array(1...11)
    
    // 5 GHz channels (common UNII bands)
    private let channels5GHz = [36, 40, 44, 48, 52, 56, 60, 64, 100, 104, 108, 112, 116, 120, 124, 128, 132, 136, 140, 149, 153, 157, 161, 165]
    
    func scan() async {
        await MainActor.run {
            isScanning = true
            errorMessage = nil
        }
        
        // Run scan on background thread
        let result = await performScanAsync()
        
        await MainActor.run {
            self.scanResult = result
            self.lastScanTime = Date()
            self.isScanning = false
        }
    }
    
    private func performScanAsync() async -> WiFiScanResult? {
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = self.performScan()
                continuation.resume(returning: result)
            }
        }
    }
    
    private func performScan() -> WiFiScanResult {
        guard let interface = wifiClient.interface() else {
            return WiFiScanResult(
                timestamp: Date(),
                networks: [],
                channelAnalysis2GHz: channels2GHz.map { ChannelAnalysis(channel: $0, band: "2.4 GHz") },
                channelAnalysis5GHz: channels5GHz.map { ChannelAnalysis(channel: $0, band: "5 GHz") },
                recommendedChannel2GHz: nil,
                recommendedChannel5GHz: nil
            )
        }
        
        do {
            let scanResults = try interface.scanForNetworks(withSSID: nil)
            
            var networks: [WiFiNetworkInfo] = []
            var seenSSIDs: Set<String> = []
            
            for network in scanResults {
                guard let ssid = network.ssid, !ssid.isEmpty else { continue }
                
                // Deduplicate by SSID + BSSID
                let bssid = network.bssid ?? ""
                let uniqueKey = "\(ssid)_\(bssid)"
                
                if seenSSIDs.contains(uniqueKey) { continue }
                seenSSIDs.insert(uniqueKey)
                
                let channel = network.wlanChannel?.channelNumber ?? 0
                let rssi = network.rssiValue
                
                // Determine band
                let band: String
                if channel >= 36 {
                    band = "5 GHz"
                } else if channel > 0 {
                    band = "2.4 GHz"
                } else {
                    band = "Unknown"
                }
                
                // Security type - use securityAuthtypeRequirement if available
                let security: String
                // CWNetwork doesn't expose security type directly in all macOS versions
                // We'll show "Secured" or "Open" based on IBSS status and other heuristics
                if network.ibss {
                    security = "Ad-hoc"
                } else {
                    // Most networks will be secured, but we can't determine exact type
                    security = "Secured"
                }
                
                // Only include networks with valid channel and reasonable RSSI
                if channel > 0 && rssi > -100 {
                    networks.append(WiFiNetworkInfo(
                        ssid: ssid,
                        bssid: bssid,
                        rssi: rssi,
                        channel: channel,
                        band: band,
                        security: security
                    ))
                }
            }
            
            return analyzeNetworks(networks)
        } catch {
            return WiFiScanResult(
                timestamp: Date(),
                networks: [],
                channelAnalysis2GHz: channels2GHz.map { ChannelAnalysis(channel: $0, band: "2.4 GHz") },
                channelAnalysis5GHz: channels5GHz.map { ChannelAnalysis(channel: $0, band: "5 GHz") },
                recommendedChannel2GHz: nil,
                recommendedChannel5GHz: nil
            )
        }
    }
    
    private func analyzeNetworks(_ networks: [WiFiNetworkInfo]) -> WiFiScanResult {
        // Analyze 2.4 GHz channels
        var channelAnalysis2GHz: [ChannelAnalysis] = channels2GHz.map { channel in
            ChannelAnalysis(channel: channel, band: "2.4 GHz")
        }
        
        // Analyze 5 GHz channels
        var channelAnalysis5GHz: [ChannelAnalysis] = channels5GHz.map { channel in
            ChannelAnalysis(channel: channel, band: "5 GHz")
        }
        
        // Distribute networks to channels
        for network in networks {
            if network.band == "2.4 GHz" {
                if let index = channelAnalysis2GHz.firstIndex(where: { $0.channel == network.channel }) {
                    channelAnalysis2GHz[index].networks.append(network)
                }
            } else if network.band == "5 GHz" {
                if let index = channelAnalysis5GHz.firstIndex(where: { $0.channel == network.channel }) {
                    channelAnalysis5GHz[index].networks.append(network)
                }
            }
        }
        
        // Find recommended channels (least congested)
        let recommendedChannel2GHz = channelAnalysis2GHz.min(by: { 
            $0.congestionLevel.rawValue < $1.congestionLevel.rawValue 
        })
        
        let recommendedChannel5GHz = channelAnalysis5GHz.min(by: { 
            $0.congestionLevel.rawValue < $1.congestionLevel.rawValue 
        })
        
        return WiFiScanResult(
            timestamp: Date(),
            networks: networks,
            channelAnalysis2GHz: channelAnalysis2GHz,
            channelAnalysis5GHz: channelAnalysis5GHz,
            recommendedChannel2GHz: recommendedChannel2GHz,
            recommendedChannel5GHz: recommendedChannel5GHz
        )
    }
}