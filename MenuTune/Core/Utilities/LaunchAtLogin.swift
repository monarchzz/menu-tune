//
//  LaunchAtLogin.swift
//  MenuTune
//
//  Helper for managing Launch at Login via SMAppService.
//

import ServiceManagement

enum LaunchAtLogin {
    /// The real login item state. This, not a stored preference, is the source of truth:
    /// registration can fail, and the user can turn the item off in System Settings.
    static var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    /// Whether the app is registered as a login item, including when the registration
    /// still waits for the user's approval in System Settings.
    static var isRegistered: Bool {
        status == .enabled || status == .requiresApproval
    }

    /// Registers or unregisters the app as a login item.
    /// - Throws: The `SMAppService` error if the change fails.
    static func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            if !isRegistered {
                try service.register()
            }
        } else if isRegistered {
            try service.unregister()
        }
    }

    /// Opens System Settings › General › Login Items.
    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
