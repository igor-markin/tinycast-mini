import Combine
import SwiftUI

struct PermissionsSettingsView: View {
    @Environment(AppCore.self) private var core
    @Environment(MainAppLink.self) private var mainApp
    @State private var accessibilityTrusted = Permissions.isAccessibilityTrusted()
    @State private var fullDiskAccess = Permissions.hasFullDiskAccess()
    @State private var inputMonitoring = Permissions.hasInputMonitoring()
    @State private var postEvents = Permissions.canPostEvents()
    private let refreshTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.lg) {
                        HStack(spacing: Theme.Spacing.xs) {
                            Image(systemName: accessibilityStatus.symbol)
                                .accessibilityHidden(true)
                            Text(accessibilityStatus.title)
                        }
                        .foregroundStyle(accessibilityStatus.tint)
                        Button(accessibilityTrusted ? "Open…" : "Grant Access…") {
                            // Asking first puts Tinycast Mini on the list, so there is a switch to turn on.
                            if !Permissions.ensureAccessibility() {
                                Permissions.openAccessibilitySettings()
                            }
                            refresh()
                        }
                        .help("Opens Privacy & Security › Accessibility.")
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.lg) {
                        SettingsSymbolTile(
                            symbol: "accessibility.fill", tint: SettingsTab.permissions.tint, scale: .feature)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            SettingsRowTitle(.permissionsAccessibility, "Accessibility")
                            Text("Allows Tinycast Mini to work with the app you paste into.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                SettingsSectionHeader(.permissionsAccessibility)
            }

            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.lg) {
                        HStack(spacing: Theme.Spacing.xs) {
                            Image(systemName: protectionOverrideStatus.symbol)
                                .accessibilityHidden(true)
                            Text(protectionOverrideStatus.title)
                        }
                        .foregroundStyle(protectionOverrideStatus.tint)
                        if !postEvents {
                            Button("Grant Access…") {
                                // macOS 27.3 files posting keys here, apart from Accessibility; the
                                // request is the documented way in and shows the system's own prompt.
                                Permissions.ensurePostEvents()
                                refresh()
                            }
                            .help("Shows the macOS prompt for System & App Protection Override.")
                        }
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.lg) {
                        SettingsSymbolTile(symbol: "command", tint: .purple, scale: .feature)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            SettingsRowTitle(
                                .permissionsProtectionOverride, "System & App Protection Override")
                            Text(
                                "Allows sending ⌘V, so Enter pastes. macOS lists it as “Control your entire Mac”."
                            )
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                SettingsSectionHeader(.permissionsProtectionOverride)
            }

            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.lg) {
                        HStack(spacing: Theme.Spacing.xs) {
                            Image(systemName: inputMonitoringStatus.symbol)
                                .accessibilityHidden(true)
                            Text(inputMonitoringStatus.title)
                        }
                        .foregroundStyle(inputMonitoringStatus.tint)
                        Button(inputMonitoring ? "Open…" : "Grant Access…") {
                            // The request adds Tinycast Mini to the list; Settings opens when it is refused.
                            if !Permissions.requestInputMonitoring() {
                                Permissions.openInputMonitoringSettings()
                            }
                            refresh()
                        }
                        .help("Opens Privacy & Security › Input Monitoring.")
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.lg) {
                        SettingsSymbolTile(symbol: "keyboard.fill", tint: .indigo, scale: .feature)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            SettingsRowTitle(.permissionsInputMonitoring, "Input Monitoring")
                            Text("Allows pasting into browsers and the Hyper Key.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                SettingsSectionHeader(.permissionsInputMonitoring)
            }

            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.lg) {
                        HStack(spacing: Theme.Spacing.xs) {
                            Image(systemName: fullDiskAccessStatus.symbol)
                                .accessibilityHidden(true)
                            Text(fullDiskAccessStatus.title)
                        }
                        .foregroundStyle(fullDiskAccessStatus.tint)
                        Button(fullDiskAccess ? "Open…" : "Grant Access…") {
                            Permissions.openFullDiskAccessSettings()
                        }
                        .help("Opens Privacy & Security › Full Disk Access.")
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.lg) {
                        SettingsSymbolTile(symbol: "internaldrive.fill", tint: .gray, scale: .feature)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            SettingsRowTitle(.permissionsFullDiskAccess, "Full Disk Access")
                            Text("Allows File Search and finding protected app leftovers.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                SettingsSectionHeader(.permissionsFullDiskAccess)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.permissions)
        .onAppear(perform: refresh)
        .onReceive(refreshTimer) { _ in refresh() }
    }

    private var accessibilityStatus: (title: String, symbol: String, tint: Color) {
        grantStatus(accessibilityTrusted)
    }

    private var protectionOverrideStatus: (title: String, symbol: String, tint: Color) {
        grantStatus(postEvents)
    }

    private var inputMonitoringStatus: (title: String, symbol: String, tint: Color) {
        grantStatus(inputMonitoring)
    }

    private var fullDiskAccessStatus: (title: String, symbol: String, tint: Color) {
        grantStatus(fullDiskAccess)
    }

    private func grantStatus(_ granted: Bool) -> (title: String, symbol: String, tint: Color) {
        granted
            ? (String(localized: "Granted"), "checkmark.circle.fill", .green)
            : (String(localized: "Not granted"), "exclamationmark.triangle.fill", .orange)
    }

    private func refresh() {
        let trusted = Permissions.isAccessibilityTrusted()
        if trusted != accessibilityTrusted { accessibilityTrusted = trusted }
        let diskAccess = Permissions.hasFullDiskAccess()
        if diskAccess != fullDiskAccess {
            fullDiskAccess = diskAccess
            mainApp.send(.refreshFileAccess)
        }
        let monitoring = Permissions.hasInputMonitoring()
        if monitoring != inputMonitoring { inputMonitoring = monitoring }
        let posting = Permissions.canPostEvents()
        if posting != postEvents { postEvents = posting }
    }
}
