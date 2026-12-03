//
//  AppDelegate.swift
//  MenuTune
//
//  Application delegate for menu bar app lifecycle.
//

import AppKit
import Combine

/// Main application delegate that manages the menu bar app lifecycle.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    // MARK: - Properties

    private var statusItem: NSStatusItem!
    private var popoverManager: PopoverManager!
    private var preferencesWindowController: PreferencesWindowController!
    private var globalEventMonitor: Any?
    private var screenChangeObserver: NSObjectProtocol?

    private let playbackModel = PlaybackModel()
    private let statusModel = StatusItemModel()
    private let preferences = PreferencesModel()

    private var cancellables = Set<AnyCancellable>()

    // MARK: - NSApplicationDelegate

    /// The app also hosts the unit tests (`MenuTuneTests`). It must not start then: the
    /// tests never run scripts or touch the players.
    private static var isHostingTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !Self.isHostingTests else {
            Log.info("Hosting tests; not starting Menu Tune", category: .app)
            return
        }
        Log.info("Menu Tune starting up...", category: .app)

        setupStatusItem()
        setupPopover()
        preferencesWindowController = PreferencesWindowController(preferences: preferences)
        setupObservers()
        // Clicks outside the app dismiss the popover.
        setupGlobalEventMonitor()
        syncAppBehavior()

        NowPlayingService.shared.start()

        Log.info("Menu Tune initialized successfully", category: .app)
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard !Self.isHostingTests else { return }
        Log.info("Menu Tune shutting down...", category: .app)

        NowPlayingService.shared.stop()

        // Remove event monitor
        if let monitor = globalEventMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let observer = screenChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Clicking the Dock icon (shown when "Hide Dock Icon" is off) opens Preferences,
    /// since the app has no main window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
        -> Bool
    {
        guard !Self.isHostingTests else { return true }
        // Not just `!flag`: the popover panel counts as a visible window, and the Dock
        // click that dismissed it may not have finished fading it out yet.
        if preferencesWindowController.window?.isVisible != true {
            preferencesAction()
        }
        return true
    }

    // MARK: - Setup Methods

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        StatusItemConfigurator.configure(
            statusItem,
            statusModel: statusModel,
            preferences: preferences,
            action: #selector(statusItemClicked(_:)),
            target: self
        )
    }

    private func setupPopover() {
        let playbackView = PlaybackView(
            model: playbackModel,
            preferences: preferences,
            onOpenPreferences: { [weak self] in
                self?.preferencesAction()
            },
            onResize: { [weak self] (size: CGSize) in
                self?.popoverManager.resize(to: size)
            }
        )
        popoverManager = PopoverManager(contentView: playbackView)
    }

    private func setupObservers() {
        preferences.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                // objectWillChange fires before @AppStorage stores the new value
                DispatchQueue.main.async {
                    self?.syncAppBehavior()
                }
            }
            .store(in: &cancellables)

        // The status item sizes itself from StatusItemView's width. Re-lay it out only
        // when displays change (resolution, menu bar on another screen, etc.).
        screenChangeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshStatusItem()
            }
        }
    }

    private func setupGlobalEventMonitor() {
        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [
            .leftMouseDown, .rightMouseDown,
        ]) { [weak self] _ in
            self?.popoverManager.dismiss()
        }
    }

    private func syncAppBehavior() {
        // LSUIElement (Info.plist) starts the app as `.accessory`, without a Dock icon;
        // `.regular` shows one.
        let shouldHide = preferences.hideDockIcon
        let currentPolicy = NSApp.activationPolicy()

        if shouldHide && currentPolicy == .regular {
            NSApp.setActivationPolicy(.accessory)
        } else if !shouldHide && currentPolicy == .accessory {
            NSApp.setActivationPolicy(.regular)
        }
    }

    // MARK: - Status Bar Actions

    @objc private func statusItemClicked(_ sender: Any?) {
        guard let event = NSApp.currentEvent else { return }

        if event.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        if popoverManager.isVisible {
            popoverManager.dismiss()
        } else {
            popoverManager.show(relativeTo: statusItem.button)
            Task { @MainActor in
                await NowPlayingService.shared.refresh()
            }
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()

        menu.addItem(
            NSMenuItem(title: "Refresh", action: #selector(refreshAction), keyEquivalent: "r"))
        menu.addItem(
            NSMenuItem(
                title: "Preferences", action: #selector(preferencesAction), keyEquivalent: ","))
        menu.addItem(
            NSMenuItem(
                title: "Check for Updates", action: #selector(checkForUpdatesAction),
                keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(
            NSMenuItem(title: "Quit Menu Tune", action: #selector(quitAction), keyEquivalent: "q"))

        // Show menu
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil  // Remove menu after showing
    }

    // MARK: - Menu Actions

    @objc private func refreshAction() {
        Log.debug("Manual refresh requested", category: .app)
        Task { @MainActor in
            await NowPlayingService.shared.refresh(forceArtwork: true)
        }
    }

    /// Opens the preferences window. Also used by the app menu's "Settings…" command.
    @objc func preferencesAction() {
        Log.debug("Opening preferences", category: .app)
        popoverManager.dismiss()
        preferencesWindowController.showWindow(nil)
    }

    @objc private func checkForUpdatesAction() {
        Log.debug("Checking for updates", category: .app)
        popoverManager.dismiss()
        if let url = URL(string: "https://github.com/monarchzz/menu-tune/releases") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    // MARK: - Private Methods

    private func refreshStatusItem() {
        StatusItemConfigurator.refreshLayout(statusItem)
    }
}
