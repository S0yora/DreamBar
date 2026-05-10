//
//  StatusItemController.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import AppKit
import Combine
import SwiftUI

/// Manages the application's `NSStatusItem`, the floating popup panel that
/// hosts the SwiftUI status view, and the right-click context menu.
///
/// Replaces SwiftUI's `MenuBarExtra` because that API forwards both left- and
/// right-mouse-up events through its own toggle handler, making it impossible
/// to show a custom right-click `NSMenu` reliably (the popover would open and
/// immediately dismiss).
final class StatusItemController: NSObject {

    let statusItem: NSStatusItem
    private let panelController: StatusPanelController
    private let state: MenuBarState
    private var cancellables: Set<AnyCancellable> = []

    /// Cached statistics text source — refreshed by the SwiftUI popup, used
    /// when the user clicks Copy/Share from the right-click menu (which can
    /// fire while the popup is closed).
    var statisticsTextProvider: (() -> String)?

    init(state: MenuBarState) {
        self.state = state
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // Lazy: the SwiftUI tree (and its 12 service @StateObjects) is only
        // built on first show, so the menu-bar icon appears instantly.
        self.panelController = StatusPanelController {
            DetailedStatusView().environmentObject(state)
        }
        super.init()
    }

    func install() {
        guard let button = statusItem.button else { return }
        button.image = state.iconImage
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(buttonClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        // Keep the menu-bar image in sync with published state.
        state.$iconImage
            .receive(on: RunLoop.main)
            .sink { [weak button] image in button?.image = image }
            .store(in: &cancellables)
    }

    @objc private func buttonClicked(_ sender: NSStatusBarButton) {
        print("[Button] buttonClicked — event=\(NSApp.currentEvent.map { "\($0.type)" } ?? "nil")")
        guard let event = NSApp.currentEvent else { togglePanel(); return }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu()
        } else {
            togglePanel()
        }
    }

    private func togglePanel() {
        guard let button = statusItem.button else { return }
        panelController.toggle(below: button)
    }

    private func showContextMenu() {
        let menu = ContextMenuBuilder.makeMenu(
            target: self, copy: #selector(copyStats), share: #selector(shareStats))
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    // MARK: - Right-click actions

    @objc private func copyStats() {
        let text = statisticsTextProvider?() ?? ""
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc private func shareStats() {
        let text = statisticsTextProvider?() ?? ""
        guard !text.isEmpty, let button = statusItem.button else { return }
        let picker = NSSharingServicePicker(items: [text])
        // Anchor relative to the status-item button so the picker pops out
        // of the menu bar regardless of whether the popup panel is currently
        // shown.
        picker.show(relativeTo: button.bounds,
                    of: button,
                    preferredEdge: .minY)
    }
}
