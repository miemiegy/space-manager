import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let tracker = SpaceWindowTracker()
    private let detector = MissionControlDetector()
    private let switcher = SpaceSwitcher()
    private var overlayController: OverlayPanelController?
    private var isEnabled = true
    private var isManualPreview = false
    private var cachedSnapshot: [SpaceItem] = []
    private var refreshTimer: Timer?

    private var toggleMenuItem: NSMenuItem?
    private var previewMenuItem: NSMenuItem?
    private var positionMenuItem: NSMenuItem?
    private var minimizedMenuItem: NSMenuItem?
    private var launchAtLoginMenuItem: NSMenuItem?
    private var accessibilityMenuItem: NSMenuItem?

    private let positionDefaultsKey = "overlayPosition"
    private let includeMinimizedDefaultsKey = "includeMinimizedWindows"
    private var includeMinimizedWindows = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        includeMinimizedWindows = UserDefaults.standard.bool(forKey: includeMinimizedDefaultsKey)

        let controller = OverlayPanelController()
        if let saved = UserDefaults.standard.string(forKey: positionDefaultsKey),
           let pos = OverlayPosition(rawValue: saved) {
            controller.position = pos
        } else {
            controller.position = .top
        }
        controller.onSelectSpace = { [weak self] space in
            guard let self else { return }
            let allSpaces = self.cachedSnapshot
            self.isManualPreview = false
            self.previewMenuItem?.title = "手动预览悬浮条"
            self.detector.markManualExit()
            self.overlayController?.hide(immediate: true)
            self.switcher.switchToSpace(space, allSpaces: allSpaces)
        }
        controller.onSelectApp = { [weak self] space, app in
            guard let self else { return }
            let allSpaces = self.cachedSnapshot
            self.isManualPreview = false
            self.previewMenuItem?.title = "手动预览悬浮条"
            self.detector.markManualExit()
            self.overlayController?.hide(immediate: true)
            self.switcher.focusApp(app, in: space, allSpaces: allSpaces)
        }
        overlayController = controller
        setupStatusBar()

        // Warm up snapshot cache so Mission Control entry renders with 0ms delay
        cachedSnapshot = tracker.captureSnapshot(includeMinimized: includeMinimizedWindows)
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self, self.isEnabled else { return }
            let includeMin = self.includeMinimizedWindows
            DispatchQueue.global(qos: .utility).async {
                let fresh = self.tracker.captureSnapshot(includeMinimized: includeMin)
                DispatchQueue.main.async {
                    self.cachedSnapshot = fresh
                }
            }
        }

        detector.onStateChange = { [weak self] inMissionControl, spacesBarHeight in
            guard let self, self.isEnabled else { return }
            if inMissionControl {
                self.isManualPreview = false
                self.previewMenuItem?.title = "手动预览悬浮条"
                let includeMin = self.includeMinimizedWindows
                // Show immediately with cached snapshot, then silently refresh
                let initial = self.cachedSnapshot.isEmpty ? self.tracker.captureSnapshot(includeMinimized: includeMin) : self.cachedSnapshot
                self.overlayController?.show(spaces: initial, spacesBarHeight: spacesBarHeight)
                DispatchQueue.global(qos: .userInteractive).async {
                    let fresh = self.tracker.captureSnapshot(includeMinimized: includeMin)
                    DispatchQueue.main.async {
                        self.cachedSnapshot = fresh
                        self.overlayController?.updateSpaces(fresh)
                    }
                }
            } else {
                if !self.isManualPreview {
                    self.overlayController?.hide(immediate: false)
                }
            }
        }
        detector.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        refreshTimer?.invalidate()
        detector.stop()
    }

    private func setupStatusBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "rectangle.3.group", accessibilityDescription: "Space Manager")
            button.image?.isTemplate = true
            button.toolTip = "Space Manager"
        }

        let menu = NSMenu()
        menu.delegate = self

        let header = NSMenuItem(title: "Space Manager v0.2.2", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(NSMenuItem.separator())

        let toggleItem = NSMenuItem(title: "已启用（调度中心自动显示）", action: #selector(toggleEnabled), keyEquivalent: "")
        toggleItem.target = self
        toggleItem.state = .on
        menu.addItem(toggleItem)
        self.toggleMenuItem = toggleItem

        let previewItem = NSMenuItem(title: "手动预览悬浮条", action: #selector(togglePreview), keyEquivalent: "p")
        previewItem.target = self
        menu.addItem(previewItem)
        self.previewMenuItem = previewItem

        let isBottom = (overlayController?.position ?? .top) == .bottom
        let posItem = NSMenuItem(
            title: isBottom ? "显示位置：屏幕底部（点击切到顶部）" : "显示位置：屏幕顶部（点击切到底部）",
            action: #selector(togglePosition),
            keyEquivalent: ""
        )
        posItem.target = self
        menu.addItem(posItem)
        self.positionMenuItem = posItem

        let minimizedItem = NSMenuItem(
            title: "包含最小化/隐藏窗口",
            action: #selector(toggleIncludeMinimized),
            keyEquivalent: ""
        )
        minimizedItem.target = self
        minimizedItem.state = includeMinimizedWindows ? .on : .off
        menu.addItem(minimizedItem)
        self.minimizedMenuItem = minimizedItem

        let launchItem = NSMenuItem(
            title: "开机自动启动",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchItem.target = self
        launchItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        menu.addItem(launchItem)
        self.launchAtLoginMenuItem = launchItem

        let axGranted = switcher.hasAccessibilityPermission
        let axItem = NSMenuItem(
            title: axGranted ? "精准切换同名多桌面（已授权）" : "精准切换同名多桌面（授权辅助功能）",
            action: #selector(requestAccessibility),
            keyEquivalent: ""
        )
        axItem.target = self
        axItem.state = axGranted ? .on : .off
        axItem.toolTip = "授权后，同一 App 分布在多个桌面时也能通过原生平滑动画精准切到指定桌面"
        menu.addItem(axItem)
        self.accessibilityMenuItem = axItem

        let axHint = NSMenuItem(
            title: "    开启后可精准区分同一 App 的多个桌面",
            action: nil,
            keyEquivalent: ""
        )
        axHint.isEnabled = false
        menu.addItem(axHint)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "退出 Space Manager", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
    }

    @objc private func toggleEnabled() {
        isEnabled.toggle()
        toggleMenuItem?.state = isEnabled ? .on : .off
        toggleMenuItem?.title = isEnabled ? "已启用（调度中心自动显示）" : "已暂停"
        if !isEnabled {
            isManualPreview = false
            previewMenuItem?.title = "手动预览悬浮条"
            overlayController?.hide(immediate: true)
        }
    }

    @objc private func togglePreview() {
        isManualPreview.toggle()
        if isManualPreview {
            previewMenuItem?.title = "隐藏预览悬浮条"
            let snapshot = tracker.captureSnapshot(includeMinimized: includeMinimizedWindows)
            cachedSnapshot = snapshot
            overlayController?.show(spaces: snapshot)
        } else {
            previewMenuItem?.title = "手动预览悬浮条"
            overlayController?.hide(immediate: false)
        }
    }

    @objc private func togglePosition() {
        guard let overlayController else { return }
        let next: OverlayPosition = overlayController.position == .bottom ? .top : .bottom
        overlayController.position = next
        UserDefaults.standard.set(next.rawValue, forKey: positionDefaultsKey)
        positionMenuItem?.title = next == .bottom
            ? "显示位置：屏幕底部（点击切到顶部）"
            : "显示位置：屏幕顶部（点击切到底部）"
        if isManualPreview {
            overlayController.show(spaces: tracker.captureSnapshot(includeMinimized: includeMinimizedWindows))
        }
    }

    @objc private func toggleIncludeMinimized() {
        includeMinimizedWindows.toggle()
        UserDefaults.standard.set(includeMinimizedWindows, forKey: includeMinimizedDefaultsKey)
        minimizedMenuItem?.state = includeMinimizedWindows ? .on : .off
        let fresh = tracker.captureSnapshot(includeMinimized: includeMinimizedWindows)
        cachedSnapshot = fresh
        if isManualPreview {
            overlayController?.show(spaces: fresh)
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSLog("SpaceManager: failed to update launch at login: \(error.localizedDescription)")
        }
        launchAtLoginMenuItem?.state = (service.status == .enabled) ? .on : .off
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshAccessibilityMenuItem()
        launchAtLoginMenuItem?.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
    }

    private func refreshAccessibilityMenuItem() {
        let granted = switcher.hasAccessibilityPermission
        accessibilityMenuItem?.state = granted ? .on : .off
        accessibilityMenuItem?.title = granted ? "精准切换同名多桌面（已授权）" : "精准切换同名多桌面（授权辅助功能）"
    }

    @objc private func requestAccessibility() {
        switcher.requestAccessibilityPermission()
        if !switcher.hasAccessibilityPermission,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.refreshAccessibilityMenuItem()
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

@main
struct SpaceManagerMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
