//
//  MediaRemoteStream.swift
//  MenuTune
//
//  Runs the long-lived MediaRemoteStream.js helper and turns its JSON lines into
//  NowPlayingInfo updates.
//

import Foundation

/// Streams system-wide Now Playing changes from a single long-running `osascript` process.
///
/// Compared with polling (one or two `osascript` launches per cycle, each loading
/// MediaRemote again), the helper stays alive, keeps the framework loaded, reacts to
/// MediaRemote's now-playing notifications and only writes when something changes. If the
/// helper keeps dying without producing output, the stream gives up and calls `onFailure`,
/// so the caller can fall back to polling. The helper exits as soon as its stdin pipe
/// closes, so it never outlives the app.
@MainActor
final class MediaRemoteStream {

    // MARK: - Callbacks

    /// Called for every state change; `nil` means nothing is playing.
    var onUpdate: (@MainActor (NowPlayingInfo?) -> Void)?

    /// Called once when the stream is unusable and has stopped retrying.
    var onFailure: (@MainActor () -> Void)?

    // MARK: - Properties

    private let scriptURL: URL
    /// How often the helper checks even without a MediaRemote notification, as a safety
    /// net. (It checks every second if notifications aren't available.)
    private let safetyCheckInterval: TimeInterval

    private var process: Process?
    /// The write end of the helper's stdin. Never written to: the helper exits when it is
    /// closed, which the kernel also does if this app crashes or is killed.
    private var helperInput: Pipe?
    private var readTask: Task<Void, Never>?
    private var restartTask: Task<Void, Never>?
    private var isStopped = true

    /// Whether the current helper produced at least one valid line.
    private var didReceiveOutput = false
    /// The helper reported that MediaRemote is unavailable; retrying won't help.
    private var isUnavailable = false
    /// Helper launches in a row that died without producing any output.
    private var consecutiveFailures = 0
    private let maxConsecutiveFailures = 3

    private let osascriptURL = URL(fileURLWithPath: "/usr/bin/osascript")

    // MARK: - Initialization

    /// Returns `nil` if the helper script is missing from the app bundle.
    init?(safetyCheckInterval: TimeInterval = 5) {
        guard let url = Bundle.main.url(forResource: "MediaRemoteStream", withExtension: "js")
        else {
            Log.warning("MediaRemoteStream.js not found in bundle", category: .services)
            return nil
        }
        self.scriptURL = url
        self.safetyCheckInterval = safetyCheckInterval
    }

    // MARK: - Start / Stop

    func start() {
        guard isStopped else { return }
        isStopped = false
        consecutiveFailures = 0
        isUnavailable = false
        launch()
    }

    func stop() {
        isStopped = true
        restartTask?.cancel()
        restartTask = nil
        readTask?.cancel()
        readTask = nil
        if let process, process.isRunning {
            process.terminate()
        }
        process = nil
        closeHelperInput()
    }

    private func closeHelperInput() {
        try? helperInput?.fileHandleForWriting.close()
        helperInput = nil
    }

    // MARK: - Process Management

    private func launch() {
        let process = Process()
        process.executableURL = osascriptURL
        process.arguments = ["-l", "JavaScript", scriptURL.path, String(safetyCheckInterval)]

        let pipe = Pipe()
        let input = Pipe()
        process.standardOutput = pipe
        process.standardInput = input
        process.standardError = FileHandle.nullDevice

        let processID = ObjectIdentifier(process)
        process.terminationHandler = { [weak self] finished in
            let status = finished.terminationStatus
            Task { @MainActor in
                self?.processDidExit(processID, status: status)
            }
        }

        didReceiveOutput = false
        do {
            try process.run()
        } catch {
            Log.error("Failed to launch MediaRemote stream: \(error)", category: .services)
            self.process = nil
            try? input.fileHandleForWriting.close()
            consecutiveFailures += 1
            scheduleRestartOrFail()
            return
        }

        self.process = process
        helperInput = input
        Log.info("MediaRemote stream started (pid \(process.processIdentifier))", category: .services)

        let handle = pipe.fileHandleForReading
        readTask = Task { [weak self] in
            do {
                for try await line in handle.bytes.lines {
                    guard let self, !Task.isCancelled else { return }
                    self.handleLine(line)
                }
            } catch {
                // Pipe closed or read error; termination is handled by processDidExit.
            }
        }
    }

    private func processDidExit(_ processID: ObjectIdentifier, status: Int32) {
        // Ignore exits of helpers we already replaced or stopped on purpose.
        guard !isStopped, let process, ObjectIdentifier(process) == processID else { return }

        Log.warning("MediaRemote stream exited with status \(status)", category: .services)
        self.process = nil
        closeHelperInput()
        readTask?.cancel()
        readTask = nil

        if didReceiveOutput {
            consecutiveFailures = 0
        } else {
            consecutiveFailures += 1
        }
        scheduleRestartOrFail()
    }

    private func scheduleRestartOrFail() {
        guard !isStopped else { return }

        if isUnavailable || consecutiveFailures >= maxConsecutiveFailures {
            Log.error("MediaRemote stream unavailable, giving up", category: .services)
            stop()
            onFailure?()
            return
        }

        // 1 s after a healthy run, then 2 s, 4 s… while it keeps failing.
        let delay = Duration.seconds(1 << min(consecutiveFailures, 4))
        restartTask?.cancel()
        restartTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled, !self.isStopped else { return }
            self.launch()
        }
    }

    // MARK: - Parsing

    private func handleLine(_ line: String) {
        guard let payload = MediaRemotePayload.decode(line) else {
            Log.debug("MediaRemote stream: unparseable line: \(line)", category: .services)
            return
        }

        if let error = payload.error {
            Log.error("MediaRemote stream error: \(error)", category: .services)
            isUnavailable = true
            return
        }

        didReceiveOutput = true
        consecutiveFailures = 0
        onUpdate?(payload.nowPlayingInfo)
    }
}

// MARK: - Payload

/// One MediaRemote snapshot as JSON, written by `MediaRemoteStream.js` (one per line) and
/// by the one-shot query of the polling fallback (`ScriptService.fetchMediaRemoteNowPlaying`).
nonisolated struct MediaRemotePayload: Decodable, Sendable {
    let bundleID: String?
    let title: String?
    let artist: String?
    let album: String?
    let duration: Double?
    let elapsed: Double?
    let timestamp: Double?
    let rate: Double?
    let error: String?

    /// Decodes one JSON snapshot; `nil` if `text` isn't one.
    static func decode(_ text: String) -> MediaRemotePayload? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(MediaRemotePayload.self, from: data)
    }

    /// What the snapshot says about the now-playing app.
    var snapshot: MediaRemoteSnapshot {
        if error != nil { return .unavailable }
        guard let bundleID, !bundleID.isEmpty else { return .nothingPlaying }
        return .app(bundleID: bundleID, info: nowPlayingInfo)
    }

    /// `nil` when nothing is playing (no title).
    var nowPlayingInfo: NowPlayingInfo? {
        guard let title, !title.isEmpty else { return nil }
        let rate = rate ?? 0
        return NowPlayingInfo(
            title: title,
            artist: artist ?? "",
            album: album.flatMap { $0.isEmpty ? nil : $0 },
            isPlaying: rate > 0,
            sourceAppBundleID: bundleID.flatMap { $0.isEmpty ? nil : $0 },
            totalTime: duration ?? 0,
            currentTime: elapsed ?? 0,
            positionTimestamp: timestamp.map(Date.init(timeIntervalSince1970:)),
            playbackRate: rate
        )
    }
}
