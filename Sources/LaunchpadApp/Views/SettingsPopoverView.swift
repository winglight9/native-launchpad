import LaunchpadCore
import SwiftUI

struct SettingsPopoverView: View {
    @ObservedObject var viewModel: LaunchpadViewModel

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture {
                    viewModel.showSettings = false
                }

            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("启动台设置")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Button {
                        viewModel.showSettings = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                }

                Divider().overlay(.white.opacity(0.2))

                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("每页列数")
                            .foregroundStyle(.white.opacity(0.9))
                        Spacer()
                        Stepper(
                            "\(viewModel.settings.columns) 列",
                            value: Binding(
                                get: { viewModel.settings.columns },
                                set: { val in viewModel.updateSettings { $0.columns = min(max(val, 5), 10) } }
                            ),
                            in: 5...10
                        )
                        .foregroundStyle(.white)
                    }

                    HStack {
                        Text("每页行数")
                            .foregroundStyle(.white.opacity(0.9))
                        Spacer()
                        Stepper(
                            "\(viewModel.settings.rows) 行",
                            value: Binding(
                                get: { viewModel.settings.rows },
                                set: { val in viewModel.updateSettings { $0.rows = min(max(val, 4), 7) } }
                            ),
                            in: 4...7
                        )
                        .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("图标缩放")
                                .foregroundStyle(.white.opacity(0.9))
                            Spacer()
                            Text(String(format: "%.0f%%", viewModel.settings.iconScale * 100))
                                .foregroundStyle(.white.opacity(0.7))
                                .monospacedDigit()
                        }
                        Slider(
                            value: Binding(
                                get: { viewModel.settings.iconScale },
                                set: { val in viewModel.updateSettings { $0.iconScale = val } }
                            ),
                            in: 0.8...1.25,
                            step: 0.05
                        )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("背景暗化")
                                .foregroundStyle(.white.opacity(0.9))
                            Spacer()
                            Text(String(format: "%.0f%%", viewModel.settings.dimWallpaper * 100))
                                .foregroundStyle(.white.opacity(0.7))
                                .monospacedDigit()
                        }
                        Slider(
                            value: Binding(
                                get: { viewModel.settings.dimWallpaper },
                                set: { val in viewModel.updateSettings { $0.dimWallpaper = val } }
                            ),
                            in: 0.0...0.7,
                            step: 0.04
                        )
                    }

                    HStack {
                        Text("全局快捷键")
                            .foregroundStyle(.white.opacity(0.9))
                        Spacer()
                        Picker("", selection: Binding(
                            get: { viewModel.settings.hotKey },
                            set: { val in viewModel.updateSettings { $0.hotKey = val } }
                        )) {
                            ForEach(HotKeyOption.allCases) { option in
                                Text(option.displayName).tag(option)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }

                    Toggle(
                        "启用 F4 键启动",
                        isOn: Binding(
                            get: { viewModel.settings.enableF4Shortcut },
                            set: { val in viewModel.updateSettings { $0.enableF4Shortcut = val } }
                        )
                    )
                    .foregroundStyle(.white.opacity(0.9))

                    HStack {
                        Text("触发角启动")
                            .foregroundStyle(.white.opacity(0.9))
                        Spacer()
                        Picker("", selection: Binding(
                            get: { viewModel.settings.hotCorner },
                            set: { val in viewModel.updateSettings { $0.hotCorner = val } }
                        )) {
                            ForEach(HotCornerOption.allCases) { option in
                                Text(option.displayName).tag(option)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }

                    Toggle(
                        "在程序坞显示图标",
                        isOn: Binding(
                            get: { viewModel.settings.showDockIcon },
                            set: { val in viewModel.updateSettings { $0.showDockIcon = val } }
                        )
                    )
                    .foregroundStyle(.white.opacity(0.9))
                }

                Divider().overlay(.white.opacity(0.2))

                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Button("一键重排（填满空位）") {
                            viewModel.compactPages()
                        }
                        .buttonStyle(.bordered)
                        .tint(.accentColor)

                        Button("按名称排序") {
                            viewModel.sortByNameAndCompact()
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)

                        Spacer()
                    }

                    HStack(spacing: 10) {
                        Button("重新扫描应用") {
                            viewModel.reloadApps()
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)

                        Button("重置默认布局") {
                            viewModel.resetLayout()
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)

                        Spacer()

                        Button("退出启动台") {
                            NSApp.terminate(nil)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    }
                }
            }
            .padding(24)
            .frame(width: 420)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThickMaterial)
                    .environment(\.colorScheme, .dark)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(.white.opacity(0.22), lineWidth: 1)
                    )
            )
            .shadow(color: .black.opacity(0.32), radius: 18, y: 8)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }
}
