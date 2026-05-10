//
//  SettingsWindowController.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import AppKit
import SwiftUI

/// Singleton settings window for `LSUIElement` apps.
///
/// SwiftUI's built-in `Settings { ... }` scene is unreliable in menu-bar apps
/// — the `showSettingsWindow:` selector is dispatched through the responder
/// chain, which can be empty while the popup panel is non-key, so the gear
/// button silently does nothing. We instead host the SwiftUI `SettingsView`
/// inside a manually managed `NSWindow`, which gives us deterministic open /
/// raise behaviour and proper deduplication on repeated clicks.
@MainActor
final class SettingsWindowController {

    static let shared = SettingsWindowController()
    private init() {}

    private var window: NSWindow?

    func open() {
        guard let state = AppDelegate.shared?.menuBarState else { return }
        // If the window already exists, just bring it forward.
        if let existing = window {
            existing.title = "DreamBar Settings".localized
            if #available(macOS 14.0, *) {
                NSApp.activate()
            } else {
                NSApp.activate(ignoringOtherApps: true)
            }
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let host = NSHostingController(
            rootView: SettingsView()
                .environmentObject(state)
                .applyAppLanguage())
        let w = NSWindow(contentViewController: host)
        w.title = "DreamBar Settings".localized
        w.styleMask = [.titled, .closable, .miniaturizable]
        w.setContentSize(NSSize(width: 460, height: 620))
        w.isReleasedWhenClosed = false
        w.center()
        // Drop the strong reference when the user closes the window so the
        // next "open" creates a fresh one with a clean SwiftUI state tree.
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: w, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.window = nil } }
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        w.makeKeyAndOrderFront(nil)
        self.window = w
    }
}
