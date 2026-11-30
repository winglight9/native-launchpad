import Foundation

public struct LayoutStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.fileURL = appSupport
                .appendingPathComponent("NativeLaunchpad", isDirectory: true)
                .appendingPathComponent("layout.json")
        }
    }

    public func load() -> PersistedLayout? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            return try decoder.decode(PersistedLayout.self, from: data)
        } catch {
            return nil
        }
    }

    public func save(pages: [LaunchpadPage], settings: LaunchpadSettings) throws {
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let persistedPages = pages.map { page in
            PersistedPage(
                id: page.id,
                items: page.items.map { entry in
                    switch entry {
                    case .app(let app):
                        return .app(path: app.path)
                    case .folder(let folder):
                        return .folder(
                            id: folder.id,
                            name: folder.name,
                            appPaths: folder.apps.map(\.path)
                        )
                    }
                }
            )
        }
        let layout = PersistedLayout(version: 3, pages: persistedPages, settings: settings)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(layout)
        try data.write(to: fileURL, options: .atomic)
    }

    public func reconcile(
        discoveredApps: [AppItem],
        persisted: PersistedLayout?,
        capacityPerPage: Int
    ) -> [LaunchpadPage] {
        let safeCapacity = max(1, capacityPerPage)
        let appsByPath = Dictionary(uniqueKeysWithValues: discoveredApps.map { ($0.path, $0) })

        guard let persisted, !persisted.pages.isEmpty else {
            return buildDefaultPages(from: discoveredApps, capacityPerPage: safeCapacity)
        }

        var placedPaths = Set<String>()
        var pages: [LaunchpadPage] = []

        for pPage in persisted.pages {
            var entries: [LaunchpadEntry] = []
            for pEntry in pPage.items {
                switch pEntry {
                case .app(let path):
                    if let app = appsByPath[path], !placedPaths.contains(path) {
                        placedPaths.insert(path)
                        entries.append(.app(app))
                    }
                case .folder(let id, let name, let appPaths):
                    var folderApps: [AppItem] = []
                    for path in appPaths {
                        if let app = appsByPath[path], !placedPaths.contains(path) {
                            placedPaths.insert(path)
                            folderApps.append(app)
                        }
                    }
                    if !folderApps.isEmpty {
                        entries.append(.folder(FolderItem(id: id, name: name, apps: folderApps)))
                    }
                }
            }
            if !entries.isEmpty {
                // Respect capacity if user shrank grid size: overflow splits cleanly
                var start = 0
                while start < entries.count {
                    let end = min(start + safeCapacity, entries.count)
                    let slice = Array(entries[start..<end])
                    let pageId = start == 0 ? pPage.id : UUID()
                    pages.append(LaunchpadPage(id: pageId, items: slice))
                    start = end
                }
            }
        }

        // Append newly installed apps
        let newApps = discoveredApps
            .filter { !placedPaths.contains($0.path) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        if pages.isEmpty {
            return buildDefaultPages(from: discoveredApps, capacityPerPage: safeCapacity)
        }

        for app in newApps {
            if let lastIndex = pages.indices.last, pages[lastIndex].items.count < safeCapacity {
                pages[lastIndex].items.append(.app(app))
            } else {
                pages.append(LaunchpadPage(items: [.app(app)]))
            }
        }

        return pages
    }

    public func buildDefaultPages(from apps: [AppItem], capacityPerPage: Int) -> [LaunchpadPage] {
        let safeCapacity = max(1, capacityPerPage)
        var utilitiesApps: [AppItem] = []
        var systemApps: [AppItem] = []
        var thirdPartyApps: [AppItem] = []

        for app in apps {
            if isUtilityApp(app) {
                utilitiesApps.append(app)
            } else if app.isSystemApp || (app.bundleIdentifier?.hasPrefix("com.apple.") ?? false) {
                systemApps.append(app)
            } else {
                thirdPartyApps.append(app)
            }
        }

        utilitiesApps.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        systemApps.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        thirdPartyApps.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        var allEntries: [LaunchpadEntry] = systemApps.map { .app($0) }
        if !utilitiesApps.isEmpty {
            allEntries.append(.folder(FolderItem(name: "其他", apps: utilitiesApps)))
        }
        allEntries.append(contentsOf: thirdPartyApps.map { .app($0) })

        return paginate(allEntries, capacityPerPage: safeCapacity)
    }

    public func compactPages(_ pages: [LaunchpadPage], capacityPerPage: Int) -> [LaunchpadPage] {
        let allEntries = pages.flatMap(\.items)
        return paginate(allEntries, capacityPerPage: capacityPerPage)
    }

    public func sortPagesByName(_ pages: [LaunchpadPage], capacityPerPage: Int) -> [LaunchpadPage] {
        let sortedEntries: [LaunchpadEntry] = pages.flatMap(\.items).map { entry in
            switch entry {
            case .app:
                return entry
            case .folder(var folder):
                folder.apps.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                return .folder(folder)
            }
        }.sorted {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
        return paginate(sortedEntries, capacityPerPage: capacityPerPage)
    }

    private func paginate(_ entries: [LaunchpadEntry], capacityPerPage: Int) -> [LaunchpadPage] {
        let safeCapacity = max(1, capacityPerPage)
        guard !entries.isEmpty else {
            return [LaunchpadPage(items: [])]
        }

        var pages: [LaunchpadPage] = []
        var idx = 0
        while idx < entries.count {
            let end = min(idx + safeCapacity, entries.count)
            pages.append(LaunchpadPage(items: Array(entries[idx..<end])))
            idx = end
        }
        return pages
    }

    private func isUtilityApp(_ app: AppItem) -> Bool {
        app.path.contains("/Utilities/")
    }

    public static func suggestedFolderName(for apps: [AppItem]) -> String {
        let categories = apps.compactMap(\.category)
        for category in categories {
            if let localized = categoryDisplayName(category) {
                return localized
            }
        }
        return "新建文件夹"
    }

    private static func categoryDisplayName(_ utiCategory: String) -> String? {
        switch utiCategory {
        case "public.app-category.utilities":
            return "实用工具"
        case "public.app-category.productivity":
            return "效率"
        case "public.app-category.developer-tools":
            return "开发工具"
        case "public.app-category.social-networking":
            return "社交"
        case "public.app-category.entertainment", "public.app-category.music", "public.app-category.video":
            return "娱乐"
        case "public.app-category.games":
            return "游戏"
        case "public.app-category.graphics-design", "public.app-category.photography":
            return "图形与设计"
        case "public.app-category.education", "public.app-category.reference":
            return "教育"
        case "public.app-category.finance", "public.app-category.business":
            return "商务财务"
        case "public.app-category.news", "public.app-category.lifestyle":
            return "生活"
        default:
            return nil
        }
    }
}
