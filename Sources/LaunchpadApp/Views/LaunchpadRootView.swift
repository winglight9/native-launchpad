import AppKit
import LaunchpadCore
import SwiftUI

struct LaunchpadRootView: View {
    @ObservedObject var viewModel: LaunchpadViewModel
    @ObservedObject var wallpaperService: WallpaperService
    private let iconCache = IconCache.shared

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let horizontalInset = max(72, size.width * 0.125)
            let gridWidth = max(520, size.width - horizontalInset * 2)
            let topReserved: CGFloat = 92
            let dockClearance = viewModel.dockBottomInset
            let pageDotsHeight: CGFloat = 28
            let bottomReserved = dockClearance + pageDotsHeight + 12
            let gridHeight = max(320, size.height - topReserved - bottomReserved)

            ZStack {
                // 1. Blurred desktop wallpaper + dark scrim
                wallpaperBackground(size: size)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.handleBackgroundTap()
                    }

                // 2. Main Launchpad Layout
                VStack(spacing: 0) {
                    ZStack {
                        SearchBarView(
                            text: $viewModel.searchText,
                            isFocused: $viewModel.isSearchFocused,
                            isJiggleMode: viewModel.isJiggleMode,
                            isMultiSelectMode: viewModel.isMultiSelectMode,
                            onToggleJiggle: {
                                if viewModel.isJiggleMode {
                                    viewModel.isJiggleMode = false
                                } else {
                                    viewModel.enterJiggleMode()
                                }
                            },
                            onToggleMultiSelect: { viewModel.toggleMultiSelectMode() },
                            onCompactPages: { viewModel.compactPages() },
                            onSortByName: { viewModel.sortByNameAndCompact() },
                            onOpenSettings: { viewModel.showSettings = true },
                            onRescan: { viewModel.reloadApps() },
                            onResetLayout: { viewModel.resetLayout() },
                            onQuit: { NSApp.terminate(nil) }
                        )

                        if viewModel.isJiggleMode {
                            HStack(spacing: 10) {
                                Spacer()
                                HStack(spacing: 10) {
                                    Text("点击 × 卸载应用，拖拽整理图标")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(.white.opacity(0.85))
                                    Button("完成") {
                                        viewModel.isJiggleMode = false
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule()
                                        .fill(.ultraThinMaterial)
                                        .environment(\.colorScheme, .dark)
                                        .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 1))
                                )
                            }
                            .padding(.trailing, horizontalInset)
                        }
                    }
                    .padding(.top, 34)
                    .padding(.bottom, 24)

                    if !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        searchResultsView(gridWidth: gridWidth, gridHeight: gridHeight)
                    } else {
                        PagedCarouselView(
                            screenWidth: size.width,
                            gridWidth: gridWidth,
                            gridHeight: gridHeight,
                            viewModel: viewModel,
                            swipeState: viewModel.swipeState,
                            iconCache: iconCache
                        )
                    }

                    // Bottom page indicator dots clearly above Dock
                    if viewModel.searchText.isEmpty {
                        pageIndicator
                            .frame(height: pageDotsHeight)
                    } else {
                        Spacer()
                            .frame(height: pageDotsHeight)
                    }

                    Spacer()
                        .frame(height: dockClearance + 12)
                }
                .frame(width: size.width, height: size.height, alignment: .top)
                .scaleEffect(viewModel.openFolder != nil ? 0.94 : 1.0)
                .opacity(viewModel.openFolder != nil ? 0.26 : 1.0)
                .animation(.spring(response: 0.22, dampingFraction: 0.88), value: viewModel.openFolderId)
                .alert(
                    "确定要删除这 \(viewModel.pendingBatchDeleteApps.count) 个应用吗？",
                    isPresented: Binding(
                        get: { !viewModel.pendingBatchDeleteApps.isEmpty },
                        set: { if !$0 { viewModel.pendingBatchDeleteApps = [] } }
                    )
                ) {
                    Button("移到废纸篓", role: .destructive) {
                        viewModel.batchTrashApps(viewModel.pendingBatchDeleteApps)
                    }
                    Button("取消", role: .cancel) {
                        viewModel.pendingBatchDeleteApps = []
                    }
                } message: {
                    Text("所选的非系统应用程序将被移到废纸篓。")
                }

                // 3. Batch Action Bar in Multi-Select Mode
                if viewModel.isMultiSelectMode && viewModel.openFolder == nil {
                    VStack {
                        Spacer()
                        batchActionBar
                            .padding(.bottom, dockClearance + pageDotsHeight + 18)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // 4. Open Folder Overlay
                if let folder = viewModel.openFolder {
                    FolderOverlayView(
                        folder: folder,
                        containerSize: size,
                        viewModel: viewModel,
                        iconCache: iconCache
                    )
                }

                // 4. Floating Drag Preview
                DragPreviewOverlayView(
                    dragOverlayState: viewModel.dragOverlayState,
                    iconCache: iconCache
                )

                // 5. Settings Panel
                if viewModel.showSettings {
                    SettingsPopoverView(viewModel: viewModel)
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: "launchpad")
            .onAppear {
                viewModel.containerSize = size
                viewModel.gridRect = CGRect(x: horizontalInset, y: topReserved, width: gridWidth, height: gridHeight)
            }
            .onChange(of: size) { _, newSize in
                let hInset = max(72, newSize.width * 0.125)
                let gWidth = max(520, newSize.width - hInset * 2)
                let gHeight = max(320, newSize.height - topReserved - bottomReserved)
                viewModel.containerSize = newSize
                viewModel.gridRect = CGRect(x: hInset, y: topReserved, width: gWidth, height: gHeight)
            }
            .onChange(of: viewModel.dockBottomInset) { _, newInset in
                let bReserved = newInset + pageDotsHeight + 12
                let gHeight = max(320, size.height - topReserved - bReserved)
                viewModel.gridRect = CGRect(x: horizontalInset, y: topReserved, width: gridWidth, height: gHeight)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                viewModel.handleBackgroundTap()
            }
            .contextMenu {
                Button(viewModel.isJiggleMode ? "完成编辑" : "整理 / 卸载图标") {
                    if viewModel.isJiggleMode {
                        viewModel.isJiggleMode = false
                    } else {
                        viewModel.enterJiggleMode()
                    }
                }
                Button(viewModel.isMultiSelectMode ? "退出多选" : "多选与批量操作") {
                    viewModel.toggleMultiSelectMode()
                }
                Button("一键重排（填满空位）") {
                    viewModel.compactPages()
                }
                Button("按名称排序重排") {
                    viewModel.sortByNameAndCompact()
                }
                Button("启动台设置…") {
                    viewModel.showSettings = true
                }
                Button("重新扫描应用") {
                    viewModel.reloadApps()
                }
                Divider()
                Button("重置默认布局") {
                    viewModel.resetLayout()
                }
                Divider()
                Button("退出启动台") {
                    NSApp.terminate(nil)
                }
            }
            .alert(
                item: $viewModel.pendingDeleteApp
            ) { app in
                Alert(
                    title: Text("确定要删除“\(app.name)”吗？"),
                    message: Text("该应用程序将被移到废纸篓。系统自带应用不可删除。"),
                    primaryButton: .destructive(Text("移到废纸篓")) {
                        viewModel.trashApp(app)
                    },
                    secondaryButton: .cancel(Text("取消"))
                )
            }
            .alert(
                "删除失败",
                isPresented: Binding(
                    get: { viewModel.deleteErrorMessage != nil },
                    set: { if !$0 { viewModel.deleteErrorMessage = nil } }
                )
            ) {
                Button("好", role: .cancel) {
                    viewModel.deleteErrorMessage = nil
                }
            } message: {
                Text(viewModel.deleteErrorMessage ?? "")
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func wallpaperBackground(size: CGSize) -> some View {
        ZStack {
            if let blurred = wallpaperService.blurredWallpaper {
                Image(nsImage: blurred)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.10, green: 0.12, blue: 0.18),
                        Color(red: 0.16, green: 0.18, blue: 0.26)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            Color.black.opacity(viewModel.settings.dimWallpaper)
        }
        .drawingGroup(opaque: true)
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func searchResultsView(gridWidth: CGFloat, gridHeight: CGFloat) -> some View {
        let results = viewModel.cachedSearchResults
        if results.isEmpty {
            VStack(spacing: 12) {
                Spacer()
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(.white.opacity(0.45))
                Text("未找到“\(viewModel.searchText)”")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                Spacer()
            }
            .frame(width: gridWidth, height: gridHeight)
        } else {
            let cols = viewModel.settings.columns
            let columns = Array(repeating: GridItem(.flexible(minimum: 90, maximum: 180), spacing: 0), count: cols)
            let cellWidth = gridWidth / CGFloat(cols)
            let cellHeight = gridHeight / CGFloat(viewModel.settings.rows)
            let iconSize = min(max(64, min(cellWidth * 0.60, cellHeight * 0.62) * viewModel.settings.iconScale), 132)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { idx, app in
                        SearchAppTileView(
                            app: app,
                            iconSize: iconSize,
                            cellSize: CGSize(width: cellWidth, height: cellHeight),
                            isSelected: viewModel.selectedIndex == idx,
                            viewModel: viewModel,
                            iconCache: iconCache
                        )
                    }
                }
                .frame(width: gridWidth)
            }
            .frame(width: gridWidth, height: gridHeight)
        }
    }

    private var batchActionBar: some View {
        let selectedCount = viewModel.selectedAppIds.count
        let deletables = viewModel.deletableSelectedApps
        let folders = viewModel.allFolders

        return HStack(spacing: 12) {
            Text("已选 \(selectedCount) 项")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .monospacedDigit()

            Divider()
                .frame(height: 16)
                .overlay(.white.opacity(0.25))

            Button("全选本页") {
                viewModel.selectAllOnCurrentPage()
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.9))

            Button("新建文件夹") {
                viewModel.batchCreateFolderFromSelection()
            }
            .buttonStyle(.plain)
            .foregroundStyle(selectedCount >= 2 ? .white : .white.opacity(0.4))
            .disabled(selectedCount < 2)

            if !folders.isEmpty {
                Menu("移至文件夹") {
                    ForEach(folders) { folder in
                        Button(folder.name) {
                            viewModel.batchMoveSelection(toFolderId: folder.id)
                        }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .foregroundStyle(selectedCount > 0 ? .white : .white.opacity(0.4))
                .disabled(selectedCount == 0)
            }

            Menu("移至页面") {
                ForEach(0..<viewModel.pages.count, id: \.self) { idx in
                    Button("第 \(idx + 1) 页") {
                        viewModel.batchMoveSelection(toPageIndex: idx)
                    }
                }
                Divider()
                Button("新建第 \(viewModel.pages.count + 1) 页") {
                    viewModel.batchMoveSelection(toPageIndex: viewModel.pages.count)
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .foregroundStyle(selectedCount > 0 ? .white : .white.opacity(0.4))
            .disabled(selectedCount == 0)

            Button("卸载") {
                viewModel.pendingBatchDeleteApps = deletables
            }
            .buttonStyle(.plain)
            .foregroundStyle(deletables.isEmpty ? .red.opacity(0.4) : .red)
            .disabled(deletables.isEmpty)

            Divider()
                .frame(height: 16)
                .overlay(.white.opacity(0.25))

            Button("完成") {
                viewModel.exitMultiSelectMode()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(
            Capsule()
                .fill(.ultraThickMaterial)
                .environment(\.colorScheme, .dark)
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.4), .white.opacity(0.15)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                )
        )
        .shadow(color: .black.opacity(0.24), radius: 10, y: 4)
    }

    private var pageIndicator: some View {
        HStack(spacing: 9) {
            ForEach(0..<viewModel.pages.count, id: \.self) { idx in
                Circle()
                    .fill(.white.opacity(idx == viewModel.currentPage ? 0.96 : 0.36))
                    .frame(width: 7, height: 7)
                    .contentShape(Rectangle().inset(by: -6))
                    .onTapGesture {
                        viewModel.goToPage(idx)
                    }
            }
        }
    }

}

private struct PagedCarouselView: View {
    let screenWidth: CGFloat
    let gridWidth: CGFloat
    let gridHeight: CGFloat
    @ObservedObject var viewModel: LaunchpadViewModel
    @ObservedObject var swipeState: LaunchpadSwipeState
    let iconCache: IconCache

    var body: some View {
        let pageCount = max(1, viewModel.pages.count)
        let offset = -CGFloat(viewModel.currentPage) * screenWidth + swipeState.offset

        HStack(spacing: 0) {
            ForEach(Array(viewModel.pages.enumerated()), id: \.element.id) { idx, page in
                if abs(idx - viewModel.currentPage) <= 1 {
                    PageGridView(
                        pageIndex: idx,
                        entries: page.items,
                        gridWidth: gridWidth,
                        gridHeight: gridHeight,
                        viewModel: viewModel,
                        iconCache: iconCache
                    )
                    .frame(width: screenWidth, height: gridHeight, alignment: .top)
                } else {
                    Color.clear
                        .frame(width: screenWidth, height: gridHeight)
                }
            }
        }
        .frame(width: screenWidth * CGFloat(pageCount), height: gridHeight, alignment: .leading)
        .offset(x: offset)
        .frame(width: screenWidth, height: gridHeight, alignment: .leading)
        .clipped()
    }
}

private struct DragPreviewOverlayView: View {
    @ObservedObject var dragOverlayState: LaunchpadDragOverlayState
    let iconCache: IconCache

    var body: some View {
        if let entry = dragOverlayState.draggedEntry {
            let size: CGFloat = 92
            Group {
                switch entry {
                case .app(let app):
                    AppThumbnailImage(path: app.path, size: size, iconCache: iconCache)
                case .folder(let folder):
                    FolderIconView(folder: folder, size: size, iconCache: iconCache)
                }
            }
            .scaleEffect(1.12)
            .shadow(color: .black.opacity(0.28), radius: 8, y: 4)
            .position(dragOverlayState.location)
            .allowsHitTesting(false)
        }
    }
}

private struct SearchAppTileView: View {
    let app: AppItem
    let iconSize: CGFloat
    let cellSize: CGSize
    let isSelected: Bool
    @ObservedObject var viewModel: LaunchpadViewModel
    let iconCache: IconCache
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 6) {
            AppThumbnailImage(path: app.path, size: iconSize, iconCache: iconCache)
                .shadow(color: .black.opacity(0.16), radius: 3, y: 1.5)
                .scaleEffect(isHovered ? 1.05 : 1.0)
                .animation(.easeOut(duration: 0.14), value: isHovered)

            Text(app.name)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .truncationMode(.tail)
                .multilineTextAlignment(.center)
                .shadow(color: .black.opacity(0.48), radius: 1.5, x: 0, y: 1)
                .frame(width: max(92, cellSize.width - 10), height: 22, alignment: .top)
        }
        .frame(width: cellSize.width, height: cellSize.height)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.white.opacity(isSelected ? 0.2 : 0.0))
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture {
            viewModel.launch(app)
        }
        .contextMenu {
            Button("打开“\(app.name)”") {
                viewModel.launch(app)
            }
            Button("在访达中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
            }
        }
    }
}
