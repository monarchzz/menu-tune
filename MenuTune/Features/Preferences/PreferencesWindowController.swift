//
//  PreferencesWindowController.swift
//  MenuTune
//
//  Window controller for displaying the preferences window.
//

import AppKit
import SwiftUI

// MARK: - Preferences Window Controller

/// Window controller for displaying the preferences window.
/// Inherits from NSWindowController to get proper macOS window management including sidebar toggle.
final class PreferencesWindowController: NSWindowController {

    // MARK: - Initialization

    convenience init(preferences: PreferencesModel) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 450),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        window.title = "Menu Tune Preferences"
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        window.center()

        let preferencesView = PreferencesView(preferences: preferences)
        window.contentViewController = NSHostingController(rootView: preferencesView)

        self.init(window: window)
    }

    // MARK: - Window Management

    /// Shows the preferences window with activation.
    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
