//
//  DreamBarApp.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import AppKit

/// Imperative `@main` entry point.
///
/// Menu-bar-only apps that registered only a SwiftUI `Settings { ... }` scene
/// were observed to terminate immediately after launch on some macOS 14
/// configurations — `applicationDidFinishLaunching` would never fire and the
/// status-bar icon never appeared. Driving `NSApplication` directly here is
/// the same recipe used by Bartender, iStat Menus, etc.: the process runs as
/// long as the AppDelegate is alive, and the SwiftUI views are hosted inside
/// `NSHostingController`s that we own (popup panel + Settings window).
@main
enum DreamBarApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // LSUIElement=true in Info.plist already implies .accessory, but
        // setting it explicitly here makes the app behave correctly even
        // when the binary is run from `swift run` outside the .app bundle.
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
