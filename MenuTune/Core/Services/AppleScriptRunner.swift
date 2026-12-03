//
//  AppleScriptRunner.swift
//  MenuTune
//
//  Centralized AppleScript runner. No scripts stored here.
//

import Foundation

// MARK: - AppleScript Runner

/// Centralized runner for executing AppleScript.
/// Script sources live in ScriptService.swift.
///
/// NSAppleScript is not safe to use from several threads at once, so every
/// in-process script runs on one private serial queue: never on the main thread
/// (a hung player can block a script for seconds), one at a time, in FIFO order.
nonisolated enum AppleScriptRunner {
    private static let queue = DispatchQueue(
        label: "com.hieunt0220.MenuTune.AppleScriptRunner", qos: .userInitiated)

    // MARK: - NSAppleScript Runner

    /// Executes AppleScript and returns string result.
    /// Use for simple AppleScript (tell app "Music", "Spotify", etc).
    static func runAppleScript(_ script: String) async -> String? {
        await run(script) { $0.stringValue }
    }

    /// Executes AppleScript and converts its result with `transform`, e.g. to read several
    /// values from a list result. `transform` runs on the runner's queue.
    static func runAppleScript<T: Sendable>(
        _ script: String,
        transform: @escaping @Sendable (NSAppleEventDescriptor) -> T?
    ) async -> T? {
        await run(script, transform)
    }

    /// Fire-and-forget execution; still queued behind any script already submitted.
    static func enqueueAppleScript(_ script: String) {
        queue.async { _ = execute(script) }
    }

    // MARK: - Private

    private static func run<T: Sendable>(
        _ script: String,
        _ transform: @escaping @Sendable (NSAppleEventDescriptor) -> T?
    ) async -> T? {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: execute(script).flatMap(transform))
            }
        }
    }

    /// How long a script may wait on a player's reply. Scripts share one queue, so
    /// without this a hung player blocks everything behind it for the system
    /// default of 2 minutes, including commands to the other player.
    private static let timeoutSeconds = 5

    /// Must only be called on `queue`.
    /// Scripts are plain top-level statements (no `on run` handlers), so they can be
    /// wrapped in a timeout block as-is.
    private static func execute(_ script: String) -> NSAppleEventDescriptor? {
        dispatchPrecondition(condition: .onQueue(queue))
        let source = """
            with timeout of \(timeoutSeconds) seconds
            \(script)
            end timeout
            """
        var error: NSDictionary?
        guard let scriptObject = NSAppleScript(source: source) else { return nil }
        let output = scriptObject.executeAndReturnError(&error)
        if error != nil { return nil }
        return output
    }
}
