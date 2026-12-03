//
//  PopoverWindow.swift
//  MenuTune
//
//  Custom floating panel for the playback popover.
//

import AppKit
import SwiftUI

// MARK: - Popover Window

/// Custom NSPanel for displaying the playback popover.
/// Floats above other windows and dismisses on outside click.
final class PopoverWindow: NSPanel {

    // MARK: - Properties

    private let visualEffectView: NSVisualEffectView

    // MARK: - Initialization

    init<Content: View>(rootView: Content) {
        let contentRect = NSRect(x: 0, y: 0, width: 300, height: 300)

        // Setup Visual Effect View
        visualEffectView = NSVisualEffectView(frame: contentRect)
        visualEffectView.material = .hudWindow
        visualEffectView.state = .active
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = 12
        visualEffectView.layer?.masksToBounds = true

        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: true
        )

        configureWindow()
        setupContentView(rootView: rootView)
    }

    // MARK: - Configuration

    private func configureWindow() {
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.transient, .canJoinAllSpaces]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = false
        becomesKeyOnlyIfNeeded = true
    }

    private func setupContentView<Content: View>(rootView: Content) {
        // Create container view for proper corner masking
        let containerView = NSView(frame: visualEffectView.bounds)
        containerView.wantsLayer = true
        containerView.layer?.cornerRadius = 12
        containerView.layer?.masksToBounds = true

        // Add visual effect view as background
        visualEffectView.autoresizingMask = [.width, .height]
        containerView.addSubview(visualEffectView)

        // Create hosting view with transparent background
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = containerView.bounds
        hostingView.autoresizingMask = [.width, .height]

        // Ensure hosting view is fully transparent
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.layer?.isOpaque = false

        containerView.addSubview(hostingView)
        contentView = containerView
    }

    // MARK: - Window Behavior

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // MARK: - Keyboard

    /// Called when the user presses Esc while the panel is key.
    var onCancel: (() -> Void)?

    /// Esc arrives here when a view in the panel interprets the key event
    /// (`interpretKeyEvents` maps Esc to `cancelOperation(_:)`).
    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    /// Esc that no view handled reaches the window as a plain key down.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == Self.escapeKeyCode {
            onCancel?()
        } else {
            super.keyDown(with: event)
        }
    }

    private static let escapeKeyCode: UInt16 = 53
}
