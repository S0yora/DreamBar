//
//  StatsTextHolder.swift
//  DreamBar
//
//  Copyright © 2026 S0yora. All rights reserved.
//

import Foundation

/// Latest statistics summary, written by `DetailedStatusView` and read from
/// the right-click menu (Copy / Share). Decouples the AppKit menu actions
/// from the SwiftUI view: the menu can fire while the popup is closed but
/// still has access to the most recent text snapshot.
final class StatsTextHolder {
    static let shared = StatsTextHolder()
    private init() {}

    private let lock = NSLock()
    private var _text: String = ""

    var text: String {
        get { lock.lock(); defer { lock.unlock() }; return _text }
        set { lock.lock(); _text = newValue; lock.unlock() }
    }
}
