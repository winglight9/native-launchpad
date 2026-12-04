# NativeLaunchpad 项目记录

## 总体要求

- 保持原生 macOS Launchpad 交互质感与布局持久化能力。
- **打开与退出速度必须快于 macOS 原版 Launchpad**，点击、翻页、进入/退出文件夹、拖拽整理全程保持高帧率零卡顿。
- 每次核心改动后需通过 `swift test`、Release 编译（`scripts/build_app.sh`）并更新本机 `/Applications/Launchpad.app` 验证。

---

## 更新记录

### 2026-12-04 · 极速进出场重构 & 拖拽/抖动修复

- **窗口进出场下沉至 Core Animation**：
  - `LaunchpadWindowController` 使用纯 AppKit `containerView` 包裹 `NSHostingView`（初始化时预热 `layoutSubtreeIfNeeded()`），在动画期间开启 `shouldRasterize = true` 单纹理光栅化，使用 `CABasicAnimation` + Expo-out 曲线驱动：打开 **130ms**、普通退出 **110ms**、点击启动应用退出 **100ms**，支持任意时刻打断并从 `layer.presentation()` 平滑衔接。
  - 目录变更检查 `refreshAppsIfChanged` 延后至入场后 300ms 静默执行（并带 15s 节流），不抢占首帧。
- **热键与触发角零多余延迟**：
  - `HotKeyManager` 回调改用 `MainActor.assumeIsolated` 同步触发。
  - `HotCornerManager` 轮询降至 `25ms`，触发停留阈值降至 `35ms`。
- **渲染树隔离与轻量材质**：
  - `IconCache` 改为分批（16 个/批）合并提交及 16ms 防抖 flush，移除父容器对 `IconCache` 的 `@ObservedObject` 订阅，仅保留 `AppThumbnailImage` 订阅。
  - `WallpaperService` 增加多屏缓存（上限 6 条）并在启动时 `preloadAllScreens()`，壁纸层增加 `.drawingGroup(opaque: true)`。
  - 从 `LaunchpadViewModel` 拆出 `LaunchpadSwipeState` 与 `LaunchpadDragOverlayState`；`PagedCarouselView` 仅渲染当前页及左右相邻页；缓存搜索结果 `cachedSearchResults`。
  - 移除打开文件夹时主网格的实时 `.blur(radius: 12)`（改为缩放 `0.94` + 淡化 `0.26`）与文件夹小图标上的实时 `.ultraThinMaterial`。
  - 触控板翻页改为位移（`72pt`）OR 速度（`380pt/s`）双阈值判断；统一文件夹内图标手势为单一 `DragGesture(minimumDistance: 0)`。
- **抖动恢复 & 拖拽叠放合并修复**：
  - `JiggleEffect` 拆为条件挂载的 `ActiveJiggleModifier`，关闭抖动时直接卸载修饰器归零；`LaunchpadTileView` 增加 `pressedEntryId` 校验与拖拽结束重置。
  - `LaunchpadViewModel` 为边缘重排增加 `110ms` 防抖，扩大中心合并半径至 `min(cellW, cellH) * 0.36`、悬停高亮 `120ms`，并在 `endDrag()` 兜底 `mergeCandidateId`。

---

## 踩坑与关键结论

1. **全屏窗口进出场不要依赖 SwiftUI 状态动画**：SwiftUI 默认 `spring` 落定时间长且每帧易触发整树合成；改用外层 `NSView` + `CALayer` 光栅化 `CABasicAnimation` 才能稳定跑满 120fps 且实现 100–130ms 极速开关。
2. **避免对大面积网格做实时动态模糊**：打开文件夹时对几百个图标节点做 `.blur(radius: 12)`、或在网格多文件夹图标上使用 `.ultraThinMaterial` 会严重拖慢 GPU 离屏采样。
3. **Core Animation `repeatForever` 动画需条件卸载**：在同一节点上切换 `.repeatForever` 布尔值容易在退出编辑或格子复用后残留旋转，条件分支挂载/卸载修饰器可 100% 归零。
4. **拖拽重排与叠放合并互斥**：穿过目标格子边缘时如果立即踢走目标图标，就永远无法触发叠放合并；边缘重排必须做短防抖（约 110ms），中心合并区放宽并支持快拖松手兜底。
