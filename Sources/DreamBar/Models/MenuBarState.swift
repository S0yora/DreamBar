//
//  MenuBarState.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import AppKit
import Combine
import LaunchAtLogin
import SwiftUI
import SystemConfiguration

enum IndicatorStyle: String, CaseIterable {
    case arrows = "Arrows"
    case dots = "Dots"
    case none = "None"
}

/// Drives the menu-bar status item: subscribes to NetTrafficStat counters once
/// per second, formats them with `ByteFormatter`, and rebuilds the displayed
/// `NSImage` whenever a relevant setting or speed sample changes.
final class MenuBarState: ObservableObject {

    // MARK: - User-facing settings (persisted via @AppStorage)

    @AppStorage("displayMode")        var displayMode: DisplayMode    = .both
    @AppStorage("indicatorStyle")     var indicatorStyle: IndicatorStyle = .arrows
    @AppStorage("isColored")          var isColored: Bool             = false
    @AppStorage("unitType")           var unitType: UnitType          = .bytes
    @AppStorage("fixedUnit")          var fixedUnit: FixedUnit        = .auto
    @AppStorage("fontSize")           var fontSize: Double            = 9.0
    @AppStorage("textSpacing")        var textSpacing: Double         = 0.0
    @AppStorage("characterSpacing")   var characterSpacing: Double    = 0.0
    /// Horizontal gap (in points) between the arrow/dot glyph and the value
    /// text in the menu-bar item. New in 2.0.
    @AppStorage("iconTextSpacing")    var iconTextSpacing: Double     = 2.0
    
    @AppStorage("panelHeight")        var panelHeight: Double         = 600.0

    /// Convenience pass-through for the LaunchAtLogin package.
    var autoLaunchEnabled: Bool {
        get { LaunchAtLogin.isEnabled }
        set { LaunchAtLogin.isEnabled = newValue }
    }

    // MARK: - Published outputs

    /// Latest rendered status-bar image. The `StatusItemController` subscribes
    /// to this and assigns it to the NSStatusItem's button on every change.
    @Published private(set) var iconImage: NSImage = NSImage()

    /// Cached formatted strings — used by the popover (DetailedStatusView) to
    /// avoid re-formatting the same numbers in two places.
    @Published private(set) var uploadLine: String   = "0.00 KB/s"
    @Published private(set) var downloadLine: String = "0.00 KB/s"

    // MARK: - Sampling

    private var cancellables = Set<AnyCancellable>()
    private var lastUploadBPS: Double = 0
    private var lastDownloadBPS: Double = 0
    private var lastRenderedUp: String?
    private var lastRenderedDown: String?

    init() {
        rebuildIcon(uploadBPS: 0, downloadBPS: 0)
        
        // Subscribe to TrafficService.shared.uploadHistory and downloadHistory
        TrafficService.shared.$uploadHistory
            .combineLatest(TrafficService.shared.$downloadHistory)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] uploadHist, downloadHist in
                let up = uploadHist.last ?? 0
                let down = downloadHist.last ?? 0
                self?.rebuildIcon(uploadBPS: up, downloadBPS: down)
            }
            .store(in: &cancellables)
    }

    private func primaryInterface() -> String? {
        let store = SCDynamicStoreCreate(nil, "DreamBarPrimaryIface" as CFString, nil, nil)
        let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString)
        return (global as? [String: Any])?["PrimaryInterface"] as? String
    }

    // MARK: - Rendering

    private func rebuildIcon(uploadBPS: Double, downloadBPS: Double, force: Bool = false) {
        lastUploadBPS = uploadBPS
        lastDownloadBPS = downloadBPS

        let up   = ByteFormatter.formatSpeed(bytesPerSecond: uploadBPS,   unitType: unitType, fixed: fixedUnit)
        let down = ByteFormatter.formatSpeed(bytesPerSecond: downloadBPS, unitType: unitType, fixed: fixedUnit)

        let nextUp   = up.combined
        let nextDown = down.combined
        
        let didChange = force || nextUp != lastRenderedUp || nextDown != lastRenderedDown
        
        if nextUp != uploadLine { uploadLine = nextUp }
        if nextDown != downloadLine { downloadLine = nextDown }
        
        guard didChange else { return }
        lastRenderedUp = nextUp
        lastRenderedDown = nextDown

        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .semibold)

        var rows: [MenuBarIconGenerator.Row] = []
        let upColor: NSColor?   = isColored ? .systemBlue  : nil
        let downColor: NSColor? = isColored ? .systemGreen : nil
        
        var upGlyph: String? = nil
        var downGlyph: String? = nil
        
        switch indicatorStyle {
        case .arrows:
            upGlyph = "↑"
            downGlyph = "↓"
        case .dots:
            upGlyph = "●"
            downGlyph = "●"
        case .none:
            break
        }

        if displayMode == .both || displayMode == .uploadOnly {
            rows.append(.init(glyph: upGlyph,   text: nextUp,   color: upColor))
        }
        if displayMode == .both || displayMode == .downloadOnly {
            rows.append(.init(glyph: downGlyph, text: nextDown, color: downColor))
        }

        iconImage = MenuBarIconGenerator.render(
            rows: rows,
            font: font,
            iconTextGap: CGFloat(iconTextSpacing),
            lineSpacing: CGFloat(textSpacing),
            kern: CGFloat(characterSpacing))
    }

    /// Triggered from SettingsView when a typography slider changes so the
    /// menu bar updates immediately instead of waiting for the next sample.
    func refreshIconForSettingsChange() {
        rebuildIcon(uploadBPS: lastUploadBPS, downloadBPS: lastDownloadBPS, force: true)
    }
}
