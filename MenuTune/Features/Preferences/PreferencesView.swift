//
//  PreferencesView.swift
//  MenuTune
//
//  SwiftUI view for the preferences/settings window.
//

import SwiftUI

// MARK: - Preferences Tab Enum

enum PreferencesTab: String, CaseIterable, Identifiable {
    case menuBar = "Menu Bar"
    case appearance = "Appearance"
    case general = "General"
    case about = "About"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .menuBar: return "rectangle.topthird.inset.filled"
        case .appearance: return "paintpalette"
        case .general: return "gear"
        case .about: return "info.circle"
        }
    }
}

// MARK: - Preferences View

/// Settings window content for MenuTune preferences.
struct PreferencesView: View {

    @ObservedObject var preferences: PreferencesModel
    @State private var selectedTab: PreferencesTab = .menuBar

    // MARK: - Body

    var body: some View {
        NavigationSplitView {
            List(PreferencesTab.allCases, selection: $selectedTab) { tab in
                Label(tab.rawValue, systemImage: tab.icon)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 200)
        } detail: {
            Group {
                switch selectedTab {
                case .menuBar:
                    menuBarTab
                case .appearance:
                    appearanceTab
                case .general:
                    generalTab
                case .about:
                    aboutTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 600, height: 450)
    }

    // MARK: - Tabs

    private var menuBarTab: some View {
        Form {
            Section("Visibility") {
                Toggle("Show artist", isOn: $preferences.showArtist)
                Toggle("Show title", isOn: $preferences.showTitle)
                Toggle("Show player icon", isOn: $preferences.showAppIcon)
                Toggle("Show music note when playing", isOn: $preferences.showMusicIcon)
            }

            Section("When Paused") {
                Toggle("Hide artist when paused", isOn: $preferences.hideArtistWhenPaused)
                Toggle("Hide title when paused", isOn: $preferences.hideTitleWhenPaused)
            }

            Section("Layout") {
                Toggle("Compact View", isOn: $preferences.compactView)

                if preferences.compactView {
                    fontWeightPicker("Font Weight (Top)", selection: $preferences.fontWeightCompactTop)
                    fontWeightPicker(
                        "Font Weight (Bottom)", selection: $preferences.fontWeightCompactBottom)
                } else {
                    fontWeightPicker("Font Weight", selection: $preferences.fontWeightNormal)

                    Picker("Separator", selection: $preferences.customSeparator) {
                        ForEach(SeparatorOption.options(including: preferences.customSeparator)) {
                            option in
                            Text(option.label).tag(option.value)
                        }
                    }
                }

                VStack(alignment: .leading) {
                    Text("Max Width: \(Int(preferences.maxStatusItemWidth))px")
                    Slider(value: $preferences.maxStatusItemWidth, in: 50...500, step: 50)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func fontWeightPicker(
        _ title: LocalizedStringKey, selection: Binding<MenuBarFontWeight>
    ) -> some View {
        Picker(title, selection: selection) {
            ForEach(MenuBarFontWeight.allCases) { weight in
                Text(weight.rawValue.capitalized).tag(weight)
            }
        }
    }

    private var appearanceTab: some View {
        Form {
            Section("Player Window") {
                VStack(alignment: .leading) {
                    Text("Blur Intensity")
                    Slider(value: $preferences.blurIntensity, in: 0...1)
                }

                // No opacity in the picker: "Tint Opacity" below sets it, and the two
                // would multiply. (A color stored with alpha by an older version keeps
                // it until another color is picked.)
                ColorPicker(
                    "Tint Color",
                    selection: Binding(
                        get: { preferences.hoverTintColor },
                        set: { color in
                            // Keep the current tint if the color can't be expressed in sRGB.
                            if let hex = color.toHex() {
                                preferences.hoverTintColorHex = hex
                            }
                        }
                    ),
                    supportsOpacity: false)

                VStack(alignment: .leading) {
                    Text("Tint Opacity")
                    Slider(value: $preferences.hoverTintOpacity, in: 0...1)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var generalTab: some View {
        Form {
            Section("Startup") {
                Toggle(
                    "Launch at Login",
                    isOn: Binding(
                        get: { preferences.launchAtLogin },
                        set: { preferences.setLaunchAtLogin($0) }
                    ))

                if preferences.launchAtLoginNeedsApproval {
                    HStack {
                        Text("Allow Menu Tune in Login Items to finish turning this on.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Login Items…") {
                            LaunchAtLogin.openSystemSettings()
                        }
                    }
                }

                if let error = preferences.launchAtLoginError {
                    Text("Couldn't change Launch at Login: \(error)")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Dock") {
                Toggle("Hide Dock Icon", isOn: $preferences.hideDockIcon)
            }
        }
        .formStyle(.grouped)
        .onAppear { preferences.refreshLaunchAtLoginStatus() }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            preferences.refreshLaunchAtLoginStatus()
        }
    }

    private var aboutTab: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 24) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 80, height: 80)
                    .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 4)

                VStack(spacing: 8) {
                    Text("Menu Tune")
                        .font(.system(size: 28, weight: .bold))

                    Text(appVersion)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Text("Show Now Playing music in your menu bar.")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }

            Spacer()

            Text("© 2026 Menu Tune")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Computed Properties

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

// MARK: - Preview

#Preview {
    PreferencesView(preferences: PreferencesModel())
}
