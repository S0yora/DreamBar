import Foundation
import Darwin

final class TrafficService: ObservableObject {
    
    static let shared = TrafficService()

    @Published var totalReceived: UInt64      = 0
    @Published var totalSent: UInt64          = 0
    @Published var downloadHistory: [Double]  = []
    @Published var uploadHistory: [Double]    = []

    private var lastReceived: UInt64 = 0
    private var lastSent: UInt64     = 0
    private var timer: Timer?

    init() {
        let (rx, tx) = readBytes()
        lastReceived  = rx
        lastSent      = tx
        totalReceived = rx
        totalSent     = tx
        startTimer()
    }

    deinit { timer?.invalidate() }

    private func startTimer() {
        timer = Timer.commonScheduled(interval: 1, repeats: true) { [weak self] in
            self?.tick()
        }
    }

    private func tick() {
        let (rx, tx) = readBytes()

        let dlSpeed = rx >= lastReceived ? Double(rx - lastReceived) : 0
        let ulSpeed = tx >= lastSent     ? Double(tx - lastSent)     : 0

        lastReceived = rx
        lastSent     = tx

        DispatchQueue.main.async {
            self.totalReceived = rx
            self.totalSent     = tx

            self.downloadHistory.append(dlSpeed)
            if self.downloadHistory.count > 60 { self.downloadHistory.removeFirst() }

            self.uploadHistory.append(ulSpeed)
            if self.uploadHistory.count > 60 { self.uploadHistory.removeFirst() }
        }
    }

    // MARK: - sysctl NET_RT_IFLIST2 (64-bit counters, same source as Activity Monitor)

    private func readBytes() -> (received: UInt64, sent: UInt64) {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var needed = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &needed, nil, 0) == 0,
              needed > 0 else { return (0, 0) }

        var buffer = [UInt8](repeating: 0, count: needed)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &needed, nil, 0) == 0 else {
            return (0, 0)
        }

        var totalRx: UInt64 = 0
        var totalTx: UInt64 = 0
        var offset = 0

        while offset < needed {
            guard offset + MemoryLayout<UInt16>.size <= needed else { break }

            let msglen: Int = buffer.withUnsafeBytes { ptr in
                Int(ptr.load(fromByteOffset: offset, as: UInt16.self))
            }
            guard msglen > 0, offset + msglen <= needed else { break }

            let msgtype: UInt8 = buffer.withUnsafeBytes { ptr in
                ptr.load(fromByteOffset: offset + 3, as: UInt8.self)
            }

            if msgtype == UInt8(RTM_IFINFO2) {
                if msglen >= MemoryLayout<if_msghdr2>.size {
                    buffer.withUnsafeBytes { raw in
                        let ptr = raw.baseAddress!.advanced(by: offset)
                            .assumingMemoryBound(to: if_msghdr2.self)
                        let hdr = ptr.pointee
                        
                        let sdl_ptr = raw.baseAddress!.advanced(by: offset + MemoryLayout<if_msghdr2>.size).assumingMemoryBound(to: sockaddr_dl.self)
                        let sdl = sdl_ptr.pointee
                        let nameLen = Int(sdl.sdl_nlen)
                        let nameRaw = withUnsafeBytes(of: sdl.sdl_data) { $0 }
                        let name = String(bytes: nameRaw[0..<nameLen], encoding: .utf8) ?? ""
                        
                        let isLoopback = (hdr.ifm_flags & Int32(IFF_LOOPBACK)) != 0
                        let isAWDL = name.hasPrefix("awdl")
                        let isLLW = name.hasPrefix("llw")
                        let isIPsec = name.hasPrefix("ipsec")
                        
                        if !isLoopback && !isAWDL && !isLLW && !isIPsec {
                            totalRx += hdr.ifm_data.ifi_ibytes
                            totalTx += hdr.ifm_data.ifi_obytes
                        }
                    }
                }
            }

            offset += msglen
        }

        return (totalRx, totalTx)
    }

    // MARK: - Formatting

    // MARK: - Formatting (delegates to ByteFormatter for Activity-Monitor parity)

    var formattedDownloadSpeed: String {
        ByteFormatter.formatTotal(bytes: downloadHistory.last ?? 0) + "/s"
    }
    var formattedUploadSpeed: String {
        ByteFormatter.formatTotal(bytes: uploadHistory.last ?? 0) + "/s"
    }

    /// Cumulative-total formatter, kept as an instance method for callers
    /// that already pass a `UInt64`.
    func formatBytes(_ bytes: UInt64) -> String {
        ByteFormatter.formatTotal(bytes: Double(bytes))
    }
}
