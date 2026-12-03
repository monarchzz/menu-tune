//
//  PlaybackModel.swift
//  MenuTune
//
//  The popover's playback state, mirrored from NowPlayingService.
//

import Combine
import Foundation
import SwiftUI

// MARK: - Playback Model

/// The popover's view of `NowPlayingService`'s state, and its playback commands.
/// Any source is shown (including browsers), but only Spotify and Apple Music can be
/// controlled.
@Observable
@MainActor
final class PlaybackModel {

    // MARK: - Observable Properties

    var image: NSImage?
    var isPlaying: Bool = false
    var title: String = ""
    var artist: String = ""
    var totalTime: Double = 1
    /// Self-advancing playback position; read it through `currentTime(at:)`.
    var position: PlaybackPosition = .zero
    var playerType: PlayerType = .none
    var sourceAppBundleID: String?

    // MARK: - Properties

    private var cancellables = Set<AnyCancellable>()

    /// Returns true if the current source supports playback controls.
    var supportsControl: Bool {
        playerType.supportsControl
    }

    /// The playback position at `date` (advances on its own while playing).
    func currentTime(at date: Date = Date()) -> Double {
        position.value(at: date, duration: totalTime)
    }

    /// Icon for the current player type.
    var playerIcon: PlayerIcon {
        playerType.icon
    }

    // MARK: - Initialization

    init() {
        // Subscribe to `NowPlayingService` via Combine (deliver on main runloop)
        NowPlayingService.shared.publisher
            .receive(on: RunLoop.main)
            .sink { [weak self] state in
                guard let self else { return }
                if let state {
                    self.applyState(state)
                } else {
                    self.reset()
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Public Methods

    // `NowPlayingService.perform` sends the command to the current source's player (only
    // Spotify and Apple Music can be controlled) and shows its effect right away.

    /// Toggles between play and pause (only for controllable sources).
    func togglePlayPause() {
        NowPlayingService.shared.perform(.togglePlayPause)
    }

    /// Skips to the next track (only for controllable sources).
    func skipForward() {
        NowPlayingService.shared.perform(.next)
    }

    /// Skips to the previous track (only for controllable sources).
    func skipBack() {
        NowPlayingService.shared.perform(.previous)
    }

    /// Seeks to the given position (only for controllable sources).
    /// Call once per user gesture (e.g. when a scrub ends), not continuously while dragging.
    func updatePlaybackPosition(to seconds: Double) {
        guard supportsControl else { return }

        let target = min(max(0, seconds), totalTime)
        position = PlaybackPosition(elapsed: target, timestamp: Date(), rate: position.rate)
        NowPlayingService.shared.perform(.seek(seconds: target))
    }

    /// Opens the current music app.
    func openMusicApp() {
        guard let bundleID = sourceAppBundleID else { return }
        ScriptService.shared.openApp(bundleID: bundleID)
    }

    // MARK: - Private Methods

    // Apply NowPlayingState emitted by NowPlayingService
    private func applyState(_ state: NowPlayingState) {
        title = state.title
        artist = state.artist
        isPlaying = state.isPlaying
        sourceAppBundleID = state.sourceAppBundleID
        totalTime = state.totalTime > 0 ? state.totalTime : 1
        position = state.position

        image = state.artwork

        let newPlayerType = PlayerType.from(bundleID: state.sourceAppBundleID)
        if newPlayerType != playerType {
            playerType = newPlayerType
            Log.debug("Player switched to \(newPlayerType)", category: .playback)
        }
    }

    private func reset() {
        title = ""
        artist = ""
        isPlaying = false
        image = nil
        position = .zero
        totalTime = 1
        sourceAppBundleID = nil
        playerType = .none
    }
}
