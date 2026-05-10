//
//  AppDelegate.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import AppKit
import SwiftUI

/// Notification names used to bridge the right-click context-menu actions
/// (which originate from AppKit) to the SwiftUI popup content.
extension Notification.Name {
    static let dreamBarCopyStats  = Notification.Name("dreamBarCopyStats")
    static let dreamBarShareStats = Notification.Name("dreamBarShareStats")
}

/// Application lifecycle owner. Creates the menu-bar status item, the popup
/// panel that hosts the SwiftUI status view, and wires up the right-click
/// menu.
final class AppDelegate: NSObject, NSApplicationDelegate {

    static private(set) weak var shared: AppDelegate?

    /// Shared menu-bar state — exposed to the SwiftUI hierarchy via the
    /// `DreamBarApp` Settings scene.
    let menuBarState = MenuBarState()

    private(set) var statusItemController: StatusItemController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        // Defensive: Info.plist already declares LSUIElement=true so this is a
        // menu-bar-only app, but explicitly setting `.accessory` here covers
        // the rare case where the binary is run outside the bundle (e.g. by
        // SPM during development) and Info.plist isn't picked up.
        NSApp.setActivationPolicy(.accessory)

        let controller = StatusItemController(state: menuBarState)
        controller.statisticsTextProvider = { StatsTextHolder.shared.text }
        controller.install()
        self.statusItemController = controller
    }

    /// Prevents AppKit from quitting the process when the (transient) Settings
    /// window is closed. Without this override a SwiftUI menu-bar app whose
    /// only registered Scene is `Settings { ... }` terminates the moment the
    /// settings window closes — taking the status-bar icon with it. Returning
    /// `false` here keeps the process alive so the icon stays in the menu bar
    /// for the entire user session.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
