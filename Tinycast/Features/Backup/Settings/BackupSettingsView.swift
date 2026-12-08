import AppKit
import SwiftUI

struct BackupSettingsView: View {
    @Environment(AppCore.self) private var core
    @Environment(MainAppLink.self) private var mainApp
    @State private var exportSelection = BackupCategory.all
    @State private var importSelection: Set<BackupCategory> = []
    @State private var exporting = false
    @State private var importingBackup = false
    @State private var backupStatus: Status?
    @State private var backupFile: URL?
    @State private var preview: BackupPreview?
    @State private var preparingBackup: Task<Void, Never>?

    private enum Status {
        case success(String)
        case failure(String)
    }

    /// Turning it on may ask first, so the switch follows the setting rather than the click.
    private var settingsFileSync: Binding<Bool> {
        Binding(
            get: { core.settings.settingsFileEnabled },
            set: { enabled in
                Task {
                    guard let change = await BackupActions.settingsFileChange(enabling: enabled, core: core)
                    else { return }
                    mainApp.send(.setSettingsFile(change))
                }
            })
    }

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if exporting {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Export…") { runExport() }.disabled(exportSelection.isEmpty)
                    }
                } label: {
                    SettingsRowTitle(.backupExport, "Export Backup")
                    Text("The ticked items, as one .tinycast file.")
                }
                BackupCategorySelection(selection: $exportSelection)
                if let backupStatus { statusRow(backupStatus) }
            } header: {
                SettingsSectionHeader(.backupExport)
            }

            Section {
                LabeledContent {
                    Button("Choose…") { chooseBackupFile() }
                        .disabled(importingBackup || preparingBackup != nil)
                } label: {
                    SettingsRowTitle(.backupImport, "Backup File")
                    Text(backupFileSubtitle)
                }
                if let manifest = preview?.manifest {
                    BackupCategorySelection(
                        selection: $importSelection, available: available(in: manifest))
                    LabeledContent {
                        if importingBackup {
                            ProgressView().controlSize(.small)
                        } else {
                            Button("Import") { runBackupImport() }
                                .disabled(importSelection.isEmpty)
                        }
                    } label: {
                        Text("Import")
                    }
                }
            } header: {
                SettingsSectionHeader(.backupImport)
            }

            Section {
                Toggle(isOn: settingsFileSync) {
                    SettingsRowTitle(.backupSettingsFile, "Sync settings file")
                    Text(BackupActions.settingsFilePath)
                }
                if core.settings.settingsFileEnabled {
                    LabeledContent {
                        Button("Show in Finder", action: BackupActions.revealSettingsFile)
                    } label: {
                        Text("Settings changed here are written to the file, and edits to it apply here.")
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                SettingsSectionHeader(.backupSettingsFile)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.backup)
        .onDisappear {
            preparingBackup?.cancel()
            preparingBackup = nil
            if !importingBackup { discardPreview() }
        }
    }

    @ViewBuilder
    private func statusRow(_ status: Status) -> some View {
        switch status {
        case .success(let message):
            Label(message, systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failure(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }

    private var backupFileSubtitle: String {
        guard let name = backupFile?.lastPathComponent else {
            return String(localized: "A .tinycast file exported from Tinycast Mini.")
        }
        if preparingBackup != nil { return name }
        return preview == nil ? String(localized: "\(name) — couldn't be read") : name
    }

    private func available(in manifest: BackupManifest) -> [BackupCategory: Int] {
        Dictionary(
            uniqueKeysWithValues: BackupCategory.ordered(manifest.categories).map {
                ($0, manifest.count($0))
            })
    }

    private func runExport() {
        guard !exporting,
            let destination = BackupActions.chooseSaveLocation(
                named: "Tinycast Mini", type: .tinycastBackup)
        else { return }
        exporting = true
        backupStatus = nil
        let categories = exportSelection
        Task {
            defer { exporting = false }
            do {
                let message = try await mainApp.runBackup(.export(destination, categories))
                backupStatus = .success(message)
            } catch is CancellationError {
            } catch {
                backupStatus = .failure(error.localizedDescription)
            }
        }
    }

    private func chooseBackupFile() {
        guard let url = BackupActions.chooseBackupFile() else { return }
        discardPreview()
        backupFile = url
        backupStatus = nil
        preparingBackup = Task {
            defer { if !Task.isCancelled { preparingBackup = nil } }
            do {
                let prepared = try await mainApp.prepareBackup(at: url)
                preview = prepared
                importSelection = prepared.manifest.categories
            } catch is CancellationError {
            } catch {
                backupStatus = .failure(error.localizedDescription)
            }
        }
    }

    private func runBackupImport() {
        guard let preview, !importingBackup, !importSelection.isEmpty else { return }
        importingBackup = true
        let categories = importSelection
        Task {
            defer {
                discardPreview()
                backupFile = nil
                importingBackup = false
            }
            do {
                let message = try await mainApp.runBackup(.apply(preview.id, categories))
                backupStatus = .success(message)
            } catch is CancellationError {
            } catch {
                backupStatus = .failure(error.localizedDescription)
            }
        }
    }

    private func discardPreview() {
        if let preview { mainApp.send(.discardBackup(preview.id)) }
        preview = nil
    }
}
