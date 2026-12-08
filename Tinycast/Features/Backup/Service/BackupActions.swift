import AppKit
import UniformTypeIdentifiers

extension UTType {
    /// Not per-channel: a UTI names an interchange format, so Dev must read stable's exports.
    static let tinycastBackup = UTType(exportedAs: "com.tinycast.backup")
}

@MainActor
enum BackupActions {
    // MARK: - File panels (dialogs come from `AppCore`)

    /// The shared save panel; an accessory app must activate first or it opens behind.
    static func chooseSaveLocation(named base: String, type: UTType = .json) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        let ext = type.preferredFilenameExtension ?? "json"
        panel.nameFieldStringValue = "\(base)-\(dateStamp()).\(ext)"
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    static func chooseBackupFile() -> URL? { chooseFile(ofType: .tinycastBackup) }

    private static func chooseFile(ofType type: UTType) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [type]
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    // MARK: - Backups

    /// Composes off-main, then seals — a clipboard history runs to gigabytes.
    static func exportBackup(
        core: AppCore, categories: Set<BackupCategory>, to destination: URL
    ) async throws -> BackupComposer.Result {
        let plan = BackupComposer.plan(categories, from: core)
        return try await Task.detached(priority: .userInitiated) {
            let staging = try BackupStaging()
            defer { staging.discard() }
            let result = try BackupComposer.write(plan, into: staging.bundle)
            try BackupArchive.seal(directory: staging.root, into: destination)
            return result
        }.value
    }

    static func openBackup(at file: URL, id: UUID = UUID()) async throws -> (BackupStaging, BackupPreview) {
        try await Task.detached(priority: .userInitiated) {
            let staging = try BackupStaging()
            do {
                try BackupArchive.open(file: file, into: staging.root)
                let bundle = staging.bundle
                let manifest = try bundle.readManifest()
                let configuration =
                    manifest.categories.contains(.configuration)
                    ? SettingsBackup.read(.configuration, from: bundle) : nil
                let preview = BackupPreview(
                    id: id, manifest: manifest,
                    globalShortcuts: configuration?.hotkeys?.count ?? 0)
                return (staging, preview)
            } catch {
                staging.discard()
                throw error
            }
        }.value
    }

    static func runExportCommand(core: AppCore) async {
        guard let destination = chooseSaveLocation(named: "Tinycast Mini", type: .tinycastBackup)
        else { return }
        do {
            let result = try await exportBackup(core: core, categories: BackupCategory.all, to: destination)
            await present(
                core: core, title: String(localized: "Backup Exported"), message: exportText(result),
                symbol: exportSymbol, tone: .success)
        } catch is CancellationError {
        } catch {
            await present(
                core: core, title: String(localized: "Export Failed"),
                message: error.localizedDescription, symbol: exportSymbol)
        }
    }

    static func runImportCommand(core: AppCore) async {
        guard let file = chooseBackupFile() else { return }
        do {
            let (staging, preview) = try await openBackup(at: file)
            defer { staging.discard() }
            let summary = await BackupApplier.apply(
                preview.manifest.categories, from: staging.bundle, to: core)
            await present(
                core: core, title: String(localized: "Backup Imported"),
                message: summaryText(summary), symbol: importSymbol, tone: .success)
        } catch {
            await present(
                core: core, title: String(localized: "Import Failed"),
                message: error.localizedDescription, symbol: importSymbol)
        }
    }

    // MARK: - Helpers

    /// One sentence per category that actually moved, so an import is never silent.
    static func summaryText(_ summary: BackupApplier.Summary) -> String {
        var parts: [String] = []
        if let settings = summary.settings, let applied = appliedText(settings) {
            parts.append(applied)
        }
        var imported: [String] = []
        if summary.clipboard > 0 { imported.append(String(localized: "\(summary.clipboard) clips")) }
        if summary.learning > 0 {
            imported.append(String(localized: "\(summary.learning) learning records"))
        }
        if !imported.isEmpty {
            parts.append(String(localized: "Imported \(imported.formatted(.list(type: .and)))."))
        }
        return parts.isEmpty ? nothingImportedText : parts.joined(separator: " ")
    }

    static func exportText(_ result: BackupComposer.Result) -> String {
        let labels = BackupCategory.ordered(result.manifest.categories).map(\.descriptor.label)
        var text =
            labels.isEmpty
            ? String(localized: "Nothing was selected.")
            : String(localized: "Saved \(labels.formatted(.list(type: .and))).")
        if result.missingImages > 0 {
            text += " " + String(localized: "\(result.missingImages) images were unavailable and skipped.")
        }
        return text
    }

    static let nothingImportedText = String(localized: "Nothing to import from this file.")

    /// nil when no settings applied, so a caller can compose one combined sentence.
    static func appliedText(_ s: SettingsBackup.ApplySummary) -> String? {
        var parts: [String] = []
        if s.settingsFields > 0 { parts.append(String(localized: "\(s.settingsFields) settings")) }
        if s.hotkeys > 0 { parts.append(String(localized: "\(s.hotkeys) shortcuts")) }
        if s.favorites > 0 { parts.append(String(localized: "\(s.favorites) favorites")) }
        if s.hiddenItems > 0 { parts.append(String(localized: "\(s.hiddenItems) hidden items")) }
        if s.aliases > 0 { parts.append(String(localized: "\(s.aliases) aliases")) }
        if s.pinnedEmoji > 0 {
            parts.append(String(localized: "\(s.pinnedEmoji) pinned emoji and symbols"))
        }
        guard !parts.isEmpty else { return nil }
        return String(localized: "Applied \(parts.formatted(.list(type: .and))).")
    }

    // MARK: - Settings file

    static var settingsFilePath: String {
        (AppPaths.settingsFile().path as NSString).abbreviatingWithTildeInPath
    }

    /// Turning the mirror on over a file that already exists asks which side wins; nil is Cancel.
    static func settingsFileChange(enabling enabled: Bool, core: AppCore) async -> SettingsFileChange? {
        guard enabled else { return .stop }
        guard FileManager.default.fileExists(atPath: AppPaths.settingsFile().path) else {
            return .start(importing: false)
        }
        let choice = await core.choose(
            title: String(localized: "Import the existing settings file?"),
            message: String(
                localized: """
                    \(settingsFilePath) already exists. Import applies its settings here; Replace \
                    overwrites it with the current ones.
                    """),
            symbol: importSymbol,
            options: [
                DialogAction(title: String(localized: "Import")),
                DialogAction(title: String(localized: "Replace"), role: .destructive),
                DialogAction(title: String(localized: "Cancel"), role: .cancel)
            ],
            defaultIndex: 0)
        switch choice {
        case 0: return .start(importing: true)
        case 1: return .start(importing: false)
        default: return nil
        }
    }

    static func revealSettingsFile() {
        AppLauncher.showInFinder(AppPaths.settingsFile())
    }

    private static func dateStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    /// Every import dialog carries the same glyph, so the flow reads as one thing.
    private static let importSymbol = "square.and.arrow.down"
    private static let exportSymbol = "square.and.arrow.up"

    private static func present(
        core: AppCore, title: String, message: String, symbol: String, tone: DialogTone = .danger
    ) async {
        await core.showNotice(title: title, message: message, symbol: symbol, tone: tone)
    }
}
