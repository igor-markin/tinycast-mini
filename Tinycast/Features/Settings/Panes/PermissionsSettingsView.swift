import Combine
import SwiftUI

struct PermissionsSettingsView: View {
    @Environment(AppCore.self) private var core
    @Environment(MainAppLink.self) private var mainApp
    @State private var accessibilityTrusted = Permissions.isAccessibilityTrusted()
    @State private var fullDiskAccess = Permissions.hasFullDiskAccess()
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
                            let trusted = Permissions.ensureAccessibility()
                            let posting = Permissions.ensurePostEvents()
                            if accessibilityTrusted || !(trusted && posting) {
                                Permissions.openAccessibilitySettings()
                            }
                            refresh()
                        }
                        .help("Opens Privacy & Security › \(Permissions.accessibilityName.resolved()).")
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.lg) {
                        SettingsSymbolTile(
                            symbol: "accessibility.fill", tint: SettingsTab.permissions.tint, scale: .feature)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            SettingsRowTitle(.permissionsAccessibility, Permissions.accessibilityName)
                            Text("Allows pasting, the Hyper Key and shortcuts made only of modifier keys.")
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
                            Image(systemName: fullDiskAccessStatus.symbol)
                                .accessibilityHidden(true)
                            Text(fullDiskAccessStatus.title)
                        }
                        .foregroundStyle(fullDiskAccessStatus.tint)
                        Button(fullDiskAccess ? "Open…" : "Grant Access…") {
                            Permissions.openFullDiskAccessSettings()
                        }
                        .help("Opens Privacy & Security; choose Full Disk Access there. macOS 27.3 has no direct link to it.")
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.lg) {
                        SettingsSymbolTile(symbol: "internaldrive.fill", tint: .gray, scale: .feature)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            SettingsRowTitle(.permissionsFullDiskAccess, "Full Disk Access")
                            Text("Allows File Search to read protected folders.")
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
    }
}
