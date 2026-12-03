# Known Issues & Improvement Backlog

Open findings from the code review of 2026-11-29. Every item below was re-checked against
the code on 2026-11-30 (`main`, commit `70c870d`). Numbers (#N) match
the original review; unnumbered items were found later.

**Already fixed**
- #1–#5: stale state when playback stops, seek spamming, missing controls without artwork,
  stale fetches overwriting newer state, the empty `WindowGroup`.
- #6: per-cycle `osascript` polling, replaced by a long-lived MediaRemote stream that is
  now event-driven (`MRMediaRemoteRegisterForNowPlayingNotifications` from JXA, 5 s
  safety check). Helper CPU: ~0.03 s per 30 s (was ~0.11 s with 1 s checks, ~2.5 s with
  the original polling).
- #8: concurrent `NSAppleScript` execution (now one serial queue in `AppleScriptRunner`).
- A hung player blocking every AppleScript (scripts now time out after 5 s).
- #9: the status item layout timer.
- Reconcile reverting slow Next / Previous (now waits 5 s for track changes, 2 s otherwise).
- Artwork re-fetched on every popover open (now only when missing or older than 10 min;
  the "Refresh" menu item still forces it).
- Spotify artwork belonging to the previous track (track name is checked in the same
  script as the artwork URL, with one retry).
- #7: hard dependency on MediaRemote. When it fails or reports nothing, Spotify and Apple
  Music are asked directly (only if already running). Side effect: a paused Spotify / Music
  track is now shown even when MediaRemote reports nothing.
- #6 polling-fallback leftovers: one `osascript` per poll (JXA, same JSON as the stream),
  MediaRemote timestamp + rate kept for generic sources, backoff while paused (5 s) / idle
  (10 s), and refresh on `com.spotify.client.PlaybackStateChanged` /
  `com.apple.Music.playerInfo` / player quit (`PlayerActivityObserver`).
- Apple Music artwork is now checked against the track, like Spotify's; both now match by
  title **and** album (case/whitespace-insensitive).
- Artwork for browsers and other apps, from MediaRemote
  (`ScriptService.fetchMediaRemoteArtwork`).
- UI polish: popover re-centering / clamping / 400 pt width cap, auto-hidden menu bar
  placement, Esc to dismiss, tint color (one default, sRGB conversion, strict hex
  parsing), Launch at Login (real `SMAppService` status, errors shown, approval note),
  Dock click opens Preferences, deprecated / no-op APIs, and a show-during-fade-out race.
- #10: status item truncation (binary search, computed once per render).
- The open popover is re-centered when the status item moves (`NSWindow.didMoveNotification`
  of the status item window), and truncation measures with the exact drawing font
  (`NSFont.menuBarText(weight:)`; it used to measure regular weight).
- Build & distribution: the Info.plist Copy Bundle Resources warning, duplicated
  deployment target / Info.plist values (copyright was missing from the built app), the
  CI Xcode selection (pinned to 26.6 on `macos-26`), and the README (browser playback,
  Automation permission, Gatekeeper workaround, signing secrets).
- #11: the Apple Music artwork NSImage → TIFF round-trip (now raw `Data`).
- The popover size jump on Next / Previous.
- Dead code and the unused `appstore.png` / `playstore.png`.
- The orphaned stream helper: it now exits on stdin EOF, within ~10–30 ms of the app
  quitting, crashing or being killed. The old `getppid` check, kept as a backup, never
  worked: `$.exit` was undefined (`stdlib` wasn't imported), so the helper only died
  from an uncaught `TypeError`.
- Code health: one `PlaybackAction`; `ScriptablePlayer` is the single source of the
  players' bundle IDs, AppleScript names and notifications; one shared info fetcher,
  artwork fetcher and command script for Spotify and Music; `NowPlayingService.perform`
  sends the command (the controller classes are gone); redundant `@unchecked Sendable` /
  `@preconcurrency` removed.
- Tests: `MenuTuneTests` (Swift Testing, 113 tests / 160 cases,
  `xcodebuild test -scheme MenuTune`) covers MediaRemote JSON decoding, AppleScript output
  parsing (decimal commas, missing fields), command scripts, `isSameTrack`,
  `PlaybackPosition`, hex colors, popover frames, truncation, the status item layout,
  separator options, `PlayerType` mapping, the optimistic states, stream update handling,
  artwork pixel sizes, the artwork layout and `NowPlayingService` itself. The app skips
  startup when it only hosts the tests.
- `NowPlayingService` token ordering, reconcile timing and hold / settle are tested
  (22 cases) through injected fakes: `NowPlayingService.Dependencies` (commands, polls,
  player queries, artwork, the stream, player notifications; `.live` in production) and
  `Timing` (every delay, same defaults as before).
- The two-space separator showed as a blank picker row (every option now has a label;
  stored values unchanged, a value set outside the picker shows as "Custom").
- Max Width: the status item could exceed it, by the icon, music note and padding (~44 pt)
  in the normal view, and without any truncation in compact view (`.frame(maxWidth:)`
  under `.fixedSize()`). The text is now truncated to the width left after the other parts
  (`StatusItemLayout`), in both views, and the item's length is capped at Max Width.
  Max Width now means the whole item, so text truncates a little earlier than before.
- The optimistic Next / Previous state kept the old album (`copy(album: nil)` means
  "unchanged" for a `String??`).
- Play / pause button flipping: while a play/pause or seek waits for the stream, an update
  for the same track that contradicts it is held (the reconcile still shows the truth at
  its deadline), and a play/pause-only flip of the shown track waits 300 ms, so one-snapshot
  blips never redraw (`NowPlayingService.handling`, 13 tests).
- Settings: removed Polling Interval (no effect while streaming; the fallback polls every
  2 s while playing) and the tint picker's own opacity (it multiplied with Tint Opacity).
- Cleanup: unused code, a typed `PlayerIcon` shared by the status item and popover, one
  font weight picker, unneeded imports, `AppleScriptRunner` moved to `Core/Services`,
  stale comments, noisy debug logs.
- Blurry browser artwork. `requestNowPlayingItemArtwork` returns MediaRemote's copy of
  the last artwork anyone asked for, at that request's size (a Facebook video in Chrome
  came back 150×83 px; Spotify 600×600 instead of 640×640). The artwork is now asked of
  the app through `MRMediaRemoteRequestNowPlayingPlaybackQueueForPlayer` with an
  `artworkWidth` of -1, which gives the app's own image (capped at 1024 px), with the old
  request as the fallback. A real width makes Chrome *draw* its image at that width, so a
  150 px thumbnail would come back as a 1024 px upscale. When the source really is a
  thumbnail, the popover draws it inset at up to 2× its pixel size over a blurred copy
  of itself instead of stretching it (`ArtworkLayout`). The pixel size is logged.

Priority legend: 🟠 performance / reliability · 🟡 minor UI/behavior ·
⚙️ build & distribution

---

## 🟠 Performance & reliability

### Browser artwork relies on a JXA workaround *(new, fragile by design)*
`requestNowPlayingItemArtworkOnQueue:completion:` needs a block, which JXA can't build for
a private selector. `ScriptService.mediaRemoteArtworkScript` borrows the block of an
`NSPredicate` and passes it via `performSelector:withObject:withObject:` (or as an `id`
argument to `MRMediaRemoteRequestNowPlayingPlaybackQueueForPlayer`, bound with
`ObjC.bindFunction`). It runs in a one-shot `osascript`, so a failure only costs the
artwork, but a macOS update may break it. The meaning of `artworkWidth = -1` ("the app's
own size") was found by experiment, not documentation.

### Untested paths *(can't be triggered by hand)*
Everything else on the manual-check list was checked by hand on 2026-11-30 and
2026-12-03 (Spotify commands and notifications, Apple Music, the status item and Max
Width in both views, the separator picker, the popover, Preferences, Launch at Login,
browser artwork from YouTube and YouTube Music). These two still haven't run live:
- Artwork larger than 1024 px (the `resized` path was only forced with a lower cap).
- Polling mode (intervals, position extrapolation from MediaRemote timestamps, browser
  sources); it only runs when the stream fails.

---

## 🟡 Minor UI / behavior

- **Browser artwork is small (Chrome's limit):** Chrome hands macOS a small copy of the
  page's artwork. YouTube, YouTube Music and Facebook videos in Chrome all came back as
  the app's own image at 150×83 px, so the popover draws them inset over a blurred copy.
  Right after a track change Chrome may report a generic 224×224 image (same bytes for
  different videos) for about a second before the real one. A
  sharper image would need the page URL (AppleScript to the browser, which means another
  Automation prompt, plus a download of the site's thumbnail). Not done.
- **Browser sources that really flip:** a Chrome page (a Facebook feed video) reported
  play / pause alternating every ~0.65 s. That outlasts the 300 ms settle and is shown
  as reported; hiding it would delay every real pause by ~1 s.
- **Leftover defaults (won't fix):** the old `launchAtLogin` and `pollIntervalSeconds`
  keys may remain in users' defaults; they are no longer read. Harmless.

---

## ⚙️ Build & distribution

- **Release DMG is still unsigned until secrets are added.** `release.yml` now signs
  (Developer ID, hardened runtime, `MenuTune/MenuTune.entitlements`) and notarizes only
  when the secrets listed in the README (`MACOS_CERTIFICATE`, `MACOS_CERTIFICATE_PWD`,
  `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD`) exist. That path has never run.
  Add the secrets and do a test release; until then users need the Gatekeeper
  workaround and may get the Automation prompt again after each update.
- **CI on Xcode 26.6 is unverified locally:** only Xcode 27.2 is installed here. The
  first tagged build on `macos-26` confirms it.
