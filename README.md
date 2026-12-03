# Menu Tune 🎵

![Platform](https://img.shields.io/badge/platform-macOS-lightgrey) ![License](https://img.shields.io/badge/license-MIT-blue)

**The minimal macOS menu bar app for Spotify, Apple Music, and whatever else is playing.**

Menu Tune resides in your menu bar, giving you instant access to track info and playback controls without switching windows.

---

## ✨ Features

- **Now Playing Info**: See artist and title at a glance.
- **Playback Control**: Play, pause, skip, and scrub tracks.
- **Seamless Integration**: Works out-of-the-box with Spotify and Apple Music.
- **Everything Else, Too**: Music and video playing in a browser (e.g. YouTube Music) or other apps shows up in the menu bar as well. These sources are display-only: playback controls are available for Spotify and Apple Music only.
- **Customizable**:
  - Toggle between compact and detailed views.
  - Launch automatically at login.

---
## 📸 Screenshots

| Spotify Demo | YouTube Music Demo |
| :---: | :---: |
| <video src="https://github.com/user-attachments/assets/5bc08403-9875-47f0-9f3b-6857fefbca0f" autoplay muted loop playsinline title="Spotify Demo" style="max-height: 400px; width: 100%;"></video> | <video src="https://github.com/user-attachments/assets/f04c7abe-cef5-4e0e-9364-85a41e4ca8cb" autoplay muted loop playsinline title="YouTube Music Demo" style="max-height: 400px; width: 100%;"></video> |

---

## 🚀 Installation

Download the latest version from the [Releases](https://github.com/monarchzz/menu-tune/releases) page, open the DMG, and drag **Menu Tune** into your Applications folder.

Menu Tune requires macOS 15 or later.

### "Menu Tune can't be opened" / "Apple could not verify…"

Release builds are not signed with a Developer ID or notarized by Apple, so Gatekeeper blocks the first launch. To open it anyway, either:

- Try to open **Menu Tune** once, then go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**. (The old right-click → **Open** trick no longer bypasses Gatekeeper on macOS 15 and later.)
- Or remove the quarantine attribute in Terminal:

  ```sh
  xattr -cr "/Applications/Menu Tune.app"
  ```

### Automation permission

Menu Tune talks to Spotify and Apple Music via AppleScript (for track info and playback controls), so the first time it talks to each player macOS asks:

> "Menu Tune" wants access to control "Spotify".

Click **OK**. If you clicked **Don't Allow** (or track info never shows up), re-enable it in **System Settings → Privacy & Security → Automation → Menu Tune**, turning on the players you use. Because unsigned builds have a new code signature with every release, macOS may ask again after an update.

---

## 🤝 Contributing

Contributions are welcome! Please feel free to submit a Pull Request.

Building requires Xcode 26 or later.

### Release signing (optional)

The [release workflow](.github/workflows/release.yml) builds an unsigned DMG by default. If the following repository secrets are set, it also signs the app with a Developer ID (hardened runtime), signs the DMG, and notarizes and staples it:

| Secret | Purpose |
| --- | --- |
| `MACOS_CERTIFICATE` | Base64-encoded `.p12` export of a **Developer ID Application** certificate and its private key (`base64 -i cert.p12 \| pbcopy`). |
| `MACOS_CERTIFICATE_PWD` | Password of that `.p12` file. |
| `APPLE_ID` | Apple ID email used for notarization. |
| `APPLE_TEAM_ID` | Your 10-character Apple Developer Team ID. |
| `APPLE_APP_PASSWORD` | An [app-specific password](https://support.apple.com/102654) for that Apple ID. |

With only the two certificate secrets, the build is signed but not notarized. Without them, the workflow behaves as before.

---

## 🙏 Acknowledgements

Inspired by [SpotMenu](https://github.com/kmikiy/SpotMenu).
