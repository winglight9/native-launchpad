import AppKit
import Combine
import Foundation
import LaunchpadCore
import SwiftUI

public enum DragSource: Equatable {
    case page(pageIndex: Int, entryId: String)
    case folder(folderId: UUID, appId: String)
}

@MainActor
public final class LaunchpadSwipeState: ObservableObject {
    @Published public var offset: CGFloat = 0

    public init() {}
}

@MainActor
public final class LaunchpadDragOverlayState: ObservableObject {
    @Published public var location: CGPoint = .zero
    @Published public var draggedEntry: LaunchpadEntry?

    public init() {}
}

@MainActor
public final class LaunchpadViewModel: ObservableObject {
    @Published public var pages: [LaunchpadPage] = [] {
        didSet {
            if !searchText.isEmpty {
                rebuildSearchResults()
            }
        }
    }
    @Published public var currentPage: Int = 0
    @Published public var searchText: String = "" {
        didSet {
            rebuildSearchResults()
            if !searchText.isEmpty {
                openFolderId = nil
                selectedIndex = cachedSearchResults.isEmpty ? nil : 0
            } else {
                selectedIndex = nil
            }
        }
    }
    @Published public private(set) var cachedSearchResults: [AppItem] = []
    @Published public var openFolderId: UUID?
    @Published public var isJiggleMode: Bool = false
    @Published public var isMultiSelectMode: Bool = false
    @Published public var selectedAppIds: Set<String> = []
    @Published public var selectedIndex: Int?
    @Published public var settings: LaunchpadSettings
    @Published public var pendingDeleteApp: AppItem?
    @Published public var deleteErrorMessage: String?
    @Published public var pendingBatchDeleteApps: [AppItem] = []
    @Published public var showSettings: Bool = false
    public var lastEnteredJiggleAt: Date?

    public let swipeState = LaunchpadSwipeState()
    public let dragOverlayState = LaunchpadDragOverlayState()
    @Published public var dockBottomInset: CGFloat = 80

    // Drag & Drop state (global "launchpad" coordinate space)
    @Published public var activeDragSource: DragSource?
    @Published public var activeDraggedEntry: LaunchpadEntry?
    @Published public var dragHoverTargetId: String?
    @Published public var dragHoverFolderMerge: Bool = false
    @Published public var isSearchFocused: Bool = false

    public var onDismiss: (() -> Void)?
    public var onLaunchDismiss: (() -> Void)?
    public var onSettingsChanged: ((LaunchpadSettings) -> Void)?

    private let scanner: AppScanner
    private let layoutStore: LayoutStore
    private let iconCache: IconCache
    private var discoveredApps: [AppItem] = []
    private var lastRefreshCheckAt: Date = .distantPast

    // Map entry id -> frame in "launchpad" coordinate space for folder hit-testing
    public var itemFrames: [String: CGRect] = [:]
    public var folderCardFrame: CGRect = .zero
    public var gridRect: CGRect = .zero
    public var containerSize: CGSize = CGSize(width: 1440, height: 900)

    private var edgeFlipTask: Task<Void, Never>?
    private var lastEdgeDirection: Int = 0
    private var mergeHoverTask: Task<Void, Never>?
    private var mergeCandidateId: String?
    private var reorderTask: Task<Void, Never>?
    private var pendingReorderSlot: Int?

    public init(
        scanner: AppScanner = AppScanner(),
        layoutStore: LayoutStore = LayoutStore(),
        iconCache: IconCache = .shared
    ) {
        self.scanner = scanner
        self.layoutStore = layoutStore
        self.iconCache = iconCache
        self.settings = layoutStore.load()?.settings ?? LaunchpadSettings()
        reloadApps()
        startWatchingApps()
    }

    deinit {
        scanner.stopWatching()
    }

    public var openFolder: FolderItem? {
        guard let openFolderId else { return nil }
        for page in pages {
            for entry in page.items {
                if case .folder(let folder) = entry, folder.id == openFolderId {
                    return folder
                }
            }
        }
        return nil
    }

    public var allApps: [AppItem] {
        var result: [AppItem] = []
        for page in pages {
            for entry in page.items {
                switch entry {
                case .app(let app):
                    result.append(app)
                case .folder(let folder):
                    result.append(contentsOf: folder.apps)
                }
            }
        }
        return result
    }

    public var searchResults: [AppItem] {
        cachedSearchResults
    }

    private func rebuildSearchResults() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            if !cachedSearchResults.isEmpty {
                cachedSearchResults = []
            }
            return
        }
        let lowerQuery = query.lowercased()
        cachedSearchResults = allApps
            .filter { PinyinHelper.matches(query: query, app: $0) }
            .sorted { a, b in
                let aStarts = a.name.lowercased().hasPrefix(lowerQuery)
                let bStarts = b.name.lowercased().hasPrefix(lowerQuery)
                if aStarts != bStarts {
                    return aStarts
                }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
    }

    public func reloadApps() {
        let apps = scanner.scan()
        self.discoveredApps = apps
        let persisted = layoutStore.load()
        var needsMigrationSave = false
        if var persistedSettings = persisted?.settings {
            let ver = persisted?.version ?? 1
            if ver < 2 {
                if persistedSettings.columns == 7 {
                    persistedSettings.columns = 8
                }
                if persistedSettings.dimWallpaper >= 0.11 {
                    persistedSettings.dimWallpaper = 0.08
                }
                needsMigrationSave = true
            }
            if ver < 3 {
                persistedSettings.enableF4Shortcut = true
                persistedSettings.hotCorner = .bottomLeft
                needsMigrationSave = true
            }
            self.settings = persistedSettings
        }
        self.pages = layoutStore.reconcile(
            discoveredApps: apps,
            persisted: persisted,
            capacityPerPage: settings.capacityPerPage
        )
        clampCurrentPage()
        if needsMigrationSave {
            saveLayout()
        }
        iconCache.preload(paths: apps.map(\.path))
    }

    public func refreshAppsIfChanged(force: Bool = false) {
        let now = Date()
        if !force && now.timeIntervalSince(lastRefreshCheckAt) < 15 {
            return
        }
        lastRefreshCheckAt = now
        let scanner = self.scanner
        Task.detached(priority: .userInitiated) {
            let freshApps = scanner.scan()
            await MainActor.run { [weak self] in
                guard let self else { return }
                let oldPaths = Set(self.discoveredApps.map(\.path))
                let newPaths = Set(freshApps.map(\.path))
                let oldNames = self.discoveredApps.map(\.name)
                let newNames = freshApps.map(\.name)
                guard oldPaths != newPaths || oldNames != newNames else { return }

                // Persist current in-memory arrangement before reconciling new apps
                self.saveLayout()
                let persisted = self.layoutStore.load()
                self.discoveredApps = freshApps
                self.pages = self.layoutStore.reconcile(
                    discoveredApps: freshApps,
                    persisted: persisted,
                    capacityPerPage: self.settings.capacityPerPage
                )
                self.clampCurrentPage()
                self.saveLayout()

                let addedPaths = Array(newPaths.subtracting(oldPaths))
                if !addedPaths.isEmpty {
                    self.iconCache.preload(paths: addedPaths)
                }
            }
        }
    }

    public func compactPages() {
        pages = layoutStore.compactPages(pages, capacityPerPage: settings.capacityPerPage)
        clampCurrentPage()
        saveLayout()
    }

    public func sortByNameAndCompact() {
        pages = layoutStore.sortPagesByName(pages, capacityPerPage: settings.capacityPerPage)
        currentPage = 0
        openFolderId = nil
        saveLayout()
    }

    public func resetLayout() {
        let apps = scanner.scan()
        self.discoveredApps = apps
        self.pages = layoutStore.buildDefaultPages(
            from: apps,
            capacityPerPage: settings.capacityPerPage
        )
        self.currentPage = 0
        self.openFolderId = nil
        self.isJiggleMode = false
        saveLayout()
    }

    private func startWatchingApps() {
        scanner.startWatching { [weak self] in
            Task { @MainActor in
                self?.refreshAppsIfChanged(force: true)
            }
        }
    }

    public func updateSettings(_ update: (inout LaunchpadSettings) -> Void) {
        let oldSettings = settings
        var updated = settings
        update(&updated)
        guard updated != oldSettings else { return }

        settings = updated
        if updated.capacityPerPage != oldSettings.capacityPerPage {
            pages = layoutStore.compactPages(pages, capacityPerPage: updated.capacityPerPage)
            clampCurrentPage()
        }
        saveLayout()
        onSettingsChanged?(updated)
    }

    public func launch(_ app: AppItem) {
        let url = URL(fileURLWithPath: app.path)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
        (onLaunchDismiss ?? onDismiss)?()
    }

    public func resetTransientStateIfNeeded() {
        if !searchText.isEmpty { searchText = "" }
        if openFolderId != nil { openFolderId = nil }
        if isJiggleMode { isJiggleMode = false }
        if isMultiSelectMode { isMultiSelectMode = false }
        if !selectedAppIds.isEmpty { selectedAppIds.removeAll() }
        if !pendingBatchDeleteApps.isEmpty { pendingBatchDeleteApps = [] }
        if selectedIndex != nil { selectedIndex = nil }
        if showSettings { showSettings = false }
        if pendingDeleteApp != nil { pendingDeleteApp = nil }
        if swipeState.offset != 0 { swipeState.offset = 0 }
    }

    public func goToPage(_ index: Int) {
        guard !pages.isEmpty else { return }
        let clamped = min(max(0, index), pages.count - 1)
        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
            currentPage = clamped
            swipeState.offset = 0
        }
        selectedIndex = nil
    }

    public func nextPage() {
        if currentPage < pages.count - 1 {
            goToPage(currentPage + 1)
        }
    }

    public func previousPage() {
        if currentPage > 0 {
            goToPage(currentPage - 1)
        }
    }

    public func renameFolder(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        for pIdx in pages.indices {
            for eIdx in pages[pIdx].items.indices {
                if case .folder(var folder) = pages[pIdx].items[eIdx], folder.id == id {
                    folder.name = trimmed
                    pages[pIdx].items[eIdx] = .folder(folder)
                    saveLayout()
                    return
                }
            }
        }
    }

    public var allFolders: [FolderItem] {
        pages.flatMap { page in
            page.items.compactMap { entry in
                if case .folder(let folder) = entry { return folder }
                return nil
            }
        }
    }

    public var selectedApps: [AppItem] {
        allApps.filter { selectedAppIds.contains($0.id) }
    }

    public var deletableSelectedApps: [AppItem] {
        selectedApps.filter { !$0.isSystemApp }
    }

    public func enterJiggleMode() {
        isMultiSelectMode = false
        selectedAppIds.removeAll()
        isJiggleMode = true
        lastEnteredJiggleAt = Date()
    }

    public func toggleMultiSelectMode() {
        if isMultiSelectMode {
            exitMultiSelectMode()
        } else {
            isJiggleMode = false
            openFolderId = nil
            isMultiSelectMode = true
        }
    }

    public func toggleAppSelection(_ app: AppItem) {
        isJiggleMode = false
        isMultiSelectMode = true
        if selectedAppIds.contains(app.id) {
            selectedAppIds.remove(app.id)
        } else {
            selectedAppIds.insert(app.id)
        }
    }

    public func selectAllOnCurrentPage() {
        guard pages.indices.contains(currentPage) else { return }
        isJiggleMode = false
        isMultiSelectMode = true
        for entry in pages[currentPage].items {
            if case .app(let app) = entry {
                selectedAppIds.insert(app.id)
            }
        }
    }

    public func exitMultiSelectMode() {
        isMultiSelectMode = false
        selectedAppIds.removeAll()
    }

    public func batchCreateFolderFromSelection() {
        let apps = selectedApps
        guard apps.count >= 2 else { return }
        let selectedPaths = Set(apps.map(\.path))
        for path in selectedPaths {
            removeAppFromPages(path: path)
        }
        let folderName = LayoutStore.suggestedFolderName(for: apps)
        let folder = FolderItem(name: folderName, apps: apps)
        insertEntry(.folder(folder), preferredPage: currentPage, at: nil)
        cleanupEmptyPages()
        exitMultiSelectMode()
        saveLayout()
    }

    public func batchMoveSelection(toFolderId: UUID) {
        let apps = selectedApps
        guard !apps.isEmpty else { return }
        let selectedPaths = Set(apps.map(\.path))
        for path in selectedPaths {
            removeAppFromPages(path: path)
        }
        guard let loc = findFolderLocation(id: toFolderId),
              case .folder(var folder) = pages[loc.page].items[loc.index] else {
            // Fallback if folder dissolved when removing its own apps
            let folderName = LayoutStore.suggestedFolderName(for: apps)
            insertEntry(.folder(FolderItem(id: toFolderId, name: folderName, apps: apps)), preferredPage: currentPage, at: nil)
            cleanupEmptyPages()
            exitMultiSelectMode()
            saveLayout()
            return
        }
        let existingPaths = Set(folder.apps.map(\.path))
        for app in apps where !existingPaths.contains(app.path) {
            folder.apps.append(app)
        }
        pages[loc.page].items[loc.index] = .folder(folder)
        cleanupEmptyPages()
        exitMultiSelectMode()
        saveLayout()
    }

    public func batchMoveSelection(toPageIndex: Int) {
        let apps = selectedApps
        guard !apps.isEmpty else { return }
        let selectedPaths = Set(apps.map(\.path))
        for path in selectedPaths {
            removeAppFromPages(path: path)
        }
        let targetPage = max(0, min(toPageIndex, pages.count))
        for app in apps {
            insertEntry(.app(app), preferredPage: targetPage, at: nil)
        }
        cleanupEmptyPages()
        currentPage = min(targetPage, max(0, pages.count - 1))
        exitMultiSelectMode()
        saveLayout()
    }

    public func batchTrashApps(_ apps: [AppItem]) {
        let deletable = apps.filter { !$0.isSystemApp }
        guard !deletable.isEmpty else {
            pendingBatchDeleteApps = []
            return
        }
        let (recycledPaths, lastError) = trashURLs(deletable.map { URL(fileURLWithPath: $0.path) })
        if !recycledPaths.isEmpty {
            for path in recycledPaths {
                removeAppFromPages(path: path)
            }
            exitMultiSelectMode()
            saveLayout()
        }
        if let lastError, recycledPaths.count < deletable.count {
            deleteErrorMessage = lastError.localizedDescription
        }
        pendingBatchDeleteApps = []
    }

    public func trashApp(_ app: AppItem) {
        guard !app.isSystemApp else { return }
        let url = URL(fileURLWithPath: app.path)
        let (recycledPaths, lastError) = trashURLs([url])
        if !recycledPaths.isEmpty {
            removeAppFromPages(path: app.path)
            saveLayout()
        } else if let lastError {
            deleteErrorMessage = "无法将“\(app.name)”移到废纸篓：\(lastError.localizedDescription)"
        }
        pendingDeleteApp = nil
    }

    private func trashURLs(_ urls: [URL]) -> (recycledPaths: [String], lastError: Error?) {
        var recycledPaths: [String] = []
        var lastError: Error?
        for url in urls {
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                recycledPaths.append(url.path)
            } catch {
                lastError = error
            }
        }
        return (recycledPaths, lastError)
    }

    public func moveAppOutOfFolder(folderId: UUID, app: AppItem) {
        guard let pageIdx = pages.firstIndex(where: { page in
            page.items.contains(where: {
                if case .folder(let f) = $0 { return f.id == folderId }
                return false
            })
        }) else { return }

        guard let entryIdx = pages[pageIdx].items.firstIndex(where: {
            if case .folder(let f) = $0 { return f.id == folderId }
            return false
        }) else { return }

        guard case .folder(var folder) = pages[pageIdx].items[entryIdx] else { return }
        folder.apps.removeAll { $0.id == app.id }

        if folder.apps.isEmpty {
            pages[pageIdx].items.remove(at: entryIdx)
            openFolderId = nil
        } else if folder.apps.count == 1 {
            // Dissolve single-item folder if desired or keep? Classic Launchpad keeps single-item folder unless emptied,
            // or dissolves when 0. Keeping until empty feels less surprising, except let's dissolve if empty.
            pages[pageIdx].items[entryIdx] = .folder(folder)
        } else {
            pages[pageIdx].items[entryIdx] = .folder(folder)
        }

        insertEntry(.app(app), preferredPage: currentPage, at: nil)
        openFolderId = nil
        cleanupEmptyPages()
        saveLayout()
    }

    // MARK: - Drag & Drop

    public func beginDrag(source: DragSource, entry: LaunchpadEntry, location: CGPoint) {
        if activeDragSource == nil {
            activeDragSource = source
            activeDraggedEntry = entry
            dragOverlayState.draggedEntry = entry
        }
        updateDrag(location: location, containerWidth: containerSize.width)
    }

    public func updateDrag(location: CGPoint, containerWidth: CGFloat) {
        dragOverlayState.location = location
        let effectiveWidth = containerWidth > 0 ? containerWidth : containerSize.width

        if case .folder = activeDragSource {
            if !folderCardFrame.isEmpty && !folderCardFrame.contains(location) {
                if case .folder(let folderId, let appId) = activeDragSource,
                   let app = openFolder?.apps.first(where: { $0.id == appId }) {
                    removeAppFromFolder(folderId: folderId, appId: appId)
                    openFolderId = nil
                    activeDragSource = .page(pageIndex: currentPage, entryId: "app:\(app.id)")
                    let updatedEntry = LaunchpadEntry.app(app)
                    activeDraggedEntry = updatedEntry
                    dragOverlayState.draggedEntry = updatedEntry
                    insertEntry(updatedEntry, preferredPage: currentPage, at: nil)
                }
            } else {
                cancelMergeHover()
                dragHoverTargetId = nil
                dragHoverFolderMerge = false
                return
            }
        }

        // Edge page flip when dragging near left/right edges
        let edgeMargin: CGFloat = 68
        if location.x < edgeMargin && currentPage > 0 {
            scheduleEdgeFlip(direction: -1)
        } else if location.x > effectiveWidth - edgeMargin {
            let canCreateNext = (pages.indices.contains(currentPage) && pages[currentPage].items.count > 1)
                || currentPage < pages.count - 1
            if canCreateNext {
                scheduleEdgeFlip(direction: 1)
            } else {
                cancelEdgeFlip()
            }
        } else {
            cancelEdgeFlip()
        }

        guard let draggedEntry = activeDraggedEntry,
              gridRect.width > 0, gridRect.height > 0 else {
            return
        }

        let cols = settings.columns
        let rows = settings.rows
        let cellW = gridRect.width / CGFloat(cols)
        let cellH = gridRect.height / CGFloat(rows)
        let col = min(max(0, Int(floor((location.x - gridRect.minX) / cellW))), cols - 1)
        let row = min(max(0, Int(floor((location.y - gridRect.minY) / cellH))), rows - 1)
        let slotIndex = row * cols + col

        let slotCenter = CGPoint(
            x: gridRect.minX + (CGFloat(col) + 0.5) * cellW,
            y: gridRect.minY + (CGFloat(row) + 0.5) * cellH
        )
        let distToCenter = hypot(location.x - slotCenter.x, location.y - slotCenter.y)
        let mergeRadius = min(cellW, cellH) * 0.36

        // Check folder merge dwell if hovering directly over another entry's center
        if pages.indices.contains(currentPage),
           slotIndex < pages[currentPage].items.count {
            let candidate = pages[currentPage].items[slotIndex]
            if candidate.id != draggedEntry.id,
               case .app = draggedEntry {
                if distToCenter <= mergeRadius {
                    cancelPendingReorder()
                    if mergeCandidateId != candidate.id {
                        scheduleMergeHover(candidateId: candidate.id)
                    }
                    return
                } else {
                    cancelMergeHover()
                    scheduleReorder(to: slotIndex, entryId: draggedEntry.id)
                    return
                }
            }
        }

        cancelMergeHover()
        cancelPendingReorder()
        performReorder(to: slotIndex, entryId: draggedEntry.id)
    }

    public func endDrag() {
        cancelEdgeFlip()
        cancelPendingReorder()
        let pendingMergeTargetId = dragHoverFolderMerge ? dragHoverTargetId : mergeCandidateId
        cancelMergeHover()
        defer {
            activeDragSource = nil
            activeDraggedEntry = nil
            dragOverlayState.draggedEntry = nil
            dragHoverTargetId = nil
            dragHoverFolderMerge = false
        }

        guard let source = activeDragSource, let draggedEntry = activeDraggedEntry else { return }

        if case .folder(let folderId, let appId) = source {
            reorderInsideFolder(folderId: folderId, appId: appId, location: dragOverlayState.location)
            saveLayout()
            return
        }

        if let targetId = pendingMergeTargetId,
           case .app(let draggedApp) = draggedEntry,
           let targetLoc = findEntryPageAndIndex(id: targetId) {
            let targetEntry = pages[targetLoc.page].items[targetLoc.index]
            switch targetEntry {
            case .app(let targetApp):
                removeEntryEverywhere(id: draggedEntry.id)
                if let refreshedTarget = findEntryPageAndIndex(id: targetEntry.id) {
                    let folderName = LayoutStore.suggestedFolderName(for: [targetApp, draggedApp])
                    let folder = FolderItem(name: folderName, apps: [targetApp, draggedApp])
                    pages[refreshedTarget.page].items[refreshedTarget.index] = .folder(folder)
                }
            case .folder(var folder):
                removeEntryEverywhere(id: draggedEntry.id)
                if let refreshedTarget = findEntryPageAndIndex(id: targetEntry.id) {
                    folder.apps.append(draggedApp)
                    pages[refreshedTarget.page].items[refreshedTarget.index] = .folder(folder)
                }
            }
        } else {
            ensureEntryOnCurrentPage(entry: draggedEntry)
        }

        cleanupEmptyPages()
        saveLayout()
    }

    private func scheduleReorder(to slotIndex: Int, entryId: String) {
        if pendingReorderSlot == slotIndex, reorderTask != nil {
            return
        }
        cancelPendingReorder()
        pendingReorderSlot = slotIndex
        reorderTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(110))
            guard !Task.isCancelled, self.pendingReorderSlot == slotIndex else { return }
            self.pendingReorderSlot = nil
            self.reorderTask = nil
            self.performReorder(to: slotIndex, entryId: entryId)
        }
    }

    private func cancelPendingReorder() {
        reorderTask?.cancel()
        reorderTask = nil
        pendingReorderSlot = nil
    }

    private func performReorder(to slotIndex: Int, entryId: String) {
        guard let draggedEntry = activeDraggedEntry, draggedEntry.id == entryId,
              let currentLoc = findEntryPageAndIndex(id: entryId) else { return }
        let currentItemsCount = pages.indices.contains(currentPage) ? pages[currentPage].items.count : 0
        let countAfterRemoval = currentLoc.page == currentPage ? max(0, currentItemsCount - 1) : currentItemsCount
        let destIndex = min(slotIndex, countAfterRemoval)

        if currentLoc.page != currentPage || currentLoc.index != destIndex {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                removeEntryEverywhere(id: entryId)
                insertEntry(draggedEntry, preferredPage: currentPage, at: destIndex)
            }
        }
    }

    private func scheduleMergeHover(candidateId: String) {
        cancelMergeHover()
        mergeCandidateId = candidateId
        mergeHoverTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, self.mergeCandidateId == candidateId else { return }
            self.dragHoverTargetId = candidateId
            self.dragHoverFolderMerge = true
        }
    }

    private func cancelMergeHover() {
        mergeHoverTask?.cancel()
        mergeHoverTask = nil
        mergeCandidateId = nil
        dragHoverTargetId = nil
        dragHoverFolderMerge = false
    }

    private func scheduleEdgeFlip(direction: Int) {
        if lastEdgeDirection == direction, edgeFlipTask != nil {
            return
        }
        cancelEdgeFlip()
        lastEdgeDirection = direction

        edgeFlipTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            if direction < 0 && self.currentPage > 0 {
                self.goToPage(self.currentPage - 1)
            } else if direction > 0 {
                if self.currentPage == self.pages.count - 1 {
                    self.pages.append(LaunchpadPage(items: []))
                }
                self.goToPage(self.currentPage + 1)
            }
            if let dragged = self.activeDraggedEntry {
                self.removeEntryEverywhere(id: dragged.id)
                self.insertEntry(dragged, preferredPage: self.currentPage, at: nil)
            }
            self.lastEdgeDirection = 0
            self.edgeFlipTask = nil
        }
    }

    private func cancelEdgeFlip() {
        edgeFlipTask?.cancel()
        edgeFlipTask = nil
        lastEdgeDirection = 0
    }

    private func reorderInsideFolder(folderId: UUID, appId: String, location: CGPoint) {
        guard let loc = findFolderLocation(id: folderId) else { return }
        guard case .folder(var folder) = pages[loc.page].items[loc.index],
              let fromIdx = folder.apps.firstIndex(where: { $0.id == appId }) else { return }

        var targetIdx = fromIdx
        for (idx, candidate) in folder.apps.enumerated() where candidate.id != appId {
            if let frame = itemFrames["folderApp:\(candidate.id)"], frame.contains(location) {
                targetIdx = idx
                break
            }
        }
        if targetIdx != fromIdx {
            let item = folder.apps.remove(at: fromIdx)
            folder.apps.insert(item, at: targetIdx)
            pages[loc.page].items[loc.index] = .folder(folder)
        }
    }

    private func ensureEntryOnCurrentPage(entry: LaunchpadEntry) {
        guard let loc = findEntryPageAndIndex(id: entry.id) else { return }
        if loc.page == currentPage { return }
        pages[loc.page].items.remove(at: loc.index)
        insertEntry(entry, preferredPage: currentPage, at: nil)
    }

    private func removeEntryEverywhere(id: String) {
        for pIdx in pages.indices {
            pages[pIdx].items.removeAll { $0.id == id }
        }
    }

    private func removeAppFromPages(path: String) {
        for pIdx in pages.indices {
            var updated: [LaunchpadEntry] = []
            for entry in pages[pIdx].items {
                switch entry {
                case .app(let app):
                    if app.path != path {
                        updated.append(.app(app))
                    }
                case .folder(var folder):
                    folder.apps.removeAll { $0.path == path }
                    if !folder.apps.isEmpty {
                        updated.append(.folder(folder))
                    } else if openFolderId == folder.id {
                        openFolderId = nil
                    }
                }
            }
            pages[pIdx].items = updated
        }
        cleanupEmptyPages()
    }

    private func removeAppFromFolder(folderId: UUID, appId: String) {
        guard let loc = findFolderLocation(id: folderId) else { return }
        guard case .folder(var folder) = pages[loc.page].items[loc.index] else { return }
        folder.apps.removeAll { $0.id == appId }
        if folder.apps.isEmpty {
            pages[loc.page].items.remove(at: loc.index)
        } else {
            pages[loc.page].items[loc.index] = .folder(folder)
        }
    }

    private func insertEntry(_ entry: LaunchpadEntry, preferredPage: Int, at index: Int?) {
        while pages.count <= preferredPage {
            pages.append(LaunchpadPage(items: []))
        }
        let capacity = settings.capacityPerPage
        let targetIdx = min(max(0, index ?? pages[preferredPage].items.count), pages[preferredPage].items.count)
        pages[preferredPage].items.insert(entry, at: targetIdx)

        // Cascade overflow to subsequent pages
        var cursor = preferredPage
        while cursor < pages.count && pages[cursor].items.count > capacity {
            let overflow = pages[cursor].items.removeLast()
            if cursor + 1 >= pages.count {
                pages.append(LaunchpadPage(items: []))
            }
            pages[cursor + 1].items.insert(overflow, at: 0)
            cursor += 1
        }
    }

    private func findEntryPageAndIndex(id: String) -> (page: Int, index: Int)? {
        for pIdx in pages.indices {
            if let eIdx = pages[pIdx].items.firstIndex(where: { $0.id == id }) {
                return (pIdx, eIdx)
            }
        }
        return nil
    }

    private func findFolderLocation(id: UUID) -> (page: Int, index: Int)? {
        for pIdx in pages.indices {
            for eIdx in pages[pIdx].items.indices {
                if case .folder(let folder) = pages[pIdx].items[eIdx], folder.id == id {
                    return (pIdx, eIdx)
                }
            }
        }
        return nil
    }

    private func cleanupEmptyPages() {
        pages.removeAll { $0.items.isEmpty }
        if pages.isEmpty {
            pages = [LaunchpadPage(items: [])]
        }
        clampCurrentPage()
    }

    private func clampCurrentPage() {
        if pages.isEmpty {
            currentPage = 0
        } else {
            currentPage = min(max(0, currentPage), pages.count - 1)
        }
    }

    public func saveLayout() {
        try? layoutStore.save(pages: pages, settings: settings)
    }

    // MARK: - Keyboard Navigation & Dismiss

    public func handleEscape() {
        if !pendingBatchDeleteApps.isEmpty {
            pendingBatchDeleteApps = []
            return
        }
        if pendingDeleteApp != nil {
            pendingDeleteApp = nil
            return
        }
        if showSettings {
            showSettings = false
            return
        }
        if isMultiSelectMode {
            exitMultiSelectMode()
            return
        }
        if isJiggleMode {
            isJiggleMode = false
            return
        }
        if openFolderId != nil {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                openFolderId = nil
            }
            return
        }
        if !searchText.isEmpty {
            searchText = ""
            return
        }
        onDismiss?()
    }

    public func handleBackgroundTap() {
        if showSettings {
            showSettings = false
            return
        }
        if isMultiSelectMode {
            exitMultiSelectMode()
            return
        }
        if isJiggleMode {
            isJiggleMode = false
            return
        }
        if openFolderId != nil {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                openFolderId = nil
            }
            return
        }
        onDismiss?()
    }

    public func handleKeyDown(_ event: NSEvent) -> Bool {
        // Ignore if editing text inside settings or folder title (except Escape)
        if event.keyCode == 53 { // Escape
            handleEscape()
            return true
        }

        // Cmd + , opens settings
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "," {
            showSettings.toggle()
            return true
        }

        if showSettings || pendingDeleteApp != nil {
            return false
        }

        // If first responder is a text field (e.g. folder rename or search bar), handle arrows/return specially
        let isEditingText = NSApp.keyWindow?.firstResponder is NSTextView

        switch event.keyCode {
        case 123: // Left arrow
            if !searchText.isEmpty {
                moveSelection(delta: -1, total: searchResults.count)
                return true
            } else if !isEditingText && openFolderId == nil {
                if let selectedIndex, selectedIndex > 0 {
                    self.selectedIndex = selectedIndex - 1
                } else {
                    previousPage()
                }
                return true
            }
        case 124: // Right arrow
            if !searchText.isEmpty {
                moveSelection(delta: 1, total: searchResults.count)
                return true
            } else if !isEditingText && openFolderId == nil {
                let count = pages.indices.contains(currentPage) ? pages[currentPage].items.count : 0
                if let selectedIndex, selectedIndex + 1 < count {
                    self.selectedIndex = selectedIndex + 1
                } else if selectedIndex == nil {
                    nextPage()
                }
                return true
            }
        case 125: // Down arrow
            let cols = settings.columns
            if !searchText.isEmpty {
                moveSelection(delta: cols, total: searchResults.count)
                return true
            } else if !isEditingText && openFolderId == nil {
                let count = pages.indices.contains(currentPage) ? pages[currentPage].items.count : 0
                moveSelection(delta: cols, total: count)
                return true
            }
        case 126: // Up arrow
            let cols = settings.columns
            if !searchText.isEmpty {
                moveSelection(delta: -cols, total: searchResults.count)
                return true
            } else if !isEditingText && openFolderId == nil {
                let count = pages.indices.contains(currentPage) ? pages[currentPage].items.count : 0
                moveSelection(delta: -cols, total: count)
                return true
            }
        case 36, 76: // Return / Enter
            if !searchText.isEmpty {
                let results = searchResults
                let idx = min(selectedIndex ?? 0, max(0, results.count - 1))
                if results.indices.contains(idx) {
                    launch(results[idx])
                    return true
                }
            } else if !isEditingText, openFolderId == nil,
                      pages.indices.contains(currentPage),
                      let idx = selectedIndex,
                      pages[currentPage].items.indices.contains(idx) {
                switch pages[currentPage].items[idx] {
                case .app(let app):
                    launch(app)
                case .folder(let folder):
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        openFolderId = folder.id
                    }
                }
                return true
            }
        default:
            break
        }

        // Direct typing to search when not already editing a folder name
        if !isEditingText,
           openFolderId == nil,
           !event.modifierFlags.contains(.command),
           !event.modifierFlags.contains(.control),
           !event.modifierFlags.contains(.option),
           let chars = event.characters,
           !chars.isEmpty,
           let scalar = chars.unicodeScalars.first,
           !CharacterSet.controlCharacters.contains(scalar),
           event.keyCode != 49 || !searchText.isEmpty {
            isSearchFocused = true
            searchText += chars
            return true
        }

        return false
    }

    private func moveSelection(delta: Int, total: Int) {
        guard total > 0 else {
            selectedIndex = nil
            return
        }
        guard let current = selectedIndex else {
            selectedIndex = delta >= 0 ? 0 : total - 1
            return
        }
        let next = min(max(0, current + delta), total - 1)
        selectedIndex = next
    }
}
