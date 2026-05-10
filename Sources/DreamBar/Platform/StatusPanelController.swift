//
//  StatusPanelController.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import AppKit
import SwiftUI

final class StatusPanelController: NSObject, NSPopoverDelegate {

    private let contentProvider: () -> AnyView
    private var popover: NSPopover?

    init<Content: View>(@ViewBuilder content: @escaping () -> Content) {
        self.contentProvider = { AnyView(content().applyAppLanguage()) }
        super.init()
    }

    private func ensurePopover() -> NSPopover {
        if let p = popover { return p }

        let p = NSPopover()
        p.contentSize = NSSize(width: 340, height: UserDefaults.standard.double(forKey: "panelHeight") > 0 ? UserDefaults.standard.double(forKey: "panelHeight") : 600)
        p.behavior = .transient
        p.animates = true
        p.setValue(true, forKey: "shouldHideAnchor")

        let hosting = NSHostingController(rootView: contentProvider())
        p.contentViewController = hosting
        p.delegate = self
        
        self.popover = p
        return p
    }

    var isShown: Bool {
        popover?.isShown == true
    }

    func toggle(below button: NSStatusBarButton) {
        if isShown {
            close()
        } else {
            show(below: button)
        }
    }

    func show(below button: NSStatusBarButton) {
        let p = ensurePopover()
        
        let height = UserDefaults.standard.double(forKey: "panelHeight")
        p.contentSize = NSSize(width: 340, height: height > 0 ? height : 600)
        
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        
        p.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        
        // Offset window up to remove the gap left by the hidden anchor
        if let window = p.contentViewController?.view.window {
            var frame = window.frame
            frame.origin.y += 9
            window.setFrame(frame, display: true)
        }
        
        p.contentViewController?.view.window?.makeKey()
    }

    func close() {
        popover?.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        // Destroy the popover so its SwiftUI view and all @StateObjects are deallocated,
        // stopping any background timers (e.g. nettop, VPN polling) from burning CPU.
        self.popover?.contentViewController = nil
        self.popover = nil
    }
}
