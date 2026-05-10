//
//  DNSService.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import AppKit
import Combine
import Foundation
import SystemConfiguration
import UserNotifications

// MARK: - Models

enum DNSProvider: String, CaseIterable, Identifiable {
    case automatic = "Automatic"
    case google    = "Google DNS"
    case cloudflare = "Cloudflare"
    case quad9     = "Quad9"
    case openDns   = "OpenDNS"
    case adguard   = "AdGuard"
    case custom    = "Custom"

    var id: String { rawValue }

    var primaryDNS: String {
        switch self {
        case .automatic:  return "Automatic"
        case .google:     return "8.8.8.8"
        case .cloudflare: return "1.1.1.1"
        case .quad9:      return "9.9.9.9"
        case .openDns:    return "208.67.222.222"
        case .adguard:    return "94.140.14.14"
        case .custom:     return "Custom"
        }
    }

    var secondaryDNS: String {
        switch self {
        case .automatic:  return "Automatic"
        case .google:     return "8.8.4.4"
        case .cloudflare: return "1.0.0.1"
        case .quad9:      return "149.112.112.112"
        case .openDns:    return "208.67.220.220"
        case .adguard:    return "94.140.15.15"
        case .custom:     return "Custom"
        }
    }

    var color: String {
        switch self {
        case .automatic: return "gray"
        case .google: return "blue"
        case .cloudflare: return "orange"
        case .quad9: return "purple"
        case .openDns: return "cyan"
        case .adguard: return "green"
        case .custom: return "red"
        }
    }

    var iconName: String {
        switch self {
        case .automatic: return "arrow.triangle.2.circlepath"
        case .google: return "globe"
        case .cloudflare: return "cloud"
        case .quad9: return "shield"
        case .openDns: return "network"
        case .adguard: return "eye.slash"
        case .custom: return "gear"
        }
    }

    var description: String {
        switch self {
        case .automatic: return "Use system default"
        case .google:    return "Fast & reliable"
        case .cloudflare: return "Privacy-focused"
        case .quad9:     return "Security-focused"
        case .openDns:   return "Phishing protection"
        case .adguard:   return "Ad blocking"
        case .custom:    return "User defined"
        }
    }
}

struct DNSStatus {
    var currentProvider: DNSProvider = .automatic
    var currentDNS: [String] = []
    var interfaceName: String = ""
    var serviceName: String = ""
}

// MARK: - Service

/// Reads the current resolver list and lets the user switch to a curated DNS
/// provider. Changes are applied via `networksetup -setdnsservers` invoked
/// through `NSAppleScript` (which surfaces the standard "administrator
/// privileges" dialog without requiring extra entitlements).
///
/// Earlier versions returned "Failed to change DNS" because the BSD interface
/// name (e.g. en0) was passed where `networksetup` expects the human-readable
/// service name (e.g. "Wi-Fi"), the AppleScript was assembled by raw string
/// interpolation (breaking on apostrophes/spaces), and a user-cancelled auth
/// prompt was reported the same way as a real failure.
final class DNSService: ObservableObject, @unchecked Sendable {

    @Published var status        = DNSStatus()
    @Published var isChanging    = false
    @Published var errorMessage: String?
    @Published var successMessage: String?

    init() { updateCurrentDNS() }

    // MARK: Reading current state

    func updateCurrentDNS() {
        let store = SCDynamicStoreCreate(nil, "DreamBarDNSReader" as CFString, nil, nil)
        guard let store else { return }

        let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        let primary = global?["PrimaryInterface"] as? String ?? ""

        let dnsKey = "State:/Network/Interface/\(primary)/DNS" as CFString
        var servers: [String] = []
        if let dns = SCDynamicStoreCopyValue(store, dnsKey) as? [String: Any],
           let list = dns["ServerAddresses"] as? [String] {
            servers = list
        }

        status.interfaceName  = primary
        status.serviceName    = serviceName(forBSDName: primary) ?? primary
        status.currentDNS     = servers
        status.currentProvider = identifyProvider(servers)
    }

    private func identifyProvider(_ servers: [String]) -> DNSProvider {
        guard let primary = servers.first else { return .automatic }
        for provider in DNSProvider.allCases where provider.primaryDNS == primary {
            return provider
        }
        return .custom
    }

    // MARK: Switching

    func switchTo(provider: DNSProvider) async {
        await MainActor.run {
            isChanging = true
            errorMessage = nil
            successMessage = nil
        }

        let outcome: ApplyResult = await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                cont.resume(returning: self.applyDNS(provider: provider))
            }
        }

        await MainActor.run {
            switch outcome {
            case .success:
                updateCurrentDNS()
                successMessage = "DNS changed to \(provider.rawValue)"
                notify(title: "DNS Changed",
                       body: "Successfully switched to \(provider.rawValue)")
            case .userCancelled:
                break
            case .failed(let message):
                errorMessage = message
            }
            isChanging = false
        }
    }

    private enum ApplyResult {
        case success
        case userCancelled
        case failed(message: String)
    }

    private func applyDNS(provider: DNSProvider) -> ApplyResult {
        let store = SCDynamicStoreCreate(nil, "DreamBarDNSWriter" as CFString, nil, nil)
        let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        guard let bsdName = global?["PrimaryInterface"] as? String else {
            return .failed(message: "No active network interface")
        }
        guard let svcName = serviceName(forBSDName: bsdName) else {
            return .failed(message: "Could not resolve service name for \(bsdName)")
        }

        let dnsArgs: String
        switch provider {
        case .automatic:
            dnsArgs = "empty"
        default:
            dnsArgs = "\(provider.primaryDNS) \(provider.secondaryDNS)"
        }

        // `quoted form of` is the AppleScript-safe way to escape a string for
        // a shell command. We pass the service name and the DNS list as
        // separate quoted tokens so that spaces or apostrophes inside the
        // service name (e.g. localised labels) don't break the command.
        let escapedService = svcName
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        do shell script "/usr/sbin/networksetup -setdnsservers " & quoted form of "\(escapedService)" & " \(dnsArgs)" with administrator privileges
        """

        // NSAppleScript must be invoked on a thread with a CFRunLoop. The
        // global concurrent queue dispatch we use here gives us a worker
        // thread without a runloop; explicitly drive one for the duration of
        // the call. AppleScript also requires execution on the main thread on
        // some macOS versions when used with admin privileges; do so to be
        // safe.
        var errorDict: NSDictionary?
        var resultDescriptor: NSAppleEventDescriptor?
        DispatchQueue.main.sync {
            guard let appleScript = NSAppleScript(source: script) else { return }
            resultDescriptor = appleScript.executeAndReturnError(&errorDict)
        }
        _ = resultDescriptor

        if let err = errorDict {
            let code = (err[NSAppleScript.errorNumber] as? Int) ?? 0
            // -128 = userCanceledErr (the standard "user clicked Cancel" code
            // returned by the auth prompt).
            if code == -128 { return .userCancelled }
            let detail = (err[NSAppleScript.errorMessage] as? String)
                ?? "DNS update failed (code \(code))"
            return .failed(message: detail)
        }
        return .success
    }

    // MARK: BSD ↔ networksetup service name

    /// Resolves a BSD interface name (e.g. "en0") to its `networksetup`
    /// service name (e.g. "Wi-Fi") using the SystemConfiguration framework.
    /// Avoids forking `networksetup -listallhardwareports`, which is slow and
    /// requires text parsing.
    private func serviceName(forBSDName bsd: String) -> String? {
        guard !bsd.isEmpty else { return nil }
        guard let prefs = SCPreferencesCreate(nil, "DreamBarDNSPrefs" as CFString, nil) else { return nil }
        guard let services = SCNetworkServiceCopyAll(prefs) as? [SCNetworkService] else { return nil }
        for svc in services {
            guard let iface = SCNetworkServiceGetInterface(svc) else { continue }
            let ifaceBSD = SCNetworkInterfaceGetBSDName(iface) as String? ?? ""
            if ifaceBSD == bsd {
                return SCNetworkServiceGetName(svc) as String?
            }
        }
        return nil
    }

    // MARK: User notifications

    private func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString,
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
