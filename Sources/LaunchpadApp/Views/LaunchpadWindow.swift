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
    private let containerView: NSView
    private let viewModel: LaunchpadViewModel
    private let wallpaperService: WallpaperService

    private var keyMonitor: Any?
    private var flagsMonitor: Any?
    private var scrollMonitor: Any?
    nonisolated(unsafe) private var deactivateObserver: NSObjectProtocol?

    private(set) var isVisible: Bool = false
    private var transitionGeneration: Int = 0
    private var postShowRefreshTask: Task<Void, Never>?
    private var optionHeldStart: Date?
    private var didFlipDuringScrollGesture: Bool = false
    private var isHorizontalSwipeLocked: Bool = false
    private var accumulatedSwipeX: CGFloat = 0
    private var lastScrollEventTime: TimeInterval = 0
    private var swipeVelocityX: CGFloat = 0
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

        let containerView = NSView(frame: NSRect(origin: .zero, size: frame.size))
        containerView.wantsLayer = true
        containerView.autoresizingMask = [.width, .height]
        containerView.layer?.backgroundColor = NSColor.clear.cgColor
        containerView.layer?.opacity = 0

        let hostingView = NSHostingView(rootView: LaunchpadRootView(viewModel: viewModel, wallpaperService: wallpaperService))
        hostingView.frame = containerView.bounds
        hostingView.autoresizingMask = [.width, .height]
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        containerView.addSubview(hostingView)
        hostingView.layoutSubtreeIfNeeded()

        panel.contentView = containerView

        self.panel = panel
        self.containerView = containerView
        super.init()

        self.viewModel.onDismiss = { [weak self] in
            self?.hide(forAppLaunch: false)
        }
        self.viewModel.onLaunchDismiss = { [weak self] in
            self?.hide(forAppLaunch: true)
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
                self.hide(forAppLaunch: false)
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
            hide(forAppLaunch: false)
        } else {
            show()
        }
    }

    func show() {
        guard !isVisible else { return }

        postShowRefreshTask?.cancel()
        postShowRefreshTask = nil
        transitionGeneration &+= 1
        let gen = transitionGeneration

        let targetScreen = NSScreen.screens.first {
            NSMouseInRect(NSEvent.mouseLocation, $0.frame, false)
        } ?? NSScreen.main ?? NSScreen.screens.first

        if let targetScreen {
            if panel.frame != targetScreen.frame {
                panel.setFrame(targetScreen.frame, display: false)
            }
            wallpaperService.updateWallpaper(for: targetScreen)
            let bottomInset = max(targetScreen.visibleFrame.minY - targetScreen.frame.minY, 0)
            let resolvedInset: CGFloat = bottomInset > 0 ? bottomInset : 76
            if viewModel.dockBottomInset != resolvedInset {
                viewModel.dockBottomInset = resolvedInset
            }
        }

        let wasOrderedIn = panel.isVisible
        if !wasOrderedIn {
            viewModel.resetTransientStateIfNeeded()
        }

        isVisible = true
        panel.alphaValue = 1.0
        NSApp.presentationOptions = [.autoHideMenuBar]
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)

        installMonitors()

        if let layer = containerView.layer {
            let boundsSize = containerView.bounds.size
            let startOpacity: Float = wasOrderedIn ? (layer.presentation()?.opacity ?? layer.opacity) : 0.0
            let startTransform: CATransform3D = wasOrderedIn
                ? (layer.presentation()?.transform ?? layer.transform)
                : centeredScaleTransform(1.045, size: boundsSize)

            layer.removeAllAnimations()
            layer.rasterizationScale = panel.backingScaleFactor
            layer.shouldRasterize = true

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.opacity = 1.0
            layer.transform = CATransform3DIdentity
            CATransaction.commit()

            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.transitionGeneration == gen, self.isVisible else { return }
                    self.containerView.layer?.shouldRasterize = false
                }
            }

            let timing = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
            let duration: CFTimeInterval = 0.13

            let opacityAnim = CABasicAnimation(keyPath: "opacity")
            opacityAnim.fromValue = startOpacity
            opacityAnim.toValue = Float(1.0)
            opacityAnim.duration = duration
            opacityAnim.timingFunction = timing

            let transformAnim = CABasicAnimation(keyPath: "transform")
            transformAnim.fromValue = NSValue(caTransform3D: startTransform)
            transformAnim.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            transformAnim.duration = duration
            transformAnim.timingFunction = timing

            layer.add(opacityAnim, forKey: "launchpad.show.opacity")
            layer.add(transformAnim, forKey: "launchpad.show.transform")
            CATransaction.commit()
        }

        postShowRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled, self.transitionGeneration == gen, self.isVisible else { return }
            self.viewModel.refreshAppsIfChanged(force: false)
        }
    }

    func hide(forAppLaunch: Bool = false) {
        guard isVisible else { return }

        postShowRefreshTask?.cancel()
        postShowRefreshTask = nil
        transitionGeneration &+= 1
        let gen = transitionGeneration

        isVisible = false
        removeMonitors()

        if viewModel.activeDragSource != nil {
            viewModel.endDrag()
        }

        guard let layer = containerView.layer else {
            NSApp.presentationOptions = []
            panel.orderOut(nil)
            viewModel.resetTransientStateIfNeeded()
            return
        }

        let boundsSize = containerView.bounds.size
        let startOpacity = layer.presentation()?.opacity ?? layer.opacity
        let startTransform = layer.presentation()?.transform ?? layer.transform
        let targetScale: CGFloat = forAppLaunch ? 1.06 : 1.035
        let targetTransform = centeredScaleTransform(targetScale, size: boundsSize)
        let duration: CFTimeInterval = forAppLaunch ? 0.10 : 0.11

        layer.removeAllAnimations()
        layer.rasterizationScale = panel.backingScaleFactor
        layer.shouldRasterize = true

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = 0.0
        layer.transform = targetTransform
        CATransaction.commit()

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.transitionGeneration == gen, !self.isVisible else { return }
                if let layer = self.containerView.layer {
                    layer.shouldRasterize = false
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    layer.transform = CATransform3DIdentity
                    layer.opacity = 0.0
                    CATransaction.commit()
                }
                NSApp.presentationOptions = []
                self.panel.orderOut(nil)
                self.viewModel.resetTransientStateIfNeeded()
            }
        }

        let timing = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)

        let opacityAnim = CABasicAnimation(keyPath: "opacity")
        opacityAnim.fromValue = startOpacity
        opacityAnim.toValue = Float(0.0)
        opacityAnim.duration = duration
        opacityAnim.timingFunction = timing

        let transformAnim = CABasicAnimation(keyPath: "transform")
        transformAnim.fromValue = NSValue(caTransform3D: startTransform)
        transformAnim.toValue = NSValue(caTransform3D: targetTransform)
        transformAnim.duration = duration
        transformAnim.timingFunction = timing

        layer.add(opacityAnim, forKey: "launchpad.hide.opacity")
        layer.add(transformAnim, forKey: "launchpad.hide.transform")
        CATransaction.commit()
    }

    private func centeredScaleTransform(_ scale: CGFloat, size: CGSize) -> CATransform3D {
        let cx = size.width * 0.5
        let cy = size.height * 0.5
        var t = CATransform3DIdentity
        t = CATransform3DTranslate(t, cx, cy, 0)
        t = CATransform3DScale(t, scale, scale, 1.0)
        t = CATransform3DTranslate(t, -cx, -cy, 0)
        return t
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
            swipeVelocityX = 0
            lastScrollEventTime = event.timestamp
            didFlipDuringScrollGesture = false
            isHorizontalSwipeLocked = false
        case .changed:
            guard !didFlipDuringScrollGesture else { return }
            if !isHorizontalSwipeLocked {
                guard abs(dx) >= abs(dy) * 0.7 || abs(dx) > 2 else { return }
                isHorizontalSwipeLocked = true
            }
            let delta = dx * 1.35
            let dt = max(0.004, event.timestamp - lastScrollEventTime)
            lastScrollEventTime = event.timestamp
            let instantVelocity = delta / dt
            swipeVelocityX = swipeVelocityX * 0.6 + instantVelocity * 0.4

            accumulatedSwipeX += delta
            let maxOffset = panel.frame.width * 0.45
            if (viewModel.currentPage == 0 && accumulatedSwipeX > 0) ||
                (viewModel.currentPage == viewModel.pages.count - 1 && accumulatedSwipeX < 0) {
                viewModel.swipeState.offset = accumulatedSwipeX * 0.24
            } else {
                viewModel.swipeState.offset = min(max(-maxOffset, accumulatedSwipeX), maxOffset)
            }
        case .ended, .cancelled:
            let distanceThreshold: CGFloat = 72
            let velocityThreshold: CGFloat = 380
            let shouldNext = (accumulatedSwipeX < -distanceThreshold || (swipeVelocityX < -velocityThreshold && accumulatedSwipeX < -16))
                && viewModel.currentPage < viewModel.pages.count - 1
            let shouldPrev = (accumulatedSwipeX > distanceThreshold || (swipeVelocityX > velocityThreshold && accumulatedSwipeX > 16))
                && viewModel.currentPage > 0

            if shouldNext {
                didFlipDuringScrollGesture = true
                viewModel.goToPage(viewModel.currentPage + 1)
            } else if shouldPrev {
                didFlipDuringScrollGesture = true
                viewModel.goToPage(viewModel.currentPage - 1)
            } else if viewModel.swipeState.offset != 0 {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    viewModel.swipeState.offset = 0
                }
            }
            accumulatedSwipeX = 0
            swipeVelocityX = 0
            isHorizontalSwipeLocked = false
        default:
            break
        }
    }
}
