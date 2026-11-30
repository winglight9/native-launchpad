# 原生启动台（Native Launchpad）

1:1 复刻 macOS 经典全屏启动台，适用于 macOS 14.0+（重点适配 macOS 26 Tahoe / macOS 27 Golden Gate）。

- **官网与在线预览**：https://launchpad.886366.xyz
- **安装包下载**：[Releases · Launchpad-1.0.0-macOS.dmg](https://github.com/winglight9/native-launchpad/releases/latest/download/Launchpad-1.0.0-macOS.dmg)

## 功能特性

- **经典全屏界面**：全屏桌面壁纸实时模糊 + 分页网格（默认 7×5）+ 底部可点击分页圆点。
- **即打即搜与拼音搜索**：打开后直接打字即可搜索，支持中文名称、英文名、全拼（如 `weixin`）及拼音首字母（如 `wx`）。
- **触控板平滑翻页**：双指左右轻扫平滑跟手翻页，支持方向键导航、回车启动、Esc 逐层退出。
- **拖拽整理与文件夹**：长按图标或按住 `Option` 进入抖动编辑模式；拖拽图标排序、边缘悬停跨页、拖到另一图标上合并成文件夹（含 3×3 缩略图预览），打开文件夹可内联重命名或移出应用。
- **实时监听与卸载**：自动监听 `/Applications`、`/System/Applications` 等目录变化；编辑模式下非系统应用支持一键移到废纸篓。
- **程序坞集成与全局快捷键**：支持放入程序坞点击开关，默认全局快捷键 `⌥ Space`（可在设置中切换为 `⌃⌥ L`、`⌘⇧ L`、`F4` 或关闭），并支持屏幕触发角。

## 安装与使用

1. 前往 [Releases](https://github.com/winglight9/native-launchpad/releases/latest) 下载 `Launchpad-1.0.0-macOS.dmg` 并双击打开。
2. 将 `Launchpad.app` 拖入右侧 `/Applications`（应用程序）目录，然后把「启动台」拖到程序坞（Dock）固定位置，即可点击程序坞图标呼出启动台。
3. 首次打开如遇“无法验证开发者”提示，可在「系统设置 → 隐私与安全性」点击「仍要打开」，或执行：
   ```bash
   xattr -dr com.apple.quarantine /Applications/Launchpad.app
   ```
4. 右键启动台空白处或点击菜单栏九宫格图标，可打开**启动台设置**调整网格行列数、图标缩放、背景暗化与快捷键。

## 从源码构建

```bash
swift test
./scripts/build_app.sh      # 仅构建 Launchpad.app
./scripts/build_dmg.sh      # 构建并打包 Launchpad-1.0.0-macOS.dmg
```
