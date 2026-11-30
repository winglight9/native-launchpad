import LaunchpadCore
import SwiftUI

struct FolderOverlayView: View {
    let folder: FolderItem
    let containerSize: CGSize
    @ObservedObject var viewModel: LaunchpadViewModel
    @ObservedObject var iconCache: IconCache

    @State private var isEditingTitle = false
    @State private var draftTitle = ""
    @FocusState private var titleFocused: Bool

    private var cardWidth: CGFloat {
        min(max(520, containerSize.width * 0.68), 860)
    }

    private var cardHeight: CGFloat {
        min(max(360, containerSize.height * 0.56), 580)
    }

    var body: some View {
        ZStack {
            // Dimmed backdrop; tapping outside closes folder
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    if isEditingTitle {
                        commitTitle()
                    } else {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            viewModel.openFolderId = nil
                        }
                    }
                }

            VStack(spacing: 20) {
                // Editable folder title above or inside top of card (classic Launchpad sits right above/top)
                if isEditingTitle {
                    TextField("文件夹名称", text: $draftTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .focused($titleFocused)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(.white.opacity(0.16))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(.white.opacity(0.35), lineWidth: 1)
                                )
                        )
                        .frame(maxWidth: 360)
                        .onSubmit {
                            commitTitle()
                        }
                } else {
                    Text(folder.name)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.32), radius: 3, y: 1)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            draftTitle = folder.name
                            isEditingTitle = true
                            titleFocused = true
                        }
                }

                // Translucent Folder Container
                let cols = min(max(4, min(7, folder.apps.count)), 7)
                let columns = Array(repeating: GridItem(.flexible(minimum: 90, maximum: 140), spacing: 14), count: cols)

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 22) {
                        ForEach(Array(folder.apps.enumerated()), id: \.element.id) { idx, app in
                            FolderAppItemView(
                                folder: folder,
                                app: app,
                                index: idx,
                                viewModel: viewModel,
                                iconCache: iconCache,
                                containerWidth: containerSize.width
                            )
                        }
                    }
                    .padding(32)
                }
                .frame(width: cardWidth, height: cardHeight)
                .background(
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .opacity(0.92)
                        .overlay(
                            RoundedRectangle(cornerRadius: 34, style: .continuous)
                                .fill(.white.opacity(0.12))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 34, style: .continuous)
                                .strokeBorder(.white.opacity(0.28), lineWidth: 1)
                        )
                )
                .shadow(color: .black.opacity(0.28), radius: 16, y: 8)
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear {
                                viewModel.folderCardFrame = geo.frame(in: .named("launchpad"))
                            }
                            .onChange(of: geo.frame(in: .named("launchpad"))) { _, newFrame in
                                viewModel.folderCardFrame = newFrame
                            }
                    }
                )
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.94)))
    }

    private func commitTitle() {
        viewModel.renameFolder(id: folder.id, newName: draftTitle)
        isEditingTitle = false
    }
}

private struct FolderAppItemView: View {
    let folder: FolderItem
    let app: AppItem
    let index: Int
    @ObservedObject var viewModel: LaunchpadViewModel
    @ObservedObject var iconCache: IconCache
    let containerWidth: CGFloat

    @State private var isHovered = false
    private let iconSize: CGFloat = 76

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                AppThumbnailImage(path: app.path, size: iconSize, iconCache: iconCache)
                    .shadow(color: .black.opacity(0.16), radius: 3, y: 1.5)
                    .scaleEffect(isHovered ? 1.05 : 1.0)
                    .animation(.easeOut(duration: 0.14), value: isHovered)

                if viewModel.isJiggleMode && !app.isSystemApp {
                    DeleteBadgeButton {
                        viewModel.pendingDeleteApp = app
                    }
                    .offset(x: -8, y: -8)
                }
            }

            Text(app.name)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .shadow(color: .black.opacity(0.48), radius: 1.5, y: 1)
                .frame(height: 32, alignment: .top)
        }
        .padding(6)
        .modifier(JiggleEffect(isActive: viewModel.isJiggleMode, seed: index))
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        viewModel.itemFrames["folderApp:\(app.id)"] = geo.frame(in: .named("launchpad"))
                    }
                    .onChange(of: geo.frame(in: .named("launchpad"))) { _, newFrame in
                        viewModel.itemFrames["folderApp:\(app.id)"] = newFrame
                    }
            }
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture {
            if let t = viewModel.lastEnteredJiggleAt, Date().timeIntervalSince(t) < 0.45 {
                return
            }
            if !viewModel.isJiggleMode {
                viewModel.launch(app)
            }
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5, maximumDistance: 12)
                .onEnded { _ in
                    viewModel.enterJiggleMode()
                }
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .named("launchpad"))
                .onChanged { value in
                    if viewModel.activeDragSource == nil {
                        viewModel.beginDrag(
                            source: .folder(folderId: folder.id, appId: app.id),
                            entry: .app(app),
                            location: value.location
                        )
                    } else {
                        viewModel.updateDrag(location: value.location, containerWidth: containerWidth)
                    }
                }
                .onEnded { _ in
                    viewModel.endDrag()
                }
        )
        .contextMenu {
            Button("打开“\(app.name)”") {
                viewModel.launch(app)
            }
            Button("移出文件夹") {
                viewModel.moveAppOutOfFolder(folderId: folder.id, app: app)
            }
            Button("在访达中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)])
            }
            if !app.isSystemApp {
                Divider()
                Button("移到废纸篓", role: .destructive) {
                    viewModel.pendingDeleteApp = app
                }
            }
        }
    }
}
