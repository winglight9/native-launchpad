import LaunchpadCore
import SwiftUI

struct PageGridView: View {
    let pageIndex: Int
    let entries: [LaunchpadEntry]
    let gridWidth: CGFloat
    let gridHeight: CGFloat
    @ObservedObject var viewModel: LaunchpadViewModel
    let iconCache: IconCache

    var body: some View {
        let cols = viewModel.settings.columns
        let rows = viewModel.settings.rows
        let scale = viewModel.settings.iconScale
        let cellWidth = gridWidth / CGFloat(cols)
        let cellHeight = gridHeight / CGFloat(rows)
        let baseIcon = min(cellWidth * 0.60, cellHeight * 0.62)
        let iconSize = min(max(64, baseIcon * scale), 132)

        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<cols, id: \.self) { col in
                        let idx = row * cols + col
                        if idx < entries.count {
                            let entry = entries[idx]
                            LaunchpadTileView(
                                entry: entry,
                                pageIndex: pageIndex,
                                itemIndex: idx,
                                iconSize: iconSize,
                                cellSize: CGSize(width: cellWidth, height: cellHeight),
                                viewModel: viewModel,
                                iconCache: iconCache,
                                isSelected: viewModel.currentPage == pageIndex && viewModel.selectedIndex == idx
                            )
                        } else {
                            Color.clear
                                .frame(width: cellWidth, height: cellHeight)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    viewModel.handleBackgroundTap()
                                }
                        }
                    }
                }
            }
        }
        .frame(width: gridWidth, height: gridHeight, alignment: .top)
    }
}

struct LaunchpadTileView: View {
    let entry: LaunchpadEntry
    let pageIndex: Int
    let itemIndex: Int
    let iconSize: CGFloat
    let cellSize: CGSize
    @ObservedObject var viewModel: LaunchpadViewModel
    let iconCache: IconCache
    let isSelected: Bool

    @State private var isHovered = false
    @State private var isPointerDown = false
    @State private var pressedEntryId: String?
    @State private var isDraggingTile = false
    @State private var didFireLongPress = false
    @State private var longPressTask: Task<Void, Never>?

    private var isBeingDragged: Bool {
        viewModel.activeDraggedEntry?.id == entry.id
    }

    private var isMergeTarget: Bool {
        viewModel.dragHoverTargetId == entry.id && viewModel.dragHoverFolderMerge
    }

    private var isMultiSelected: Bool {
        if case .app(let app) = entry {
            return viewModel.selectedAppIds.contains(app.id)
        }
        return false
    }

    var body: some View {
        let tightWidth = min(cellSize.width - 14, iconSize + 24)
        let tightHeight = min(cellSize.height - 8, iconSize + 34)
        let isJigglingNow = viewModel.isJiggleMode && viewModel.currentPage == pageIndex

        ZStack {
            // Empty gap inside cell exits jiggle / multi-select / Launchpad
            Color.clear
                .frame(width: cellSize.width, height: cellSize.height)
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.handleBackgroundTap()
                }

            // Tight interactive tile area (icon + label)
            VStack(spacing: 6) {
                ZStack {
                    iconContent
                        .scaleEffect(isMergeTarget ? 1.14 : ((isPointerDown && pressedEntryId == entry.id) ? 0.93 : (isHovered ? 1.04 : 1.0)))
                        .overlay(
                            RoundedRectangle(cornerRadius: iconSize * 0.24, style: .continuous)
                                .strokeBorder(.white.opacity(isMergeTarget ? 0.85 : 0.0), lineWidth: 2.5)
                                .padding(-6)
                        )
                        .animation(.easeOut(duration: 0.14), value: isHovered)
                        .animation(.easeOut(duration: 0.08), value: isPointerDown)
                        .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isMergeTarget)
                        .overlay(alignment: .topTrailing) {
                            if viewModel.isMultiSelectMode, case .app = entry {
                                ZStack {
                                    Circle()
                                        .fill(isMultiSelected ? Color.accentColor : Color.black.opacity(0.45))
                                        .overlay(
                                            Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5)
                                        )
                                    if isMultiSelected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(width: 26, height: 26)
                                .shadow(color: .black.opacity(0.22), radius: 2.5, y: 1)
                                .offset(x: 8, y: -8)
                            }
                        }
                }
                .frame(width: iconSize, height: iconSize)

                Text(entry.displayName)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black.opacity(0.48), radius: 1.5, x: 0, y: 1)
                    .frame(width: max(84, tightWidth - 6), height: 22, alignment: .top)
            }
            .frame(width: tightWidth, height: tightHeight)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isMultiSelected ? Color.accentColor.opacity(0.28) : .white.opacity(isSelected ? 0.18 : 0.0))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isMultiSelected ? Color.accentColor.opacity(0.85) : .clear, lineWidth: 1.5)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onHover { hovering in
                isHovered = hovering
            }
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("launchpad"))
                    .onChanged { value in
                        if !isPointerDown {
                            isPointerDown = true
                            pressedEntryId = entry.id
                            isDraggingTile = false
                            didFireLongPress = false
                            longPressTask?.cancel()
                            longPressTask = Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(480))
                                guard !Task.isCancelled,
                                      isPointerDown,
                                      pressedEntryId == entry.id,
                                      !isDraggingTile,
                                      !viewModel.isMultiSelectMode else { return }
                                didFireLongPress = true
                                viewModel.enterJiggleMode()
                            }
                        }

                        let dist = hypot(value.translation.width, value.translation.height)
                        if dist >= 8 && !viewModel.isMultiSelectMode {
                            longPressTask?.cancel()
                            longPressTask = nil
                            if !isDraggingTile {
                                isDraggingTile = true
                                viewModel.beginDrag(
                                    source: .page(pageIndex: pageIndex, entryId: entry.id),
                                    entry: entry,
                                    location: value.location
                                )
                            } else {
                                viewModel.updateDrag(
                                    location: value.location,
                                    containerWidth: viewModel.containerSize.width
                                )
                            }
                        }
                    }
                    .onEnded { value in
                        longPressTask?.cancel()
                        longPressTask = nil
                        let wasDragging = isDraggingTile
                        let firedLongPress = didFireLongPress
                        let releaseDist = hypot(value.translation.width, value.translation.height)
                        isPointerDown = false
                        pressedEntryId = nil
                        isDraggingTile = false
                        didFireLongPress = false

                        if wasDragging {
                            viewModel.endDrag()
                        } else if !firedLongPress && releaseDist < max(cellSize.width, cellSize.height) * 0.6 {
                            handleTileTap()
                        }
                    }
            )
            .contextMenu {
                switch entry {
                case .app(let app):
                    Button("打开“\(app.name)”") {
                        viewModel.launch(app)
                    }
                    Button("在访达中显示") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
                    }
                    Divider()
                    Button(viewModel.isMultiSelectMode ? "取消/选中此应用" : "多选应用") {
                        viewModel.toggleAppSelection(app)
                    }
                    Button(viewModel.isJiggleMode ? "退出编辑模式" : "整理图标") {
                        if viewModel.isJiggleMode {
                            viewModel.isJiggleMode = false
                        } else {
                            viewModel.enterJiggleMode()
                        }
                    }
                    if !app.isSystemApp {
                        Button("移到废纸篓", role: .destructive) {
                            viewModel.pendingDeleteApp = app
                        }
                    }
                case .folder(let folder):
                    Button("打开文件夹") {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            viewModel.openFolderId = folder.id
                        }
                    }
                    Button(viewModel.isJiggleMode ? "退出编辑模式" : "整理图标") {
                        if viewModel.isJiggleMode {
                            viewModel.isJiggleMode = false
                        } else {
                            viewModel.enterJiggleMode()
                        }
                    }
                }
            }

            // Delete badge placed above gesture view so clicks on × always win
            if isJigglingNow, case .app(let app) = entry, !app.isSystemApp {
                DeleteBadgeButton {
                    viewModel.pendingDeleteApp = app
                }
                .offset(x: -iconSize / 2 + 4, y: -(iconSize + 28) / 2 + 4)
            }
        }
        .frame(width: cellSize.width, height: cellSize.height)
        .opacity(isBeingDragged ? 0.15 : 1.0)
        .modifier(JiggleEffect(isActive: isJigglingNow, seed: itemIndex))
        .onChange(of: viewModel.activeDragSource) { _, source in
            if source == nil {
                longPressTask?.cancel()
                longPressTask = nil
                isPointerDown = false
                pressedEntryId = nil
                isDraggingTile = false
                didFireLongPress = false
            }
        }
    }

    private func handleTileTap() {
        if NSEvent.modifierFlags.contains(.command) || viewModel.isMultiSelectMode {
            if case .app(let app) = entry {
                viewModel.toggleAppSelection(app)
            }
            return
        }
        if viewModel.isJiggleMode {
            if case .folder(let folder) = entry {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    viewModel.openFolderId = folder.id
                }
            }
            return
        }
        switch entry {
        case .app(let app):
            viewModel.launch(app)
        case .folder(let folder):
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                viewModel.openFolderId = folder.id
            }
        }
    }

    @ViewBuilder
    private var iconContent: some View {
        switch entry {
        case .app(let app):
            AppThumbnailImage(path: app.path, size: iconSize, iconCache: iconCache)
                .shadow(color: .black.opacity(0.16), radius: 3, y: 1.5)
        case .folder(let folder):
            FolderIconView(folder: folder, size: iconSize, iconCache: iconCache)
        }
    }
}

struct JiggleEffect: ViewModifier {
    let isActive: Bool
    let seed: Int

    @ViewBuilder
    func body(content: Content) -> some View {
        if isActive {
            content.modifier(ActiveJiggleModifier(seed: seed))
        } else {
            content.rotationEffect(.degrees(0))
        }
    }
}

private struct ActiveJiggleModifier: ViewModifier {
    let seed: Int
    @State private var isWiggling = false

    private var amplitude: Double {
        seed.isMultiple(of: 2) ? 1.15 : -1.15
    }

    private var duration: Double {
        0.125 + Double(seed % 5) * 0.008
    }

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(isWiggling ? amplitude : -amplitude))
            .onAppear {
                withAnimation(.easeInOut(duration: duration).repeatForever(autoreverses: true)) {
                    isWiggling = true
                }
            }
    }
}

struct DeleteBadgeButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(isHovered ? Color.red.opacity(0.92) : Color.black.opacity(0.82))
                    .overlay(
                        Circle().strokeBorder(.white.opacity(0.85), lineWidth: 1.5)
                    )
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 28, height: 28)
            .shadow(color: .black.opacity(0.28), radius: 2.5, y: 1)
            .scaleEffect(isHovered ? 1.15 : 1.0)
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
