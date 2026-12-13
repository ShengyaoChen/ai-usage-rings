import AppKit
import ServiceManagement

/// Opening the app at login. macOS keeps this setting, so it always matches
/// System Settings > General > Login Items.
@MainActor
final class LoginItem: ObservableObject {
    static let shared = LoginItem()
    @Published private(set) var isOn = SMAppService.mainApp.status == .enabled

    /// Picks up changes made in System Settings.
    func reload() {
        let current = SMAppService.mainApp.status == .enabled
        if current != isOn { isOn = current }
    }

    func set(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {
            // Turned off earlier in System Settings is reported as an error too, and handled below.
            if service.status != .requiresApproval {
                show("Couldn't change the login setting", error.localizedDescription)
            }
        }
        if enabled, service.status == .requiresApproval {
            show("Allow AI Usage Rings in System Settings",
                 "It was turned off there before. Switch it on under Login Items.")
            SMAppService.openSystemSettingsLoginItems()
        }
        reload()
    }

    private func show(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
