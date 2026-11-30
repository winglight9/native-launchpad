import SwiftUI

struct SearchBarView: View {
    @Binding var text: String
    @Binding var isFocused: Bool
    let isJiggleMode: Bool
    let isMultiSelectMode: Bool
    let onToggleJiggle: () -> Void
    let onToggleMultiSelect: () -> Void
    let onCompactPages: () -> Void
    let onSortByName: () -> Void
    let onOpenSettings: () -> Void
    let onRescan: () -> Void
    let onResetLayout: () -> Void
    let onQuit: () -> Void

    @FocusState private var fieldFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))

            TextField("", text: $text, prompt: Text("搜索应用程序").foregroundStyle(.white.opacity(0.68)))
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, weight: .regular))
                .foregroundStyle(.white)
                .focused($fieldFocused)
                .frame(maxWidth: .infinity, alignment: .leading)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .buttonStyle(.plain)
            }

            Menu {
                Button(isJiggleMode ? "完成编辑" : "整理 / 卸载图标") {
                    onToggleJiggle()
                }
                Button(isMultiSelectMode ? "退出多选" : "多选与批量操作") {
                    onToggleMultiSelect()
                }
                Button("一键重排（填满空位）") {
                    onCompactPages()
                }
                Button("按名称排序重排") {
                    onSortByName()
                }
                Button("启动台设置…") {
                    onOpenSettings()
                }
                Button("重新扫描应用") {
                    onRescan()
                }
                Divider()
                Button("重置默认布局") {
                    onResetLayout()
                }
                Divider()
                Button("退出启动台") {
                    onQuit()
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(.white.opacity(0.78))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 13)
        .frame(width: 264, height: 34)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .overlay(
                    Capsule()
                        .fill(.white.opacity(0.08))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.42), .white.opacity(0.16)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.0
                        )
                )
        )
        .shadow(color: .black.opacity(0.12), radius: 4, y: 1.5)
        .onTapGesture {
            fieldFocused = true
        }
        .onChange(of: isFocused) { _, newValue in
            if newValue != fieldFocused {
                fieldFocused = newValue
            }
        }
        .onChange(of: fieldFocused) { _, newValue in
            if newValue != isFocused {
                isFocused = newValue
            }
        }
    }
}
