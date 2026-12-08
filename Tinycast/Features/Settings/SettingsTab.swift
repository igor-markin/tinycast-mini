enum SettingsTab: CaseIterable, Identifiable {
    case general, applications, systemSettings, clipboard, fileSearch, emoji, permissions, backup,
        about
    /// The case, never an index: a selectable `List` flattens section and row IDs together.
    var id: Self { self }

    init?(slug: String) {
        guard let tab = Self.allCases.first(where: { $0.slug == slug }) else { return nil }
        self = tab
    }

    /// `tinycast://settings/<slug>`; spelled out, so renaming a case never breaks a saved link.
    var slug: String {
        switch self {
        case .general: "general"
        case .applications: "applications"
        case .systemSettings: "system-settings"
        case .clipboard: "clipboard"
        case .fileSearch: "file-search"
        case .emoji: "emoji"
        case .permissions: "permissions"
        case .backup: "backup"
        case .about: "about"
        }
    }

    var title: String {
        switch self {
        case .general: return String(localized: "General")
        case .applications: return String(localized: "Applications")
        case .systemSettings: return String(localized: "System Settings")
        case .fileSearch: return String(localized: "File Search")
        case .clipboard: return String(localized: "Clipboard")
        case .emoji: return String(localized: "Emoji & Symbols")
        case .permissions: return String(localized: "Permissions")
        case .backup: return String(localized: "Backup")
        case .about: return String(localized: "About")
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "switch.2"
        case .applications: return "square.grid.2x2.fill"
        case .systemSettings: return "gearshape.fill"
        case .fileSearch: return "doc.text.magnifyingglass"
        case .clipboard: return "list.clipboard.fill"
        case .emoji: return "face.smiling.inverse"
        case .permissions: return "lock.shield.fill"
        case .backup: return "arrow.up.arrow.down.circle.fill"
        case .about: return "info.circle.fill"
        }
    }

    var tint: IconTint {
        switch self {
        case .general, .systemSettings, .about: return .gray
        case .permissions, .fileSearch: return .blue
        case .applications, .backup: return .cyan
        case .emoji: return .orange
        case .clipboard: return .indigo
        }
    }
}

/// Declaration order is display order; not `.Section`, which would shadow SwiftUI's `Section`.
enum SettingsSection: CaseIterable, Identifiable {
    case general, launcher, features, advanced
    /// See `SettingsTab.id`: distinct types keep the two namespaces from colliding.
    var id: Self { self }

    var title: String {
        switch self {
        case .general: return String(localized: "General")
        case .launcher: return String(localized: "Launcher")
        case .features: return String(localized: "Features")
        case .advanced: return String(localized: "Advanced")
        }
    }

    var tabs: [SettingsTab] {
        switch self {
        case .general: return [.general, .permissions]
        case .launcher: return [.applications, .systemSettings]
        case .features: return [.clipboard, .fileSearch, .emoji]
        case .advanced: return [.backup, .about]
        }
    }
}

/// By slug, the spelling saved links use, so a renamed case still decodes.
extension SettingsTab: Codable {
    init(from decoder: any Decoder) throws {
        let slug = try decoder.singleValueContainer().decode(String.self)
        guard let tab = Self(slug: slug) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unknown tab \(slug)"))
        }
        self = tab
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(slug)
    }
}
