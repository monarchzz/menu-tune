//
//  PlayerActivityObserver.swift
//  MenuTune
//
//  Watches Spotify and Apple Music for playback changes without asking them.
//

import AppKit
import Foundation

/// Calls `onChange` when Spotify or Apple Music announces a playback change (their
/// distributed notifications) or quits.
///
/// Lets detection that doesn't come from MediaRemote's stream (the polling fallback, or
/// asking the players directly) react right away instead of on the next poll.
final class PlayerActivityObserver: NSObject {
    /// Posted by the players on play, pause and track changes.
    private static let playerNotifications = ScriptablePlayer.allCases.map(
        \.playbackChangeNotification)

    private static let playerBundleIDs = Set(ScriptablePlayer.allCases.map(\.bundleID))

    private let onChange: () -> Void
    private var terminationObserver: NSObjectProtocol?

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        super.init()

        let center = DistributedNotificationCenter.default()
        for name in Self.playerNotifications {
            // Menu bar apps are rarely active; don't let AppKit hold these back until then.
            center.addObserver(
                self, selector: #selector(playerDidChange(_:)), name: name, object: nil,
                suspensionBehavior: .deliverImmediately)
        }

        // A player that quits may not announce it, and a state read from it directly
        // (not from MediaRemote) would otherwise stay on screen.
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let app =
                notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                as? NSRunningApplication
            guard let bundleID = app?.bundleIdentifier else { return }
            Task { @MainActor in
                guard Self.playerBundleIDs.contains(bundleID) else { return }
                self?.notify("\(bundleID) quit")
            }
        }
    }

    /// Stops observing. Call before releasing the observer.
    func invalidate() {
        DistributedNotificationCenter.default().removeObserver(self)
        if let terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver)
        }
        terminationObserver = nil
    }

    @objc nonisolated private func playerDidChange(_ notification: Notification) {
        let name = notification.name.rawValue
        Task { @MainActor in self.notify(name) }
    }

    private func notify(_ reason: String) {
        Log.debug("Player activity: \(reason)", category: .playback)
        onChange()
    }
}
