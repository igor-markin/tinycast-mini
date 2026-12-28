import Foundation

/// The first-run marker as a file, not a default: cfprefsd resurrects a deleted default.
enum OnboardingState {
    static func hasOnboarded(in directory: URL = AppPaths.applicationSupport()) -> Bool {
        FileManager.default.fileExists(atPath: marker(in: directory).path)
    }

    /// Written when the wizard closes, so quitting partway shows it again from the start.
    static func markOnboarded(in directory: URL = AppPaths.applicationSupport()) {
        try? Data().write(to: marker(in: directory))
    }

    private static func marker(in directory: URL) -> URL {
        directory.appendingPathComponent("onboarded")
    }
}
