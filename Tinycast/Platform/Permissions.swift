import AppKit
import CoreGraphics
import IOKit.hidsystem
// `@preconcurrency` downgrades AX diagnostics: the option key is a constant C global.
@preconcurrency import ApplicationServices

enum Permissions {
    static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func ensureAccessibility() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    @MainActor
    static func openAccessibilitySettings() {
        guard
            let url = URL(
                string:
                    "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        else { return }
        NSWorkspace.shared.open(url)
    }

    /// Implied by the Accessibility grant, unless Tinycast is switched off under Input Monitoring.
    static func hasInputMonitoring() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    /// Asks macOS for Input Monitoring once: the first call shows the system prompt and adds
    /// Tinycast Mini to the list in Privacy & Security; later calls only report the answer.
    @discardableResult
    static func requestInputMonitoring() -> Bool {
        CGPreflightListenEventAccess() || CGRequestListenEventAccess()
    }

    @MainActor
    static func openInputMonitoringSettings() {
        guard
            let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
        else { return }
        NSWorkspace.shared.open(url)
    }

    /// Posting a synthetic key such as ⌘V is its own grant: macOS 27.3 files it under
    /// System & App Protection Override (“Control your entire Mac”), not under Accessibility.
    static func canPostEvents() -> Bool {
        CGPreflightPostEventAccess()
    }

    /// The documented way in for posting keys: preflight first, and ask only when it says no,
    /// so a granted app never sees a prompt and a denied one is not asked on every paste.
    @discardableResult
    static func ensurePostEvents() -> Bool {
        CGPreflightPostEventAccess() || CGRequestPostEventAccess()
    }

    /// Full Disk Access has no prompt and no API; opening a file it guards is the only probe.
    static func hasFullDiskAccess() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let guarded = [
            home + "/Library/Application Support/com.apple.TCC/TCC.db",
            // macOS 27 has no per-user TCC.db, so only the system one can answer there.
            "/Library/Application Support/com.apple.TCC/TCC.db"
        ]
        return guarded.contains { path in
            let descriptor = open(path, O_RDONLY | O_CLOEXEC)
            guard descriptor >= 0 else { return false }
            close(descriptor)
            return true
        }
    }

    @MainActor
    static func openFullDiskAccessSettings() {
        guard
            let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
        else { return }
        NSWorkspace.shared.open(url)
    }
}
