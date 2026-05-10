import Foundation
import SystemConfiguration
import Combine

struct VPNConnection: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let type: VPNType
    let isConnected: Bool

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (lhs: VPNConnection, rhs: VPNConnection) -> Bool { lhs.id == rhs.id }
}

enum VPNType: String {
    case ikev2     = "IKEv2"
    case ipsec     = "IPSec"
    case l2tp      = "L2TP"
    case pptp      = "PPTP"
    case openvpn   = "OpenVPN"
    case wireguard = "WireGuard"
    case other     = "VPN"
}

class VPNStatusService: ObservableObject {
    @Published var connections: [VPNConnection] = []

    var activeConnection: VPNConnection? { connections.first { $0.isConnected } }
    var isAnyActive: Bool { activeConnection != nil }

    private var timer: Timer?

    init() { startMonitoring() }
    deinit { timer?.invalidate() }

    private func startMonitoring() {
        refresh()
        timer = Timer.commonScheduled(interval: 3, repeats: true) { [weak self] in
            self?.refresh()
        }
    }

    func refresh() {
        let result = Self.loadConnections()
        DispatchQueue.main.async { self.connections = result }
    }

    // Scans SCDynamicStore for ALL VPN service states.
    // This covers both classic VPN (IPSec, L2TP) and Network Extension VPNs
    // (IKEv2, WireGuard apps, NordVPN, etc.) — the same source System Settings reads.
    private static func loadConnections() -> [VPNConnection] {
        guard let store = SCDynamicStoreCreate(nil, "NetBar" as CFString, nil, nil) else { return [] }

        // Collect VPN state from dynamic store (covers every VPN type)
        var byName: [String: VPNConnection] = [:]

        let statePattern = "State:/Network/Service/.*/VPN" as CFString
        if let keys = SCDynamicStoreCopyKeyList(store, statePattern) as? [String] {
            for key in keys {
                guard let state = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any] else { continue }

                // NEVPNStatus: 0=Invalid, 1=Disconnected, 2=Connecting, 3=Connected,
                //              4=Reasserting, 5=Disconnecting
                // Some NE VPN implementations report non-standard codes (e.g. 7) when connected —
                // treat anything except Invalid(0) and Disconnected(1) as active.
                let statusCode = state["Status"] as? Int ?? 0
                let isConnected = statusCode > 1

                // "State:/Network/Service/<serviceID>/VPN" → split by "/"
                // components: ["State:", "Network", "Service", "<id>", "VPN"]
                let parts = key.split(separator: "/")
                guard parts.count >= 4 else { continue }
                let serviceID = String(parts[parts.count - 2])

                // Human-readable name lives in Setup (preferences) for this service ID
                var name = "VPN"
                let setupKey = "Setup:/Network/Service/\(serviceID)" as CFString
                if let setup = SCDynamicStoreCopyValue(store, setupKey) as? [String: Any] {
                    name = setup["UserDefinedName"] as? String ?? "VPN"
                }

                // Fallback: VPN server address stored in state
                if name == "VPN", let remote = state["RemoteAddress"] as? String {
                    name = remote
                }

                let vpnType = inferType(from: name, serviceID: serviceID, store: store)
                byName[name] = VPNConnection(name: name, type: vpnType, isConnected: isConnected)
            }
        }

        // Also enumerate classic VPN services from preferences
        // to include disconnected configurations that have no state entry yet
        if let prefs = SCPreferencesCreate(nil, "NetBar" as CFString, nil),
           let rawServices = SCNetworkServiceCopyAll(prefs) {
            let services = rawServices as! [SCNetworkService]
            for service in services {
                guard let iface = SCNetworkServiceGetInterface(service) else { continue }
                let ifType = SCNetworkInterfaceGetInterfaceType(iface) as String? ?? ""
                guard isVPNInterfaceType(ifType) else { continue }

                let name = (SCNetworkServiceGetName(service) as String?) ?? "VPN"
                guard byName[name] == nil else { continue }  // already found via dynamic store

                guard let serviceID = SCNetworkServiceGetServiceID(service) as String? else { continue }
                let stateKey = "State:/Network/Service/\(serviceID)/VPN" as CFString
                var isConnected = false
                if let st = SCDynamicStoreCopyValue(store, stateKey) as? [String: Any],
                   let sc = st["Status"] as? Int {
                    isConnected = sc == 2
                }

                let vpnType = vpnTypeForInterface(ifType, iface: iface, name: name)
                byName[name] = VPNConnection(name: name, type: vpnType, isConnected: isConnected)
            }
        }

        // Connected entries first, then alphabetical
        return byName.values.sorted {
            if $0.isConnected != $1.isConnected { return $0.isConnected }
            return $0.name < $1.name
        }
    }

    private static func isVPNInterfaceType(_ type: String) -> Bool {
        let typeIPSec = kSCNetworkInterfaceTypeIPSec as String
        let typePPP   = kSCNetworkInterfaceTypePPP   as String
        return type == typeIPSec || type == typePPP || type == "VPN"
    }

    private static func vpnTypeForInterface(_ ifType: String, iface: SCNetworkInterface, name: String) -> VPNType {
        let typeIPSec = kSCNetworkInterfaceTypeIPSec as String
        let typePPP   = kSCNetworkInterfaceTypePPP   as String
        switch ifType {
        case typeIPSec: return .ipsec
        case "VPN":     return inferType(from: name)
        case typePPP:
            if let sub = SCNetworkInterfaceGetInterface(iface) {
                let subType = SCNetworkInterfaceGetInterfaceType(sub) as String? ?? ""
                return subType.lowercased().contains("l2tp") ? .l2tp : .pptp
            }
            return .l2tp
        default: return .other
        }
    }

    private static func inferType(from name: String, serviceID: String = "", store: SCDynamicStore? = nil) -> VPNType {
        let lower = name.lowercased()
        if lower.contains("ikev2") || lower.contains("ike v2") { return .ikev2 }
        if lower.contains("ipsec")                             { return .ipsec }
        if lower.contains("l2tp")                             { return .l2tp }
        if lower.contains("pptp")                             { return .pptp }
        if lower.contains("openvpn") || lower.contains("open vpn") { return .openvpn }
        if lower.contains("wireguard") || lower.contains("wire guard") { return .wireguard }
        // For most Network Extension VPNs (IKEv2 is the default modern protocol)
        return .ikev2
    }
}
