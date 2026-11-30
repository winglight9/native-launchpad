import XCTest
@testable import LaunchpadCore

final class LaunchpadCoreTests: XCTestCase {
    private func makeApp(
        name: String,
        englishName: String? = nil,
        path: String,
        bundleID: String? = nil,
        isSystem: Bool = false
    ) -> AppItem {
        let pinyin = PinyinHelper.pinyinData(for: name)
        return AppItem(
            bundleIdentifier: bundleID,
            name: name,
            englishName: englishName ?? name,
            path: path,
            category: nil,
            isSystemApp: isSystem,
            pinyinFull: pinyin.full,
            pinyinInitials: pinyin.initials
        )
    }

    func testPinyinHelperMatching() {
        let wechat = makeApp(
            name: "微信",
            englishName: "WeChat",
            path: "/Applications/WeChat.app",
            bundleID: "com.tencent.xinWeChat"
        )
        XCTAssertEqual(wechat.pinyinFull, "weixin")
        XCTAssertEqual(wechat.pinyinInitials, "wx")
        XCTAssertTrue(PinyinHelper.matches(query: "微信", app: wechat))
        XCTAssertTrue(PinyinHelper.matches(query: "weixin", app: wechat))
        XCTAssertTrue(PinyinHelper.matches(query: "wx", app: wechat))
        XCTAssertTrue(PinyinHelper.matches(query: "wechat", app: wechat))
        XCTAssertFalse(PinyinHelper.matches(query: "safari", app: wechat))
    }

    func testDefaultLayoutGroupsUtilitiesIntoOtherFolder() {
        let safari = makeApp(name: "Safari浏览器", englishName: "Safari", path: "/System/Applications/Safari.app", bundleID: "com.apple.Safari", isSystem: true)
        let terminal = makeApp(name: "终端", englishName: "Terminal", path: "/System/Applications/Utilities/Terminal.app", bundleID: "com.apple.Terminal", isSystem: true)
        let console = makeApp(name: "控制台", englishName: "Console", path: "/System/Applications/Utilities/Console.app", bundleID: "com.apple.Console", isSystem: true)
        let chrome = makeApp(name: "Google Chrome", path: "/Applications/Google Chrome.app", bundleID: "com.google.Chrome", isSystem: false)

        let store = LayoutStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("test-layout-\(UUID().uuidString).json"))
        let pages = store.buildDefaultPages(from: [chrome, console, safari, terminal], capacityPerPage: 35)

        XCTAssertEqual(pages.count, 1)
        XCTAssertEqual(pages[0].items.count, 3)

        // First: system app, then "其他" folder, then third-party app
        if case .app(let first) = pages[0].items[0] {
            XCTAssertEqual(first.path, safari.path)
        } else {
            XCTFail("Expected Safari as first entry")
        }

        if case .folder(let folder) = pages[0].items[1] {
            XCTAssertEqual(folder.name, "其他")
            XCTAssertEqual(folder.apps.count, 2)
        } else {
            XCTFail("Expected Utilities folder named 其他")
        }

        if case .app(let third) = pages[0].items[2] {
            XCTAssertEqual(third.path, chrome.path)
        } else {
            XCTFail("Expected Chrome as third entry")
        }
    }

    func testPersistenceRoundTripAndReconciliation() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchpad-test-\(UUID().uuidString)")
            .appendingPathComponent("layout.json")
        let store = LayoutStore(fileURL: tempURL)

        let app1 = makeApp(name: "App One", path: "/Applications/AppOne.app")
        let app2 = makeApp(name: "App Two", path: "/Applications/AppTwo.app")
        let app3 = makeApp(name: "App Three", path: "/Applications/AppThree.app")
        let appNew = makeApp(name: "App New", path: "/Applications/AppNew.app")

        let folderId = UUID()
        let initialPages = [
            LaunchpadPage(items: [
                .folder(FolderItem(id: folderId, name: "办公", apps: [app1, app2])),
                .app(app3)
            ])
        ]
        let settings = LaunchpadSettings(columns: 6, rows: 4, iconScale: 1.1, hotKey: .commandShiftL, showDockIcon: true, dimWallpaper: 0.35)
        try store.save(pages: initialPages, settings: settings)

        let loaded = store.load()
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.settings, settings)

        // Reconcile when app2 is uninstalled and appNew is newly installed
        let reconciled = store.reconcile(
            discoveredApps: [app1, app3, appNew],
            persisted: loaded,
            capacityPerPage: settings.capacityPerPage
        )

        XCTAssertEqual(reconciled.count, 1)
        XCTAssertEqual(reconciled[0].items.count, 3)

        if case .folder(let f) = reconciled[0].items[0] {
            XCTAssertEqual(f.id, folderId)
            XCTAssertEqual(f.name, "办公")
            XCTAssertEqual(f.apps.map(\.path), [app1.path])
        } else {
            XCTFail("Expected folder at index 0")
        }

        if case .app(let third) = reconciled[0].items[2] {
            XCTAssertEqual(third.path, appNew.path)
        } else {
            XCTFail("Expected newly installed app appended at index 2")
        }
    }

    func testAppScannerFindsSystemAppsAndExcludesSelf() {
        let scanner = AppScanner()
        let apps = scanner.scan()
        XCTAssertFalse(apps.isEmpty, "Should discover installed macOS applications")
        XCTAssertFalse(apps.contains(where: { $0.bundleIdentifier == "com.native.launchpad" }))
    }

    @MainActor
    func testHotCornerHitTesting() {
        let frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        XCTAssertTrue(HotCornerManager.isPoint(CGPoint(x: 2, y: 2), in: .bottomLeft, of: frame))
        XCTAssertFalse(HotCornerManager.isPoint(CGPoint(x: 100, y: 100), in: .bottomLeft, of: frame))

        XCTAssertTrue(HotCornerManager.isPoint(CGPoint(x: 1918, y: 2), in: .bottomRight, of: frame))
        XCTAssertTrue(HotCornerManager.isPoint(CGPoint(x: 2, y: 1078), in: .topLeft, of: frame))
        XCTAssertTrue(HotCornerManager.isPoint(CGPoint(x: 1918, y: 1078), in: .topRight, of: frame))
        XCTAssertFalse(HotCornerManager.isPoint(CGPoint(x: 2, y: 2), in: .none, of: frame))
    }

    func testSettingsBackwardCompatibleDecoding() throws {
        let legacyJSON = """
        {
          "columns": 7,
          "rows": 5,
          "iconScale": 1.0,
          "hotKey": "optionSpace",
          "showDockIcon": true,
          "dimWallpaper": 0.12
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(LaunchpadSettings.self, from: legacyJSON)
        XCTAssertEqual(decoded.columns, 7)
        XCTAssertEqual(decoded.hotCorner, .bottomLeft)
        XCTAssertTrue(decoded.enableF4Shortcut)
    }

    func testFSEventsDetectsNewlyInstalledAppAndAllowsUserLSUIElement() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("launchpad-watch-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let scanner = AppScanner(searchPaths: [tempDir.path])
        XCTAssertTrue(scanner.scan().isEmpty)

        let exp = expectation(description: "FSEvents triggers on newly added app")
        scanner.startWatching {
            exp.fulfill()
        }

        // Create a dummy user .app bundle with LSUIElement = true
        let dummyApp = tempDir.appendingPathComponent("MenuTool.app/Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: dummyApp, withIntermediateDirectories: true)
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
            <key>CFBundleIdentifier</key><string>com.example.menutool</string>
            <key>CFBundleName</key><string>MenuTool</string>
            <key>LSUIElement</key><true/>
        </dict></plist>
        """
        try plist.write(to: dummyApp.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)

        wait(for: [exp], timeout: 4.0)
        scanner.stopWatching()

        let scanned = scanner.scan()
        XCTAssertEqual(scanned.count, 1)
        XCTAssertEqual(scanned.first?.bundleIdentifier, "com.example.menutool")
    }

    func testCompactAndSortPages() {
        let appC = makeApp(name: "Charlie", path: "/Applications/C.app")
        let appA = makeApp(name: "Alpha", path: "/Applications/A.app")
        let appB = makeApp(name: "Bravo", path: "/Applications/B.app")
        let appD = makeApp(name: "Delta", path: "/Applications/D.app")
        let folder = FolderItem(name: "BetaFolder", apps: [appD, appB])

        let sparsePages = [
            LaunchpadPage(items: [.app(appC)]),
            LaunchpadPage(items: [.folder(folder)]),
            LaunchpadPage(items: [.app(appA)])
        ]

        let store = LayoutStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("reflow-\(UUID().uuidString).json"))

        // Compact preserves exact order and fills capacity 2 per page
        let compacted = store.compactPages(sparsePages, capacityPerPage: 2)
        XCTAssertEqual(compacted.count, 2)
        XCTAssertEqual(compacted[0].items.count, 2)
        XCTAssertEqual(compacted[1].items.count, 1)
        XCTAssertEqual(compacted[0].items[0].displayName, "Charlie")
        XCTAssertEqual(compacted[0].items[1].displayName, "BetaFolder")
        XCTAssertEqual(compacted[1].items[0].displayName, "Alpha")

        // Sort by name sorts both top-level entries and apps inside folders
        let sorted = store.sortPagesByName(sparsePages, capacityPerPage: 2)
        XCTAssertEqual(sorted.count, 2)
        XCTAssertEqual(sorted[0].items[0].displayName, "Alpha")
        XCTAssertEqual(sorted[0].items[1].displayName, "BetaFolder")
        XCTAssertEqual(sorted[1].items[0].displayName, "Charlie")
        if case .folder(let sortedFolder) = sorted[0].items[1] {
            XCTAssertEqual(sortedFolder.apps.map(\.name), ["Bravo", "Delta"])
        } else {
            XCTFail("Expected sorted folder")
        }
    }
}
