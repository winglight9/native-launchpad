import CoreServices
import Foundation

public final class AppScanner: @unchecked Sendable {
    public static let defaultSearchPaths: [String] = [
        "/Applications",
        "/System/Applications",
        "/System/Applications/Utilities",
        "/Applications/Utilities",
        "/System/Cryptexes/App/System/Applications",
        (NSHomeDirectory() as NSString).appendingPathComponent("Applications")
    ]

    private let searchPaths: [String]
    private let excludedBundleIdentifiers: Set<String>
    private let excludedPaths: Set<String>

    private let watchQueue = DispatchQueue(label: "com.native.launchpad.appscanner.watch")
    private var eventStream: FSEventStreamRef?
    private var debounceWorkItem: DispatchWorkItem?
    private var onChangeHandler: (@Sendable () -> Void)?

    public init(
        searchPaths: [String] = AppScanner.defaultSearchPaths,
        excludedBundleIdentifiers: Set<String> = ["com.native.launchpad"],
        excludedPaths: Set<String> = []
    ) {
        self.searchPaths = searchPaths
        self.excludedBundleIdentifiers = excludedBundleIdentifiers
        var paths = excludedPaths
        let mainPath = Bundle.main.bundlePath
        if mainPath.hasSuffix(".app") {
            paths.insert(URL(fileURLWithPath: mainPath).standardizedFileURL.path)
        }
        self.excludedPaths = paths
    }

    deinit {
        stopWatching()
    }

    public func scan() -> [AppItem] {
        var foundByPath: [String: AppItem] = [:]
        let fm = FileManager.default

        for rootPath in searchPaths {
            guard fm.fileExists(atPath: rootPath) else { continue }
            collectApps(in: URL(fileURLWithPath: rootPath), depth: 0, maxDepth: 2, into: &foundByPath)
        }

        return foundByPath.values.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func collectApps(
        in directory: URL,
        depth: Int,
        maxDepth: Int,
        into result: inout [String: AppItem]
    ) {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for url in contents {
            let resolvedURL = url.resolvingSymlinksInPath()
            let standardizedPath = resolvedURL.standardizedFileURL.path

            if url.pathExtension.lowercased() == "app" {
                if let item = makeAppItem(at: url, standardizedPath: standardizedPath),
                   result[item.path] == nil {
                    result[item.path] = item
                }
                // Never descend into .app bundles
                continue
            }

            if depth < maxDepth {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: standardizedPath, isDirectory: &isDir), isDir.boolValue {
                    collectApps(in: url, depth: depth + 1, maxDepth: maxDepth, into: &result)
                }
            }
        }
    }

    private func makeAppItem(at url: URL, standardizedPath: String) -> AppItem? {
        if excludedPaths.contains(standardizedPath) || excludedPaths.contains(url.standardizedFileURL.path) {
            return nil
        }

        let bundle = Bundle(url: url)
        let bundleID = bundle?.bundleIdentifier
        if let bundleID, excludedBundleIdentifiers.contains(bundleID) {
            return nil
        }

        // Skip Launchpad itself if packaged as Launchpad.app
        let lastComponent = url.lastPathComponent
        if lastComponent == "Launchpad.app" && url.path != "/System/Applications/Launchpad.app" {
            if bundleID == nil || bundleID == "com.native.launchpad" {
                return nil
            }
        }

        let isSystem = standardizedPath.hasPrefix("/System/")
        let info = bundle?.infoDictionary
        // Skip background-only helper apps; skip LSUIElement only for /System/ agents
        if isTruthyPlistFlag(info?["LSBackgroundOnly"]) {
            return nil
        }
        if isSystem && isTruthyPlistFlag(info?["LSUIElement"]) {
            return nil
        }

        let rawDisplayName = FileManager.default.displayName(atPath: url.path)
        let cleanDisplayName = rawDisplayName.hasSuffix(".app")
            ? String(rawDisplayName.dropLast(4))
            : rawDisplayName

        let englishName = (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent

        let category = info?["LSApplicationCategoryType"] as? String
        let pinyin = PinyinHelper.pinyinData(for: cleanDisplayName)

        return AppItem(
            bundleIdentifier: bundleID,
            name: cleanDisplayName,
            englishName: englishName,
            path: url.standardizedFileURL.path,
            category: category,
            isSystemApp: isSystem,
            pinyinFull: pinyin.full,
            pinyinInitials: pinyin.initials
        )
    }

    private func isTruthyPlistFlag(_ value: Any?) -> Bool {
        if let boolVal = value as? Bool { return boolVal }
        if let numVal = value as? NSNumber { return numVal.boolValue }
        if let strVal = value as? String {
            return strVal == "1" || strVal.lowercased() == "true" || strVal.lowercased() == "yes"
        }
        return false
    }

    public func startWatching(onChange: @escaping @Sendable () -> Void) {
        stopWatching()
        onChangeHandler = onChange

        let fm = FileManager.default
        var uniquePaths: [String] = []
        var seen = Set<String>()
        for path in searchPaths where fm.fileExists(atPath: path) {
            let std = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
            if seen.insert(std).inserted {
                uniquePaths.append(std)
            }
        }
        guard !uniquePaths.isEmpty else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, clientCallBackInfo, _, _, _, _ in
            guard let clientCallBackInfo else { return }
            let scanner = Unmanaged<AppScanner>.fromOpaque(clientCallBackInfo).takeUnretainedValue()
            scanner.scheduleDebouncedChange()
        }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagNoDefer
                | kFSEventStreamCreateFlagFileEvents
        )

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            uniquePaths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.4,
            flags
        ) else {
            return
        }

        FSEventStreamSetDispatchQueue(stream, watchQueue)
        FSEventStreamStart(stream)
        self.eventStream = stream
    }

    private func scheduleDebouncedChange() {
        debounceWorkItem?.cancel()
        let handler = onChangeHandler
        let work = DispatchWorkItem {
            handler?()
        }
        debounceWorkItem = work
        watchQueue.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    public func stopWatching() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        onChangeHandler = nil
        if let stream = eventStream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            eventStream = nil
        }
    }
}
