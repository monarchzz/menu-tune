//
//  PopoverManager.swift
//  MenuTune
//
//  Manages showing and hiding the playback popover.
//

import AppKit
import SwiftUI

// MARK: - Popover Manager

/// Manages the playback popover window visibility and positioning.
@MainActor
final class PopoverManager {

    // MARK: - Properties

    private var window: PopoverWindow

    /// Incremented on every show and dismiss, so a fade-out that finishes after the
    /// popover was shown again doesn't hide it.
    private var presentation = 0

    /// The status item button the popover was last shown from.
    private weak var anchorButton: NSStatusBarButton?

    /// Observes the anchor button's window moving, to keep the popover centered on it.
    private var anchorMoveObserver: NSObjectProtocol?

    /// Animation duration for show/hide transitions
    private let animationDuration: TimeInterval = 0.2

    private enum Layout {
        /// Space between the bottom of the menu bar and the popover.
        static let gapBelowMenuBar: CGFloat = 4
    }

    // MARK: - Initialization

    init<Content: View>(contentView: Content) {
        self.window = PopoverWindow(rootView: contentView)
        window.onCancel = { [weak self] in self?.dismiss() }
    }

    isolated deinit {
        if let anchorMoveObserver {
            NotificationCenter.default.removeObserver(anchorMoveObserver)
        }
    }

    // MARK: - Public Methods

    /// Whether the popover window is currently visible.
    var isVisible: Bool { window.isVisible }

    /// Dismisses the popover with animation.
    func dismiss() {
        guard window.isVisible else { return }

        presentation += 1
        let dismissal = presentation

        NSAnimationContext.runAnimationGroup { context in
            context.duration = animationDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            Task { @MainActor in
                // Skip if the popover was shown again while fading out.
                guard let self, self.presentation == dismissal else { return }
                self.window.orderOut(nil)
                self.window.alphaValue = 1
            }
        }
    }

    /// Resizes the popover, keeping its top edge fixed and re-centering it on the status
    /// item button (the button may have moved, and a width change would otherwise leave
    /// the popover off-center or partly off-screen).
    func resize(to size: CGSize) {
        let currentFrame = window.frame
        guard size != currentFrame.size else { return }

        guard window.isVisible,
            let screen = anchorButton?.window?.screen ?? window.screen
        else {
            // Hidden: only the size matters, `show` positions it next time.
            window.setFrame(NSRect(origin: currentFrame.origin, size: size), display: false)
            return
        }

        let midX = anchorButton.flatMap(screenFrame(of:))?.midX ?? currentFrame.midX
        let newFrame = Self.popoverFrame(
            size: size,
            centeredOn: midX,
            top: currentFrame.maxY,
            within: screen.visibleFrame
        )
        window.setFrame(newFrame, display: true, animate: true)
    }

    /// Re-centers the visible popover on the status item button, keeping its top edge and
    /// size, e.g. after the status item changed width and the button moved. Does nothing
    /// when the popover is hidden or already centered.
    private func reposition() {
        guard window.isVisible,
            let button = anchorButton,
            let buttonFrame = screenFrame(of: button),
            let screen = button.window?.screen ?? window.screen
        else { return }

        let currentFrame = window.frame
        let newFrame = Self.popoverFrame(
            size: currentFrame.size,
            centeredOn: buttonFrame.midX,
            top: currentFrame.maxY,
            within: screen.visibleFrame
        )
        // Ignore sub-point differences (AppKit rounds window frames, e.g. 875.5 → 875) so
        // an unchanged button never nudges the popover.
        guard abs(newFrame.minX - currentFrame.minX) >= 1
            || abs(newFrame.minY - currentFrame.minY) >= 1
        else { return }

        Log.debug(
            "Re-centering popover on status item: x \(currentFrame.minX) → \(newFrame.minX)",
            category: .ui)
        window.setFrame(newFrame, display: true, animate: true)
    }

    /// Shows the popover below the status item button, centered on it.
    func show(relativeTo button: NSStatusBarButton?) {
        guard let button,
            let buttonWindow = button.window,
            let buttonFrame = screenFrame(of: button),
            let screen = buttonWindow.screen
        else { return }

        anchorButton = button
        observeMoves(of: buttonWindow)
        presentation += 1

        // Anchor below the status item's window, which spans the full menu bar height
        // (the button itself is shorter, e.g. 22 pt in a 39 pt notched menu bar), rather
        // than `screen.visibleFrame.maxY`: when the menu bar auto-hides, the visible frame
        // reaches the top of the screen and the popover would cover the revealed menu bar.
        let top = min(buttonWindow.frame.minY, screen.frame.maxY) - Layout.gapBelowMenuBar
        let frame = Self.popoverFrame(
            size: window.frame.size,
            centeredOn: buttonFrame.midX,
            top: top,
            within: screen.visibleFrame
        )

        // Show with animation
        window.setFrame(frame, display: false)
        window.alphaValue = 0
        window.makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = animationDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1
        }
    }

    /// Re-centers the popover whenever the status item's window moves while it's visible.
    ///
    /// When the status item changes width (e.g. a new track while the popover is open),
    /// the status bar first resizes its window in place and only moves it to its new
    /// position later (30–400 ms in testing), so neither the length change nor the next
    /// run-loop turn has the final button frame; `didMoveNotification` does. Resizes are
    /// ignored: their origin is stale, and following them would make the popover jump
    /// twice.
    private func observeMoves(of buttonWindow: NSWindow) {
        if let anchorMoveObserver {
            NotificationCenter.default.removeObserver(anchorMoveObserver)
        }
        anchorMoveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: buttonWindow,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reposition()
            }
        }
    }

    // MARK: - Geometry

    /// Frame for a popover of `size` whose top edge is at `top`, horizontally centered on
    /// `midX` and kept inside `bounds` (the screen's visible frame).
    nonisolated static func popoverFrame(
        size: CGSize,
        centeredOn midX: CGFloat,
        top: CGFloat,
        within bounds: CGRect
    ) -> CGRect {
        let width = min(size.width, bounds.width)
        let x = min(max(midX - width / 2, bounds.minX), bounds.maxX - width)
        let y = max(top - size.height, bounds.minY)
        return CGRect(x: x, y: y, width: width, height: size.height)
    }

    /// The button's frame in screen coordinates.
    private func screenFrame(of button: NSStatusBarButton) -> NSRect? {
        guard let buttonWindow = button.window else { return nil }
        return buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
    }
}
