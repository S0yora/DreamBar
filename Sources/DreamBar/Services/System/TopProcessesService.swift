//
//  TopProcessesService.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import AppKit
import Darwin
import Foundation

/// Polls `nettop` once every two seconds and publishes the top six processes
/// by network throughput.
///
/// **Decay grace period.** TCP/UDP traffic isn't continuous — applications
/// transmit in short bursts separated by half-second-or-longer gaps. The
/// previous implementation removed entries the moment a sample showed no
/// traffic, which made rows flicker in and out of the list. We now keep an
/// entry for several cycles after its last active sample, fading its rate to
/// zero gradually so the display is stable while still reflecting reality.
final class TopProcessesService: ObservableObject {

    struct TopProcess: Identifiable {
        /// PID is stable across cycles, which is what we need for SwiftUI's
        /// `ForEach(_, id: \.id)` to recognise the same row across updates
        /// instead of recreating it (avoiding flicker).
        var id: Int32 { pid }
        let name: String
        let pid: Int32
        let rxBytesPerSec: Double
        let txBytesPerSec: Double
        let icon: NSImage?
        /// Share of the *displayed* network usage taken by this process.
        /// Value in 0…1 — render as a percentage in UI.
        let share: Double
        /// `true` while the process is in its grace period after going
        /// silent — the UI fades these rows so the user sees they're stale.
        let isStale: Bool

        var totalBytesPerSec: Double { rxBytesPerSec + txBytesPerSec }
        var formattedRx: String { TopProcess.fmtBytes(rxBytesPerSec) }
        var formattedTx: String { TopProcess.fmtBytes(txBytesPerSec) }
        var formattedShare: String { String(format: "%.0f%%", share * 100) }

        static func fmtBytes(_ b: Double) -> String {
            // Decimal scaling — matches Activity Monitor's per-process tab.
            let kb = b / 1_000; let mb = kb / 1_000
            if mb >= 1 { return String(format: "%.1f MB/s", mb) }
            if kb >= 1 { return String(format: "%.0f KB/s", kb) }
            return String(format: "%.0f B/s", b)
        }
    }

    @Published var processes: [TopProcess] = []

    /// nettop cumulative byte counters from the previous sample.
    private var prevStats: [Int32: (rx: UInt64, tx: UInt64)] = [:]
    /// Smoothed rates per PID, plus a "ttl" counter that decrements while the
    /// process has no fresh traffic — the entry is dropped when ttl reaches 0.
    private var live: [Int32: (rx: Double, tx: Double, name: String, ttl: Int)] = [:]

    private var lastTime  = Date()
    private var timer: Timer?
    private let queue = DispatchQueue(label: "com.s0yora.dreambar.top-net", qos: .utility)
    private let selfPID: Int32 = ProcessInfo.processInfo.processIdentifier

    /// How many consecutive zero-traffic cycles a process is kept in the list
    /// before being dropped. 4 cycles × 2 s = 8 s grace.
    private static let graceCycles = 4

    init() {
        // Only fetch when monitoring starts
    }

    deinit { timer?.invalidate() }

    func startMonitoring() {
        fetchProcesses()
        timer = Timer.commonScheduled(interval: 2, repeats: true) { [weak self] in
            self?.fetchProcesses()
        }
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Main fetch

    private func fetchProcesses() {
        let runningApps = NSWorkspace.shared.runningApplications
        let now       = Date()
        let interval  = max(now.timeIntervalSince(lastTime), 1.0)
        lastTime      = now

        queue.async { [weak self] in
            guard let self else { return }

            let raw = self.runNettop()
            guard !raw.isEmpty else { return }
            let parsed = self.parseNettop(raw)

            // Compute fresh rates from cumulative-byte deltas.
            var fresh: [Int32: (rx: Double, tx: Double, name: String)] = [:]
            for (pid, currRx, currTx, nettopName) in parsed where pid != self.selfPID {
                if let prev = self.prevStats[pid] {
                    let rxD = currRx >= prev.rx ? Double(currRx - prev.rx) : 0
                    let txD = currTx >= prev.tx ? Double(currTx - prev.tx) : 0
                    if rxD + txD > 256 {
                        fresh[pid] = (rx: rxD / interval, tx: txD / interval, name: nettopName)
                    }
                }
                self.prevStats[pid] = (rx: currRx, tx: currTx)
            }

            // Merge fresh samples with the live cache, applying grace decay.
            // EMA blends the previous rate with the new one to avoid step-
            // function rate changes that look jumpy in the UI.
            var nextLive: [Int32: (rx: Double, tx: Double, name: String, ttl: Int)] = [:]
            for (pid, sample) in fresh {
                let prev = self.live[pid]
                let rx = (prev?.rx ?? 0) * 0.5 + sample.rx * 0.5
                let tx = (prev?.tx ?? 0) * 0.5 + sample.tx * 0.5
                nextLive[pid] = (rx: rx, tx: tx, name: sample.name,
                                 ttl: TopProcessesService.graceCycles)
            }
            // Carry over silent processes with decremented ttl and decayed
            // rates so they fade out instead of disappearing instantly.
            for (pid, prev) in self.live where fresh[pid] == nil {
                let nextTTL = prev.ttl - 1
                if nextTTL > 0 {
                    nextLive[pid] = (rx: prev.rx * 0.4, tx: prev.tx * 0.4,
                                     name: prev.name, ttl: nextTTL)
                }
            }
            self.live = nextLive

            // Pick the top 6 by smoothed total throughput, then compute each
            // process's share of *displayed* traffic. Showing the share among
            // visible top-N rather than absolute % of total network is more
            // useful in practice — the rows always add up to 100 %.
            let sorted = nextLive.sorted { $0.value.rx + $0.value.tx > $1.value.rx + $1.value.tx }
            let topN = Array(sorted.prefix(6))
            let denom = max(topN.reduce(0) { $0 + $1.value.rx + $1.value.tx }, 1)

            let result: [TopProcess] = topN.map { (pid, data) in
                var niceName = runningApps
                    .first { $0.processIdentifier == pid }?.localizedName ?? ""
                if niceName.isEmpty {
                    var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
                    proc_name(pid, &buf, UInt32(MAXPATHLEN))
                    niceName = String(cString: buf).trimmingCharacters(in: .whitespaces)
                }
                if niceName.isEmpty { niceName = data.name }

                let icon = runningApps.first { $0.processIdentifier == pid }?.icon
                let share = (data.rx + data.tx) / denom
                let isStale = data.ttl < TopProcessesService.graceCycles
                return TopProcess(name: niceName, pid: pid,
                                  rxBytesPerSec: data.rx, txBytesPerSec: data.tx,
                                  icon: icon, share: share, isStale: isStale)
            }

            DispatchQueue.main.async { self.processes = result }
        }
    }

    // MARK: - nettop subprocess

    private func runNettop() -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        task.arguments = ["-P", "-l", "1", "-J", "bytes_in,bytes_out"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError  = Pipe()
        do { try task.run() } catch { return "" }
        task.waitUntilExit()
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(),
                      encoding: .utf8) ?? ""
    }

    // MARK: - Parsing
    // nettop output format (one process per line, space-padded columns):
    //   name.pid   <bytes_in> <unit>   <bytes_out> <unit>
    // where unit ∈ {B, KiB, MiB, GiB}

    private func parseNettop(_ output: String) -> [(Int32, UInt64, UInt64, String)] {
        let units: Set<String> = ["B", "KiB", "MiB", "GiB"]
        var results: [(Int32, UInt64, UInt64, String)] = []

        for line in output.components(separatedBy: "\n") {
            let tok = line.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            guard tok.count >= 5,
                  units.contains(tok[tok.count - 1]),
                  units.contains(tok[tok.count - 3])
            else { continue }

            let outUnit  = tok[tok.count - 1]
            let outValue = tok[tok.count - 2]
            let inUnit   = tok[tok.count - 3]
            let inValue  = tok[tok.count - 4]

            let namePid  = tok.dropLast(4).joined(separator: " ")
            guard let dotIdx = namePid.lastIndex(of: "."),
                  let pid = Int32(namePid[namePid.index(after: dotIdx)...])
            else { continue }
            let name = String(namePid[..<dotIdx])

            results.append((pid,
                            parseBytes(inValue,  unit: inUnit),
                            parseBytes(outValue, unit: outUnit),
                            name))
        }
        return results
    }

    private func parseBytes(_ value: String, unit: String) -> UInt64 {
        guard let v = Double(value) else { return 0 }
        switch unit {
        case "KiB": return UInt64(v * 1_024)
        case "MiB": return UInt64(v * 1_048_576)
        case "GiB": return UInt64(v * 1_073_741_824)
        default:    return UInt64(v)
        }
    }
}
