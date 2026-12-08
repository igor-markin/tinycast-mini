import Foundation

enum CommandID: String, CaseIterable, Codable, Sendable {
    case clipboardHistory = "command:clipboard-history"
    case pasteSequentially = "command:paste-sequentially"
    case searchEmoji = "command:search-emoji"
    case searchFiles = "command:search-files"
    case exportSettings = "command:export-settings"
    case importSettings = "command:import-settings"
    case settings = "command:settings"
    case about = "command:about"
    case quit = "command:quit"

    static let defaultCompactBarCommands: [CommandID] = [
        .clipboardHistory, .searchEmoji, .searchFiles
    ]

    static let compactBarOptions: [CommandID] = defaultCompactBarCommands

    static let compactBarLimit = 4

    static func validCompactBarCommands(_ commands: [CommandID]) -> Bool {
        commands.count <= compactBarLimit && Set(commands).count == commands.count
            && commands.allSatisfy(compactBarOptions.contains)
    }

    static func compactBarCommands(from identifiers: [String]) -> [CommandID]? {
        let commands = identifiers.compactMap(CommandID.init(rawValue:))
        guard commands.count == identifiers.count, validCompactBarCommands(commands) else { return nil }
        return commands
    }

    var name: String { nameResource.resolved() }

    var englishName: String { nameResource.key }

    private var nameResource: LocalizedStringResource {
        switch self {
        case .clipboardHistory: return "Clipboard History"
        case .pasteSequentially: return "Paste Sequentially"
        case .searchEmoji: return "Search Emoji & Symbols"
        case .searchFiles: return "Search Files"
        case .exportSettings: return "Export Backup"
        case .importSettings: return "Import Backup"
        case .settings: return "Tinycast Mini Settings"
        case .about: return "About Tinycast Mini"
        case .quit: return "Quit Tinycast Mini"
        }
    }

    var sfSymbol: String {
        switch self {
        case .clipboardHistory: return "list.clipboard.fill"
        case .pasteSequentially: return "arrow.right.doc.on.clipboard"
        case .searchEmoji: return "face.smiling.inverse"
        case .searchFiles: return "doc.text.magnifyingglass"
        case .exportSettings: return "square.and.arrow.up.fill"
        case .importSettings: return "square.and.arrow.down.fill"
        case .settings: return "gearshape.fill"
        case .about: return "info.circle.fill"
        case .quit: return "power"
        }
    }

    var tint: IconTint {
        switch self {
        case .clipboardHistory, .pasteSequentially: return .indigo
        case .searchEmoji: return .orange
        case .searchFiles: return .blue
        case .settings, .about: return .gray
        case .quit: return .red
        case .exportSettings, .importSettings: return .cyan
        }
    }

    /// Queries this command wins until the user opens a rival more.
    var boostedTerms: Set<String> { [] }

    /// Suggested, highest first, until the user's own habits fill the section.
    var suggestionPriority: Int? {
        switch self {
        case .clipboardHistory: 80
        case .searchFiles: 70
        case .searchEmoji: 50
        default: nil
        }
    }

    /// A chord carries no query, and none should be able to terminate the app outright.
    var hotKeyAction: HotKeyAction? {
        self == .quit ? nil : .command(self)
    }
}
