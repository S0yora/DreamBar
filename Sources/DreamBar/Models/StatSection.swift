import CoreTransferable
import Foundation
import UniformTypeIdentifiers

enum StatSection: String, Codable, CaseIterable, Identifiable {
    case wifi          = "wifi"
    case traffic       = "traffic"
    case vpn           = "vpn"
    case publicIP      = "publicIP"
    case connection    = "connection"
    case router        = "router"
    case dns           = "dns"
    case internet      = "internet"
    case captivePortal = "captivePortal"
    case networkEvents = "networkEvents"
    case dnsSwitcher   = "dnsSwitcher"
    case wifiChannels  = "wifiChannels"
    case processor     = "processor"
    case gpu           = "gpu"
    case memory        = "memory"
    case disk          = "disk"
    case battery       = "battery"
    case thermalState  = "thermalState"
    case topProcesses  = "topProcesses"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .wifi:          return "Wi-Fi".localized
        case .traffic:       return "Traffic".localized
        case .vpn:           return "VPN".localized
        case .publicIP:      return "Public IP".localized
        case .connection:    return "Connection".localized
        case .router:        return "Router".localized
        case .dns:           return "DNS".localized
        case .internet:      return "Internet".localized
        case .captivePortal: return "Captive Portal".localized
        case .networkEvents: return "Network Events".localized
        case .dnsSwitcher:   return "DNS Switcher".localized
        case .wifiChannels:  return "Wi-Fi Channels".localized
        case .processor:     return "Processor".localized
        case .gpu:           return "GPU".localized
        case .memory:        return "Memory".localized
        case .disk:          return "Disk".localized
        case .battery:       return "Battery".localized
        case .thermalState:  return "Thermal State".localized
        case .topProcesses:  return "Top Processes".localized
        }
    }

    static var defaultOrder: [StatSection] { allCases }
}

// MARK: - Transferable for native drag-and-drop

extension StatSection: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(for: StatSection.self, contentType: .plainText)
    }
}
