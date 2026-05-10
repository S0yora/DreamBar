import Foundation
import CoreWLAN
import CoreLocation
import Combine
import Darwin

struct NetworkStats {
    var ssid: String = "Unknown"
    var bssid: String = ""
    var rssi: Int = 0
    var noise: Int = 0
    var txRate: Double = 0.0
    var band: String = ""
    var channel: Int = 0
    var ping: Double = 0.0
    var jitter: Double = 0.0
    var loss: Double = 0.0
    var routerPing: Double = 0.0
    var routerJitter: Double = 0.0
    var routerLoss: Double = 0.0
}

class NetworkStatsService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var stats = NetworkStats()
    @Published var signalHistory: [Int] = []
    @Published var noiseHistory: [Int] = []
    @Published var pingHistory: [Double] = []
    @Published var routerPingHistory: [Double] = []
    
    // Limits
    private let historyLimit = 60
    
    private var timer: Timer?
    private let wifiClient = CWWiFiClient.shared()
    private let locationManager = CLLocationManager()
    
    // Ping variables
    private var pingBuffer: [Double] = []
    private var routerPingBuffer: [Double] = []
    
    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.requestAlwaysAuthorization() // Try always or when in use
        locationManager.startUpdatingLocation()
    }
    
    deinit {
        stopMonitoring()
    }

    func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
         if status == .authorizedAlways {
             updateWifiStats()
         }
    }
    
    func startMonitoring() {
        updateWifiStats()
        timer = Timer.commonScheduled(interval: 1.0, repeats: true) { [weak self] in
            self?.updateWifiStats()
            self?.performPing()
        }
    }
    
    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }
    
    private func updateWifiStats() {
        if let interface = wifiClient.interface(), let ssid = interface.ssid() {
            stats.ssid = ssid
        } else {
             // Fallback attempts
             if let interfaceName = wifiClient.interface()?.interfaceName {
                 stats.ssid = interfaceName // e.g. en0
             } else {
                 stats.ssid = "Wi-Fi"
             }
        }
        
        if let interface = wifiClient.interface() {
            stats.bssid = interface.bssid() ?? ""
            stats.rssi = interface.rssiValue()
            stats.noise = interface.noiseMeasurement()
            stats.txRate = interface.transmitRate()
            stats.channel = interface.wlanChannel()?.channelNumber ?? 0
            
            // Band estimation
            if let channel = interface.wlanChannel() {
                if channel.channelNumber > 14 {
                    stats.band = "5 GHz"
                } else {
                    stats.band = "2.4 GHz"
                }
            } else {
                 stats.band = ""
            }
            
            // Update history
            updateHistory(&signalHistory, newValue: stats.rssi)
            updateHistory(&noiseHistory, newValue: stats.noise)
        }
    }
    
    private func updateHistory<T>(_ history: inout [T], newValue: T) {
        history.append(newValue)
        if history.count > historyLimit {
            history.removeFirst()
        }
    }
    
    private func performPing() {
        // TCP connect to port 443 — works through VPN/proxy when ICMP is blocked
        tcpConnectLatency(host: "1.1.1.1") { [weak self] latency, loss in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.stats.ping = latency
                self.stats.loss = loss
                self.updateHistory(&self.pingHistory, newValue: latency)
                self.calculateJitter(latency, buffer: &self.pingBuffer, output: &self.stats.jitter)
            }
        }
        
        // Router ping — bind to en0 to bypass VPN routing
        getGatewayIP { [weak self] gateway in
            guard let gateway = gateway, !gateway.isEmpty else { return }
            self?.pingHost(gateway, iface: "en0") { latency, loss in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.stats.routerPing = latency
                    self.stats.routerLoss = loss
                    self.updateHistory(&self.routerPingHistory, newValue: latency)
                    self.calculateJitter(latency, buffer: &self.routerPingBuffer, output: &self.stats.routerJitter)
                }
            }
        }
    }
    
    private func calculateJitter(_ currentPing: Double, buffer: inout [Double], output: inout Double) {
        buffer.append(currentPing)
        if buffer.count > 10 { buffer.removeFirst() }
        
        if buffer.count < 2 {
            output = 0.0
            return
        }
        
        // Jitter = average of absolute differences between consecutive latencies
        var sumDiff = 0.0
        for i in 0..<buffer.count-1 {
            sumDiff += abs(buffer[i+1] - buffer[i])
        }
        output = sumDiff / Double(buffer.count - 1)
    }
    
    // TCP connect latency — measures RTT to port 443 via BSD socket.
    // Works through VPN/proxy tunnels when ICMP ping is blocked.
    private func tcpConnectLatency(host: String, port: UInt16 = 443,
                                    completion: @escaping (Double, Double) -> Void) {
        DispatchQueue.global(qos: .background).async {
            var hints = addrinfo()
            hints.ai_family   = AF_UNSPEC
            hints.ai_socktype = SOCK_STREAM
            hints.ai_flags    = AI_ADDRCONFIG

            var res: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, "\(port)", &hints, &res) == 0,
                  let first = res else {
                completion(0.0, 100.0)
                return
            }
            defer { freeaddrinfo(first) }

            let sock = socket(Int32(first.pointee.ai_family),
                              Int32(first.pointee.ai_socktype),
                              Int32(first.pointee.ai_protocol))
            guard sock >= 0 else {
                completion(0.0, 100.0)
                return
            }
            defer { Darwin.close(sock) }

            // 2-second send timeout
            var tv = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO,
                       &tv, socklen_t(MemoryLayout<timeval>.stride))

            var tb = mach_timebase_info_data_t()
            mach_timebase_info(&tb)

            let t0 = mach_absolute_time()
            let r  = connect(sock, first.pointee.ai_addr, first.pointee.ai_addrlen)
            let t1 = mach_absolute_time()

            if r == 0 {
                let ns = Double(t1 - t0) * Double(tb.numer) / Double(tb.denom)
                completion(ns / 1_000_000, 0.0)  // ns → ms
            } else {
                completion(0.0, 100.0)
            }
        }
    }

    // Helper to ping via shell, optionally binding to a specific interface
    private func pingHost(_ host: String, iface: String? = nil,
                          completion: @escaping (Double, Double) -> Void) {
        DispatchQueue.global(qos: .background).async {
            let task = Process()
            task.launchPath = "/sbin/ping"
            var args = ["-c", "1", "-W", "1000"]
            if let iface {
                args += ["-b", iface]   // bind to source interface
            }
            args.append(host)
            task.arguments = args

            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError  = Pipe()

            do {
                try task.run()
                task.waitUntilExit()
            } catch {
                completion(0.0, 100.0)
                return
            }

            if task.terminationStatus == 0 {
                let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(),
                                    encoding: .utf8) ?? ""
                if let range = output.range(of: "time=") {
                    let sub  = output[range.upperBound...]
                    let part = sub.components(separatedBy: " ").first ?? ""
                    if let ms = Double(part) {
                        completion(ms, 0.0)
                        return
                    }
                }
            }
            completion(0.0, 100.0)
        }
    }
    
    private func getGatewayIP(completion: @escaping (String?) -> Void) {
        DispatchQueue.global(qos: .background).async {
            // Try physical Wi-Fi interface first (en0) to bypass VPN routing
            if let gw = Self.routeGateway(ifscope: "en0") {
                completion(gw)
                return
            }
            // Fallback to default route
            completion(Self.routeGateway(ifscope: nil))
        }
    }

    private static func routeGateway(ifscope: String?) -> String? {
        let task = Process()
        task.launchPath = "/sbin/route"
        var args = ["-n", "get", "default"]
        if let iface = ifscope { args += ["-ifscope", iface] }
        task.arguments = args

        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError  = Pipe()

        do {
            try task.run()
            task.waitUntilExit()
        } catch { return nil }

        let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(),
                            encoding: .utf8) ?? ""
        for line in output.components(separatedBy: "\n") {
            if line.contains("gateway:") {
                let gw = line.components(separatedBy: ":").dropFirst()
                    .joined(separator: ":")
                    .trimmingCharacters(in: .whitespaces)
                if !gw.isEmpty { return gw }
            }
        }
        return nil
    }
}
