import Foundation

public struct AppItem: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let bundleIdentifier: String?
    public let name: String
    public let englishName: String
    public let path: String
    public let category: String?
    public let isSystemApp: Bool
    public let pinyinFull: String
    public let pinyinInitials: String

    public init(
        bundleIdentifier: String?,
        name: String,
        englishName: String,
        path: String,
        category: String?,
        isSystemApp: Bool,
        pinyinFull: String,
        pinyinInitials: String
    ) {
        self.id = path
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.englishName = englishName
        self.path = path
        self.category = category
        self.isSystemApp = isSystemApp
        self.pinyinFull = pinyinFull
        self.pinyinInitials = pinyinInitials
    }
}

public struct FolderItem: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var apps: [AppItem]

    public init(id: UUID = UUID(), name: String, apps: [AppItem]) {
        self.id = id
        self.name = name
        self.apps = apps
    }
}

public enum LaunchpadEntry: Identifiable, Codable, Hashable, Sendable {
    case app(AppItem)
    case folder(FolderItem)

    public var id: String {
        switch self {
        case .app(let app):
            return "app:\(app.id)"
        case .folder(let folder):
            return "folder:\(folder.id.uuidString)"
        }
    }

    public var displayName: String {
        switch self {
        case .app(let app):
            return app.name
        case .folder(let folder):
            return folder.name
        }
    }
}

public struct LaunchpadPage: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var items: [LaunchpadEntry]

    public init(id: UUID = UUID(), items: [LaunchpadEntry]) {
        self.id = id
        self.items = items
    }
}

public enum HotKeyOption: String, Codable, CaseIterable, Sendable, Identifiable {
    case optionSpace
    case controlOptionL
    case commandShiftL
    case f4
    case none

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .optionSpace:
            return "⌥ Space"
        case .controlOptionL:
            return "⌃⌥ L"
        case .commandShiftL:
            return "⌘⇧ L"
        case .f4:
            return "F4"
        case .none:
            return "关闭"
        }
    }
}

public enum HotCornerOption: String, Codable, CaseIterable, Sendable, Identifiable {
    case none
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none:
            return "关闭"
        case .topLeft:
            return "左上角"
        case .topRight:
            return "右上角"
        case .bottomLeft:
            return "左下角"
        case .bottomRight:
            return "右下角"
        }
    }
}

public struct LaunchpadSettings: Codable, Equatable, Sendable {
    public var columns: Int
    public var rows: Int
    public var iconScale: Double
    public var hotKey: HotKeyOption
    public var hotCorner: HotCornerOption
    public var enableF4Shortcut: Bool
    public var showDockIcon: Bool
    public var dimWallpaper: Double

    public init(
        columns: Int = 8,
        rows: Int = 5,
        iconScale: Double = 1.0,
        hotKey: HotKeyOption = .optionSpace,
        hotCorner: HotCornerOption = .bottomLeft,
        enableF4Shortcut: Bool = true,
        showDockIcon: Bool = true,
        dimWallpaper: Double = 0.08
    ) {
        self.columns = min(max(columns, 5), 10)
        self.rows = min(max(rows, 4), 7)
        self.iconScale = min(max(iconScale, 0.8), 1.25)
        self.hotKey = hotKey
        self.hotCorner = hotCorner
        self.enableF4Shortcut = enableF4Shortcut
        self.showDockIcon = showDockIcon
        self.dimWallpaper = min(max(dimWallpaper, 0.0), 0.7)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let columns = try container.decodeIfPresent(Int.self, forKey: .columns) ?? 8
        let rows = try container.decodeIfPresent(Int.self, forKey: .rows) ?? 5
        let iconScale = try container.decodeIfPresent(Double.self, forKey: .iconScale) ?? 1.0
        let hotKey = try container.decodeIfPresent(HotKeyOption.self, forKey: .hotKey) ?? .optionSpace
        let hotCorner = try container.decodeIfPresent(HotCornerOption.self, forKey: .hotCorner) ?? .bottomLeft
        let enableF4Shortcut = try container.decodeIfPresent(Bool.self, forKey: .enableF4Shortcut) ?? true
        let showDockIcon = try container.decodeIfPresent(Bool.self, forKey: .showDockIcon) ?? true
        let dimWallpaper = try container.decodeIfPresent(Double.self, forKey: .dimWallpaper) ?? 0.08
        self.init(
            columns: columns,
            rows: rows,
            iconScale: iconScale,
            hotKey: hotKey,
            hotCorner: hotCorner,
            enableF4Shortcut: enableF4Shortcut,
            showDockIcon: showDockIcon,
            dimWallpaper: dimWallpaper
        )
    }

    public var capacityPerPage: Int {
        max(1, columns * rows)
    }
}

public enum PersistedEntry: Codable, Equatable, Sendable {
    case app(path: String)
    case folder(id: UUID, name: String, appPaths: [String])
}

public struct PersistedPage: Codable, Equatable, Sendable {
    public var id: UUID
    public var items: [PersistedEntry]

    public init(id: UUID = UUID(), items: [PersistedEntry]) {
        self.id = id
        self.items = items
    }
}

public struct PersistedLayout: Codable, Equatable, Sendable {
    public var version: Int
    public var pages: [PersistedPage]
    public var settings: LaunchpadSettings

    public init(
        version: Int = 3,
        pages: [PersistedPage],
        settings: LaunchpadSettings = LaunchpadSettings()
    ) {
        self.version = version
        self.pages = pages
        self.settings = settings
    }
}
