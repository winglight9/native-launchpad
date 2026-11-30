import AppKit
import LaunchpadCore
import SwiftUI

final class LaunchpadPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class LaunchpadWindowController: NSObject {
    private let panel: LaunchpadPanel
    private let viewModel: LaunchpadViewModel
    private let wallpaperService: WallpaperService

    private var keyMonitor: Any?
    private var flagsMonitor: Any?
    private var scrollMonitor: Any?
    nonisolated(unsafe) private var deactivateObserver: NSObjectProtocol?

    private(set) var isVisible: Bool = false
    private var isAnimating: Bool = false
    private var optionHeldStart: Date?
    private var didFlipDuringScrollGesture: Bool = false
    private var accumulatedSwipeX: CGFloat = 0
    private var lastDiscreteWheelFlipTime: Date = .distantPast

    init(viewModel: LaunchpadViewModel, wallpaperService: WallpaperService = .shared) {
        self.viewModel = viewModel
        self.wallpaperService = wallpaperService

        let screen = NSScreen.main ?? NSScreen.screens.first
        let frame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let panel = LaunchpadPanel(
            contentRect: frame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.animationBehavior = .none

        let hostingView = NSHostingView(rootView: LaunchpadRootView(viewModel: viewModel, wallpaperService: wallpaperService))
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hostingView

        self.panel = panel
        super.init()

        self.viewModel.onDismiss = { [weak self] in
            self?.hide()
        }

        deactivateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isVisible, !self.viewModel.showSettings, self.viewModel.pendingDeleteApp == nil else {
                    return
                }
                self.hide()
            }
        }
    }

    deinit {
        if let deactivateObserver {
            NotificationCenter.default.removeObserver(deactivateObserver)
        }
    }

    func toggle() {
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        guard !isVisible, !isAnimating else { return }
        let targetScreen = NSScreen.screens.first {
            NSMouseInRect(NSEvent.mouseLocation, $0.frame, false)
        } ?? NSScreen.main ?? NSScreen.screens.first

        if let targetScreen {
            panel.setFrame(targetScreen.frame, display: true)
            wallpaperService.updateWallpaper(for: targetScreen)
            let bottomInset = max(targetScreen.visibleFrame.minY - targetScreen.frame.minY, 0)
            viewModel.dockBottomInset = bottomInset > 0 ? bottomInset : 76
        }

        viewModel.refreshAppsIfChanged()

        viewModel.searchText = ""
        viewModel.openFolderId = nil
        viewModel.isJiggleMode = false
        viewModel.isMultiSelectMode = false
        viewModel.selectedAppIds.removeAll()
        viewModel.pendingBatchDeleteApps = []
        viewModel.selectedIndex = nil
        viewModel.swipeOffset = 0

        isVisible = true
        isAnimating = true

        panel.alphaValue = 0
        if let layer = panel.contentView?.layer {
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            layer.position = CGPoint(x: panel.frame.width / 2, y: panel.frame.height / 2)
            layer.transform = CATransform3DMakeScale(1.06, 1.06, 1.0)
        }

        NSApp.presentationOptions = [.autoHideMenuBar]
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1.0
            if let layer = panel.contentView?.layer {
                layer.transform = CATransform3DIdentity
            }
        } completionHandler: {
            Task { @MainActor in
                self.isAnimating = false
            }
        }

        installMonitors()
    }

    func hide() {
        guard isVisible, !isAnimating else { return }
        isAnimating = true
        removeMonitors()
        if viewModel.activeDragSource != nil {
            viewModel.endDrag()
        }
        viewModel.isJiggleMode = false
        viewModel.isMultiSelectMode = false
        viewModel.selectedAppIds.removeAll()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0.0
            if let layer = panel.contentView?.layer {
                layer.transform = CATransform3DMakeScale(1.04, 1.04, 1.0)
            }
        } completionHandler: {
            Task { @MainActor in
                NSApp.presentationOptions = []
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1.0
                if let layer = self.panel.contentView?.layer {
                    layer.transform = CATransform3DIdentity
                }
                self.isVisible = false
                self.isAnimating = false
                self.viewModel.showSettings = false
                self.viewModel.pendingDeleteApp = nil
                self.viewModel.pendingBatchDeleteApps = []
                self.viewModel.isJiggleMode = false
                self.viewModel.isMultiSelectMode = false
                self.viewModel.selectedAppIds.removeAll()
                self.viewModel.openFolderId = nil
                self.viewModel.searchText = ""
            }
        }
    }

    private func installMonitors() {
        removeMonitors()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            if self.viewModel.handleKeyDown(event) {
                return nil
            }
            return event
        }

        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self, self.isVisible else { return event }
            let optionOnly = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option
            if optionOnly {
                if self.optionHeldStart == nil {
                    self.optionHeldStart = Date()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(450))
                        if self.optionHeldStart != nil && self.isVisible && self.viewModel.searchText.isEmpty {
                            if self.viewModel.isJiggleMode {
                                self.viewModel.isJiggleMode = false
                            } else {
                                self.viewModel.enterJiggleMode()
                            }
                            self.optionHeldStart = nil
                        }
                    }
                }
            } else {
                self.optionHeldStart = nil
            }
            return event
        }

        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.isVisible else { return event }
            self.handleScrollWheel(event)
            return event
        }
    }

    private func removeMonitors() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let flagsMonitor {
            NSEvent.removeMonitor(flagsMonitor)
            self.flagsMonitor = nil
        }
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
    }

    private func handleScrollWheel(_ event: NSEvent) {
        guard viewModel.searchText.isEmpty,
              viewModel.openFolderId == nil,
              !viewModel.showSettings,
              viewModel.activeDragSource == nil else {
            return
        }

        // Ignore momentum phase after a gesture already flipped or ended
        if event.momentumPhase != [] {
            return
        }

        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY

        // Handle discrete mouse wheel (no precise deltas or no gesture phase)
        if !event.hasPreciseScrollingDeltas || event.phase == [] {
            let primary = abs(dy) >= abs(dx) ? dy : dx
            guard abs(primary) >= 0.4 else { return }
            let now = Date()
            guard now.timeIntervalSince(lastDiscreteWheelFlipTime) >= 0.26 else { return }
            if primary < 0 {
                viewModel.nextPage()
                lastDiscreteWheelFlipTime = now
            } else if primary > 0 {
                viewModel.previousPage()
                lastDiscreteWheelFlipTime = now
            }
            return
        }

        switch event.phase {
        case .began:
            accumulatedSwipeX = 0
            didFlipDuringScrollGesture = false
        case .changed:
            guard !didFlipDuringScrollGesture else { return }
            let delta = abs(dx) >= abs(dy) ? dx : dy
            accumulatedSwipeX += delta * 1.4
            let maxOffset = panel.frame.width * 0.45
            // Dampen at first/last page edges
            if (viewModel.currentPage == 0 && accumulatedSwipeX > 0) ||
                (viewModel.currentPage == viewModel.pages.count - 1 && accumulatedSwipeX < 0) {
                viewModel.swipeOffset = accumulatedSwipeX * 0.25
            } else {
                viewModel.swipeOffset = min(max(-maxOffset, accumulatedSwipeX), maxOffset)
            }
        case .ended, .cancelled:
            let threshold: CGFloat = 80
            if accumulatedSwipeX < -threshold && viewModel.currentPage < viewModel.pages.count - 1 {
                didFlipDuringScrollGesture = true
                viewModel.goToPage(viewModel.currentPage + 1)
            } else if accumulatedSwipeX > threshold && viewModel.currentPage > 0 {
                didFlipDuringScrollGesture = true
                viewModel.goToPage(viewModel.currentPage - 1)
            } else {
                withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.85)) {
                    viewModel.swipeOffset = 0
                }
            }
            accumulatedSwipeX = 0
        default:
            break
        }
    }
}
