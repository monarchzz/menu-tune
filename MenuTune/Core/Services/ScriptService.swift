//
//  ScriptService.swift
//  MenuTune
//
//  The scripts Menu Tune runs: Spotify / Apple Music commands and queries (AppleScript)
//  and one-shot MediaRemote queries (JXA in `osascript`).
//

import AppKit
import Foundation

// MARK: - Enums

/// A playback command for a scriptable player.
enum PlaybackAction: Sendable {
    case togglePlayPause
    case next
    case previous
    case seek(seconds: Double)
}

/// What a one-shot MediaRemote query found.
enum MediaRemoteSnapshot: Sendable {
    /// The query failed, or MediaRemote can't be used on this system.
    case unavailable
    /// MediaRemote works but reports no now-playing app.
    case nothingPlaying
    /// `bundleID` is the now-playing app; `info` is MediaRemote's metadata for it, if any.
    case app(bundleID: String, info: NowPlayingInfo?)
}

/// Result of an artwork fetch.
enum ArtworkFetchResult: Sendable {
    /// Image data for the requested track.
    case found(Data)
    /// The track has no artwork, or it couldn't be loaded.
    case notAvailable
    /// The player is already (or still) on a different track than the one requested.
    case otherTrack
}

extension ArtworkFetchResult: CustomStringConvertible {
    nonisolated var description: String {
        switch self {
        case .found(let data):
            "found (\(ArtworkPixels.describe(ArtworkPixels.size(of: data))), \(data.count) bytes)"
        case .notAvailable: "not available"
        case .otherTrack: "other track"
        }
    }
}

// MARK: - Script Service

/// Runs every script Menu Tune needs. Other types use this service instead of calling
/// `AppleScriptRunner` or `osascript` directly.
final class ScriptService {

    // MARK: - Singleton

    static let shared = ScriptService()
    private init() {}

    // MARK: - Playback Commands

    /// Sends `action` to `player`. Fire-and-forget, but queued in order behind every
    /// script already submitted (see `AppleScriptRunner`).
    func execute(_ action: PlaybackAction, on player: ScriptablePlayer) {
        AppleScriptRunner.enqueueAppleScript(Self.commandScript(for: action, on: player))
    }

    /// The AppleScript that sends `action` to `player`.
    nonisolated static func commandScript(for action: PlaybackAction, on player: ScriptablePlayer)
        -> String
    {
        let command =
            switch action {
            case .togglePlayPause: "playpause"
            case .next: "next track"
            case .previous: "previous track"
            case .seek(let seconds): "set player position to \(seconds)"
            }
        return "tell application \"\(player.scriptingName)\" to \(command)"
    }

    // MARK: - Now Playing Info

    /// Queries MediaRemote once, in a single `osascript` launch: the now-playing app's
    /// bundle ID and its metadata, including the position timestamp and playback rate.
    ///
    /// Used by the polling fallback; the streaming mode gets the same snapshot from
    /// `MediaRemoteStream.js`.
    func fetchMediaRemoteNowPlaying() async -> MediaRemoteSnapshot {
        guard let output = await runOsascript(Self.mediaRemoteSnapshotScript, language: .javaScript),
            let payload = MediaRemotePayload.decode(output)
        else {
            return .unavailable
        }
        if let error = payload.error {
            Log.debug("MediaRemote query error: \(error)", category: .scripts)
        }
        return payload.snapshot
    }

    /// One-shot version of the snapshot in `MediaRemoteStream.js`; prints the same JSON.
    private static let mediaRemoteSnapshotScript = """
        ObjC.import('Foundation');

        function run() {
            $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework').load;
            const request = $.NSClassFromString('MRNowPlayingRequest');
            if (!request || request.isNil()) {
                return JSON.stringify({ error: 'MRNowPlayingRequest unavailable' });
            }

            const string = (v) => {
                if (!v || v.isNil()) return undefined;
                const s = ObjC.unwrap(v);
                return typeof s === 'string' ? s : undefined;
            };
            const result = {};

            const playerPath = request.localNowPlayingPlayerPath;
            if (playerPath && !playerPath.isNil()) {
                const client = playerPath.client;
                if (client && !client.isNil()) {
                    result.bundleID = string(client.bundleIdentifier);
                }
            }

            const item = request.localNowPlayingItem;
            const info = item && !item.isNil() ? item.nowPlayingInfo : null;
            if (info && !info.isNil()) {
                const value = (key) => {
                    const v = info.valueForKey('kMRMediaRemoteNowPlayingInfo' + key);
                    return v && !v.isNil() ? v : null;
                };
                const number = (key) => {
                    const v = value(key);
                    return v ? v.doubleValue : undefined;
                };
                result.title = string(value('Title'));
                result.artist = string(value('Artist'));
                result.album = string(value('Album'));
                result.duration = number('Duration');
                result.elapsed = number('ElapsedTime');
                result.rate = number('PlaybackRate');
                const timestamp = value('Timestamp');
                if (timestamp) {
                    result.timestamp = timestamp.timeIntervalSince1970;
                }
            }
            return JSON.stringify(result);
        }
        """

    /// Fetches now playing info from `player`.
    /// - Returns: NowPlayingInfo if the player has a track playing or paused, nil otherwise.
    func fetchInfo(from player: ScriptablePlayer) async -> NowPlayingInfo? {
        // The duration is in milliseconds for Spotify and in seconds for Music.
        let script = """
            if application "\(player.scriptingName)" is running then
                tell application "\(player.scriptingName)"
                    if player state is playing or player state is paused then
                        set trackName to name of current track
                        set artistName to artist of current track
                        set albumName to album of current track
                        set isPlaying to (player state is playing)
                        set trackDuration to duration of current track
                        set currentSec to player position
                        return trackName & "\\t" & artistName & "\\t" & albumName & "\\t" & isPlaying & "\\t" & trackDuration & "\\t" & currentSec
                    end if
                end tell
            end if
            return ""
            """

        guard let result = await AppleScriptRunner.runAppleScript(script) else { return nil }
        return Self.parseTrackInfo(result, from: player)
    }

    /// Parses the output of `fetchInfo(from:)`'s script: name, artist, album, playing,
    /// duration (in `player`'s units) and position (seconds), separated by tabs. Numbers
    /// may use a decimal comma (AppleScript formats reals with the user's locale).
    /// - Returns: `nil` for empty or malformed output.
    nonisolated static func parseTrackInfo(_ output: String, from player: ScriptablePlayer)
        -> NowPlayingInfo?
    {
        guard !output.isEmpty else { return nil }
        let parts = output.components(separatedBy: "\t")
        guard parts.count >= 6 else { return nil }

        func number(_ text: String) -> Double? {
            Double(text.replacingOccurrences(of: ",", with: "."))
        }
        // An unreadable duration counts as one second.
        let totalTime = number(parts[4]).map { $0 / player.durationUnitsPerSecond } ?? 1
        let currentTime = number(parts[5]) ?? 0

        return NowPlayingInfo(
            title: parts[0],
            artist: parts[1],
            album: parts[2],
            isPlaying: parts[3] == "true",
            sourceAppBundleID: player.bundleID,
            totalTime: totalTime,
            currentTime: min(currentTime, totalTime)
        )
    }

    // MARK: - Artwork

    /// What a player's artwork script returned.
    private nonisolated struct PlayerArtworkReply: Sendable {
        enum Artwork: Sendable {
            /// Spotify: a URL to download (empty or missing when the track has none).
            case url(String?)
            /// Music: the image data itself (missing when the track has none).
            case data(Data?)
        }
        let name: String
        let album: String?
        let artwork: Artwork
    }

    /// Fetches artwork from `player` for the track `info` describes: Spotify reports an
    /// artwork URL, Music the raw image data.
    ///
    /// The track's name and album are read in the same script as the artwork, so artwork
    /// of a track the player has already skipped to (or not yet left) is never returned
    /// for `info` (see `NowPlayingInfo.isSameTrack(title:album:)`).
    func fetchArtwork(from player: ScriptablePlayer, for info: NowPlayingInfo) async
        -> ArtworkFetchResult
    {
        let reply = await AppleScriptRunner.runAppleScript(Self.artworkScript(for: player)) {
            descriptor -> PlayerArtworkReply? in
            guard descriptor.numberOfItems >= 2,
                let name = descriptor.atIndex(1)?.stringValue
            else { return nil }
            let artwork = descriptor.numberOfItems >= 3 ? descriptor.atIndex(3) : nil
            let reply: PlayerArtworkReply.Artwork =
                switch player {
                case .spotify: .url(artwork?.stringValue)
                case .appleMusic: .data(artwork?.data)
                }
            return PlayerArtworkReply(
                name: name, album: descriptor.atIndex(2)?.stringValue, artwork: reply)
        }
        guard let reply else { return .notAvailable }

        guard info.isSameTrack(title: reply.name, album: reply.album) else {
            Log.debug(
                "\(player.displayName) artwork is for \"\(reply.name)\" (\(reply.album ?? "no album")), not \"\(info.title)\" (\(info.album ?? "no album"))",
                category: .scripts)
            return .otherTrack
        }

        switch reply.artwork {
        case .url(let urlString):
            guard let urlString, !urlString.isEmpty, let url = URL(string: urlString),
                let data = try? await URLSession.shared.data(from: url).0
            else {
                return .notAvailable
            }
            return .found(data)
        case .data(let data):
            guard let data, !data.isEmpty else { return .notAvailable }
            return .found(data)
        }
    }

    /// Returns `{name, album, artwork}`, or `{}` when nothing is loaded. Spotify's
    /// artwork is a URL (`""` when there is none); Music's is the image data, and the
    /// list is just `{name, album}` when the track has no artwork.
    private static func artworkScript(for player: ScriptablePlayer) -> String {
        switch player {
        case .spotify:
            """
            if application "Spotify" is running then
                tell application "Spotify"
                    if player state is not stopped then
                        set artURL to artwork url of current track
                        if artURL is missing value then set artURL to ""
                        return {name of current track, album of current track, artURL}
                    end if
                end tell
            end if
            return {}
            """
        case .appleMusic:
            """
            if application "Music" is running then
                tell application "Music"
                    if player state is not stopped then
                        set trackName to name of current track
                        set albumName to album of current track
                        try
                            return {trackName, albumName, data of artwork 1 of current track}
                        on error
                            return {trackName, albumName}
                        end try
                    end if
                end tell
            end if
            return {}
            """
        }
    }

    /// Fetches artwork from MediaRemote for the track `info` describes, for sources that
    /// can't be scripted (browsers, other apps). One `osascript` launch, only when the
    /// artwork is needed (a new track or a refresh), so the stream's lines stay small.
    func fetchMediaRemoteArtwork(for info: NowPlayingInfo) async -> ArtworkFetchResult {
        guard let output = await runOsascript(Self.mediaRemoteArtworkScript, language: .javaScript),
            let json = output.data(using: .utf8),
            let payload = try? JSONDecoder().decode(MediaRemoteArtworkPayload.self, from: json)
        else {
            return .notAvailable
        }
        if let error = payload.error {
            Log.debug("MediaRemote artwork query error: \(error)", category: .scripts)
            return .notAvailable
        }
        if payload.changed == true {
            Log.debug("MediaRemote track changed during the artwork query", category: .scripts)
            return .otherTrack
        }
        // No title: nothing is playing any more, so this isn't the requested track.
        guard let title = payload.title else { return .otherTrack }

        if let expected = info.sourceAppBundleID, let bundleID = payload.bundleID,
            bundleID != expected
        {
            Log.debug(
                "MediaRemote artwork is from \(bundleID), not \(expected)", category: .scripts)
            return .otherTrack
        }
        guard info.isSameTrack(title: title, album: payload.album) else {
            Log.debug(
                "MediaRemote artwork is for \"\(title)\" (\(payload.album ?? "no album")), not \"\(info.title)\" (\(info.album ?? "no album"))",
                category: .scripts)
            return .otherTrack
        }
        guard let base64 = payload.data, let data = Data(base64Encoded: base64), !data.isEmpty
        else {
            return .notAvailable
        }
        Log.debug(
            "MediaRemote artwork: \(ArtworkPixels.describe(ArtworkPixels.size(of: data))) (\(payload.source ?? "unknown source"))",
            category: .scripts)
        return .found(data)
    }

    /// The output of `mediaRemoteArtworkScript`.
    private struct MediaRemoteArtworkPayload: Decodable {
        let bundleID: String?
        let title: String?
        let album: String?
        /// Base64-encoded image data; missing when the item has no artwork.
        let data: String?
        /// Which request gave the artwork: `original`, `resized` or `cached`.
        let source: String?
        /// The now-playing item changed while the artwork was requested.
        let changed: Bool?
        let error: String?
    }

    /// Prints the now-playing item's artwork as base64, with the app, title and album of
    /// the item it belongs to, and which request gave it (`source`).
    ///
    /// The artwork comes from the app itself through the playback queue, at its own size
    /// (`original`), or at most 1024 px wide when it is larger (`resized`): the popover is
    /// at most 400 pt wide. Asking for any other width makes the app draw the image at that
    /// width, so a browser's 150 px thumbnail would come back upscaled and look sharper in
    /// pixels than it is. If that fails, MediaRemote's own copy is used (`cached`): it is
    /// at the size of whoever asked last, often a small system widget.
    private static let mediaRemoteArtworkScript = """
        ObjC.import('Foundation');

        function run() {
            $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework').load;
            const request = $.NSClassFromString('MRNowPlayingRequest');
            if (!request || request.isNil()) {
                return JSON.stringify({ error: 'MRNowPlayingRequest unavailable' });
            }

            const string = (v) => {
                if (!v || v.isNil()) return undefined;
                const s = ObjC.unwrap(v);
                return typeof s === 'string' ? s : undefined;
            };
            const currentItem = () => {
                const result = {};
                const playerPath = request.localNowPlayingPlayerPath;
                const client = playerPath && !playerPath.isNil() ? playerPath.client : null;
                if (client && !client.isNil()) {
                    result.bundleID = string(client.bundleIdentifier);
                }
                const item = request.localNowPlayingItem;
                const info = item && !item.isNil() ? item.nowPlayingInfo : null;
                if (info && !info.isNil()) {
                    const value = (key) => string(info.valueForKey('kMRMediaRemoteNowPlayingInfo' + key));
                    result.id = value('ContentItemIdentifier');
                    result.title = value('Title');
                    result.album = value('Album');
                }
                return result;
            };

            const before = currentItem();
            if (!before.title) {
                return JSON.stringify({ bundleID: before.bundleID });
            }

            // MediaRemote's requests take a completion block, and JXA only makes blocks for
            // methods it has type information for. So borrow one from NSPredicate: its
            // BOOL (^)(id, NSDictionary *) block receives a completion's two object arguments.
            // It is passed as a plain object (passing a JS function to a block parameter
            // directly crashes JXA).
            const mainQueue = $.NSOperationQueue.mainQueue.underlyingQueue;
            const makeCompletion = (state) => {
                const predicate = $.NSPredicate.predicateWithBlock((result, error) => {
                    state.result = result && !result.isNil() ? result : null;
                    state.finished = true;
                    return true;
                });
                const block = predicate.valueForKey('predicateBlock');
                return block && !block.isNil() ? block : null;
            };
            // The completions run on the main queue, which the run loop drains.
            const wait = (state, seconds) => {
                const deadline = $.NSDate.dateWithTimeIntervalSinceNow(seconds);
                while (!state.finished && $.NSDate.date.compare(deadline) < 0) {
                    $.NSRunLoop.mainRunLoop.runModeBeforeDate(
                        $.NSDefaultRunLoopMode, $.NSDate.dateWithTimeIntervalSinceNow(0.02));
                }
                return state.result;
            };
            const maxSide = 1024;
            const pixels = (artwork) => artwork ? Math.max(Number(artwork.width), Number(artwork.height)) : 0;
            if (!mainQueue || mainQueue.isNil()) {
                return JSON.stringify({ error: 'cannot build the artwork request' });
            }

            // 1. Ask the app for its artwork through the playback queue. A width of -1 asks for
            // the image at its own size (any other width makes the app draw it at that width,
            // upscaling a small thumbnail); a large image is then fetched again at a capped width.
            let artwork = null;
            let source;
            const liveArtwork = (width) => {
                const queueRequest = $.NSClassFromString('MRPlaybackQueueRequest');
                if (!queueRequest || queueRequest.isNil()) return null;
                const req = queueRequest.alloc.initWithRange($.NSMakeRange(0, 1));
                req.setArtworkWidth(width);
                req.setArtworkHeight(width);
                const state = {};
                const completion = makeCompletion(state);
                if (!completion) return null;
                $.MRMediaRemoteRequestNowPlayingPlaybackQueueForPlayer(
                    req, request.localNowPlayingPlayerPath, mainQueue, completion);
                const queue = wait(state, 1.5);
                const items = queue ? queue.contentItems : null;
                const item = items && !items.isNil() && items.count > 0 ? items.objectAtIndex(0) : null;
                // The queue's item must be the one whose info was read.
                if (!item || string(item.identifier) !== before.id) return null;
                const art = item.artwork;
                return art && !art.isNil() && pixels(art) > 0 ? art : null;
            };
            try {
                ObjC.bindFunction('MRMediaRemoteRequestNowPlayingPlaybackQueueForPlayer',
                    ['void', ['id', 'id', 'id', 'id']]);
                artwork = liveArtwork(-1);
                source = 'original';
                if (artwork && pixels(artwork) > maxSide) {
                    const smaller = liveArtwork(maxSide);
                    if (smaller && pixels(smaller) <= pixels(artwork)) {
                        artwork = smaller;
                        source = 'resized';
                    }
                }
            } catch (e) {
                artwork = null;
            }

            // 2. Fallback: the copy MediaRemote keeps of the last artwork it was asked for, at
            // whatever size that request (possibly a small system widget) used.
            if (!artwork) {
                const cached = {};
                const completion = makeCompletion(cached);
                if (!completion) {
                    return JSON.stringify({ error: 'cannot build the artwork request' });
                }
                request.alloc.init.performSelectorWithObjectWithObject(
                    'requestNowPlayingItemArtworkOnQueue:completion:', mainQueue, completion);
                artwork = wait(cached, 1.5);
                source = 'cached';
            }

            // Only return artwork if the item didn't change while it was requested.
            const after = currentItem();
            if (after.id !== before.id || after.title !== before.title
                || after.bundleID !== before.bundleID) {
                return JSON.stringify({ changed: true });
            }
            const result = { bundleID: before.bundleID, title: before.title, album: before.album };
            const data = artwork ? artwork.imageData : null;
            if (data && !data.isNil() && data.length > 0) {
                result.data = string(data.base64EncodedStringWithOptions(0));
                result.source = source;
            }
            return JSON.stringify(result);
        }
        """

    // MARK: - Private Helpers

    private enum OsascriptLanguage: String {
        case javaScript = "JavaScript"
    }

    /// How long a one-shot `osascript` may run before it is killed, so a hung MediaRemote
    /// query can't stall the poll loop.
    private static let osascriptTimeout: TimeInterval = 5

    /// Runs a script in a separate `osascript` process (required for MediaRemote access).
    /// - Returns: The trimmed output, or `nil` if the process failed or timed out.
    private func runOsascript(_ script: String, language: OsascriptLanguage) async -> String? {
        let timeout = Self.osascriptTimeout
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-l", language.rawValue, "-e", script]

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice

                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: nil)
                    return
                }

                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    if process.isRunning { process.terminate() }
                }

                // Read before waiting, so a large output can't fill the pipe and block.
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()

                guard process.terminationStatus == 0 else {
                    continuation.resume(returning: nil)
                    return
                }
                let output = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: output)
            }
        }
    }

    // MARK: - App Management

    /// Opens an app with the given bundle identifier.
    @MainActor
    func openApp(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            Log.warning("App not found: \(bundleID)", category: .scripts)
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error = error {
                Task { @MainActor in
                    Log.error(
                        "Failed to open app: \(error.localizedDescription)", category: .scripts)
                }
            }
        }
    }
}
