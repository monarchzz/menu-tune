//
//  MenuTuneApp.swift
//  Menu Tune
//
//  A menu bar utility that displays "Now Playing" metadata.
//

import SwiftUI

@main
struct MenuTuneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // A menu bar app has no main window. A `WindowGroup` here would let Cmd+N or a
        // Dock click (when the Dock icon is shown) open empty windows, so only declare
        // a placeholder Settings scene and route "Settings…" to our own window instead.
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    appDelegate.preferencesAction()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
