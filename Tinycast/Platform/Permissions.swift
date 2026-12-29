import AppKit
import CoreGraphics
import IOKit.hidsystem
// `@preconcurrency` downgrades AX diagnostics: the option key is a constant C global.
@preconcurrency import ApplicationServices

enum Permissions {
    /// What this macOS calls the Accessibility grant, renamed in 27.0 and again in 27.3.
    static let accessibilityName = accessibilityGrantName(on: ProcessInfo.processInfo.operatingSystemVersion)

    static func accessibilityGrantName(on version: OperatingSystemVersion) -> LocalizedStringResource {
        switch (version.majorVersion, version.minorVersion) {
        case (...26, _): "Accessibility"
        case (27, ...2): "Device Control and Data Access"
        default: "System & App Protection Override"
        }
    }

    static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    static func ensureAccessibility() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// macOS 27.3 shows this grant as System & App Protection Override (“Control your entire
    /// Mac”); its anchor kept the old name. The new Accessibility list is only for screen readers.
    @MainActor
    static func openAccessibilitySettings() {
        openPrivacySettings(anchor: "Privacy_Accessibility")
    }

    /// macOS 27.3 no longer routes the old `com.apple.preference.security` pane id to an anchor,
    /// so the Privacy & Security extension's own id goes first, the old one as a fallback.
    @MainActor
    private static func openPrivacySettings(anchor: String) {
        let panes = ["com.apple.settings.PrivacySecurity.extension", "com.apple.preference.security"]
        for pane in panes {
            guard let url = URL(string: "x-apple.systempreferences:\(pane)?\(anchor)") else { continue }
            if NSWorkspace.shared.open(url) { return }
        }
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
        openPrivacySettings(anchor: "Privacy_ListenEvent")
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

    /// macOS 27.3 dropped the deep link to Full Disk Access: this lands on Privacy & Security.
    @MainActor
    static func openFullDiskAccessSettings() {
        openPrivacySettings(anchor: "Privacy_AllFiles")
    }
}
