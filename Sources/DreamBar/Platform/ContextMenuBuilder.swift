//
//  ContextMenuBuilder.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import AppKit

/// Builds the `NSMenu` shown on right-click of the menu-bar item.
enum ContextMenuBuilder {

    static func makeMenu(target: AnyObject,
                         copy copySelector: Selector,
                         share shareSelector: Selector) -> NSMenu {
        let menu = NSMenu(title: "DreamBar")

        let copyItem = NSMenuItem(
            title: "Copy Statistics".localized,
            action: copySelector, keyEquivalent: "")
        copyItem.target = target
        menu.addItem(copyItem)

        let shareItem = NSMenuItem(
            title: "Share Statistics".localized,
            action: shareSelector, keyEquivalent: "")
        shareItem.target = target
        menu.addItem(shareItem)

        menu.addItem(.separator())

        let openSettings = NSMenuItem(
            title: "Settings…".localized,
            action: #selector(AppKitSettingsBridge.openSettings),
            keyEquivalent: ",")
        openSettings.target = AppKitSettingsBridge.shared
        menu.addItem(openSettings)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "Quit DreamBar".localized,
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        menu.addItem(quit)

        return menu
    }
}

/// Tiny AppKit bridge that opens the manually-managed Settings window.
/// Routed through a singleton so it can be invoked from both NSMenu items
/// (which require @objc targets) and from SwiftUI buttons.
final class AppKitSettingsBridge: NSObject {
    static let shared = AppKitSettingsBridge()

    @objc func openSettings() {
        Task { @MainActor in SettingsWindowController.shared.open() }
    }
}
