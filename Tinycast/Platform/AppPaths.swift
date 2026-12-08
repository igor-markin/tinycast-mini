import Foundation

/// The per-channel storage roots. Keyed by bundle id so a Dev build never shares a stable's dirs.
enum AppPaths {
    static func caches(
        bundleID: String = Bundle.main.bundleIdentifier ?? "dev.markin.tinycast-mini"
    ) -> URL {
        root(.cachesDirectory, bundleID: bundleID)
    }

    static func applicationSupport(
        bundleID: String = Bundle.main.bundleIdentifier ?? "dev.markin.tinycast-mini"
    ) -> URL {
        root(.applicationSupportDirectory, bundleID: bundleID)
    }

    /// `~/.config/tinycast-mini/settings.json`; another channel suffixes it, as `tinycast-mini-dev`.
    static func settingsFile(
        bundleID: String = Bundle.main.bundleIdentifier ?? "dev.markin.tinycast-mini"
    ) -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".config", directoryHint: .isDirectory)
            .appending(path: configFolderName(bundleID: bundleID), directoryHint: .isDirectory)
            .appending(path: "settings.json", directoryHint: .notDirectory)
    }

    private static func configFolderName(bundleID: String) -> String {
        let stable = "dev.markin.tinycast-mini"
        if bundleID == stable { return "tinycast-mini" }
        guard bundleID.hasPrefix(stable + ".") else { return bundleID }
        return "tinycast-mini-" + bundleID.dropFirst(stable.count + 1)
    }

    private static func root(
        _ directory: FileManager.SearchPathDirectory, bundleID: String
    ) -> URL {
        let url = FileManager.default
            .urls(for: directory, in: .userDomainMask)[0]
            .appendingPathComponent(bundleID, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
