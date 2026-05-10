//
//  ByteFormatter.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import Foundation

/// Centralised byte / bit formatting that matches macOS Activity Monitor.
///
/// Activity Monitor uses **decimal** units (1 KB = 1000 B, 1 MB = 1 000 000 B).
/// Earlier versions of this app used 1024-based scaling which made every value
/// shown in DreamBar slightly smaller than the corresponding figure in the
/// system monitor. We now use SI decimals everywhere.
enum ByteFormatter {

    /// Output of `formatSpeed` — value and unit are returned separately so the
    /// menu-bar renderer can right-align the digits independently.
    struct Formatted {
        let value: String
        let unit: String
        var combined: String { "\(value) \(unit)" }
    }

    /// Formats a speed in **bytes per second** to a human-readable string.
    /// - Parameters:
    ///   - bytesPerSecond: instantaneous throughput.
    ///   - unitType: bytes (B/KB/MB) or bits (b/Kb/Mb).
    ///   - fixed: optional override that locks the displayed unit.
    static func formatSpeed(bytesPerSecond: Double,
                            unitType: UnitType,
                            fixed: FixedUnit) -> Formatted {

        let perBytesUnits = ["B",  "KB", "MB", "GB", "TB"]
        let perBitsUnits  = ["b",  "Kb", "Mb", "Gb", "Tb"]

        let toBits  = unitType == .bits
        let units   = toBits ? perBitsUnits : perBytesUnits
        let suffix  = toBits ? "ps" : "/s"
        var value   = bytesPerSecond * (toBits ? 8 : 1)
        var idx     = 0

        switch fixed {
        case .auto:
            while value >= 1000.0 && idx < units.count - 1 {
                value /= 1000.0
                idx += 1
            }
        case .kb:
            value /= 1000.0
            idx = 1
        case .mb:
            value /= 1000_000.0
            idx = 2
        }

        return Formatted(value: String(format: "%6.2f", value),
                         unit: units[idx] + suffix)
    }

    /// Formats a cumulative byte total, e.g. "12.34 GB".
    /// Used in the popover for "Download / Upload / Total" lifetime stats.
    static func formatTotal(bytes: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var value = bytes
        var idx = 0
        while value >= 1000.0 && idx < units.count - 1 {
            value /= 1000.0
            idx += 1
        }
        if idx == 0 {
            return String(format: "%.0f %@", value, units[idx])
        }
        return String(format: "%.2f %@", value, units[idx])
    }
}
