import AppKit
import LaunchpadCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var viewModel: LaunchpadViewModel!
    private var windowController: LaunchpadWindowController!
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let vm = LaunchpadViewModel()
        self.viewModel = vm

        let policy: NSApplication.ActivationPolicy = vm.settings.showDockIcon ? .regular : .accessory
        NSApp.setActivationPolicy(policy)

        self.windowController = LaunchpadWindowController(viewModel: vm)
        WallpaperService.shared.preloadAllScreens()

        vm.onSettingsChanged = { [weak self] newSettings in
            guard let self else { return }
            let newPolicy: NSApplication.ActivationPolicy = newSettings.showDockIcon ? .regular : .accessory
            if NSApp.activationPolicy() != newPolicy {
                NSApp.setActivationPolicy(newPolicy)
            }
            HotKeyManager.shared.register(
                option: newSettings.hotKey,
                enableF4: newSettings.enableF4Shortcut
            ) { [weak self] in
                self?.windowController.toggle()
            }
            HotCornerManager.shared.start(corner: newSettings.hotCorner) { [weak self] in
                self?.windowController.toggle()
            }
        }

        HotKeyManager.shared.register(
            option: vm.settings.hotKey,
            enableF4: vm.settings.enableF4Shortcut
        ) { [weak self] in
            self?.windowController.toggle()
        }
        HotCornerManager.shared.start(corner: vm.settings.hotCorner) { [weak self] in
            self?.windowController.toggle()
        }

        setupStatusBarItem()
        windowController.show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowController.toggle()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        HotKeyManager.shared.unregister()
        HotCornerManager.shared.stop()
    }

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: "启动台")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "启动台"
        }

        let menu = NSMenu()
        let openItem = NSMenuItem(title: "打开 / 收起启动台", action: #selector(toggleLaunchpad), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let settingsItem = NSMenuItem(title: "启动台设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let rescanItem = NSMenuItem(title: "重新扫描应用", action: #selector(rescanApps), keyEquivalent: "r")
        rescanItem.target = self
        menu.addItem(rescanItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出启动台", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
    }

    @objc private func toggleLaunchpad() {
        windowController.toggle()
    }

    @objc private func openSettings() {
        if !windowController.isVisible {
            windowController.show()
        }
        viewModel.showSettings = true
    }

    @objc private func rescanApps() {
        viewModel.reloadApps()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
