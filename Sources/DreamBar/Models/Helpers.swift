//
//  Helpers.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import Foundation

extension Timer {
    /// Schedules a repeating timer on the main runloop in `.common` mode so
    /// it keeps firing while the menu-bar popover/panel is open (default-mode
    /// timers freeze when AppKit enters event-tracking mode, which is why the
    /// previous implementation occasionally showed "0 B/s" until the popover
    /// was closed and re-opened).
    @discardableResult
    static func commonScheduled(interval: TimeInterval,
                                repeats: Bool,
                                action: @escaping () -> Void) -> Timer {
        let t = Timer(timeInterval: interval, repeats: repeats) { _ in action() }
        RunLoop.main.add(t, forMode: .common)
        return t
    }
}
