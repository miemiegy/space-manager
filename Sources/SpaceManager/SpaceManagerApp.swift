import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let tracker = SpaceWindowTracker()
    private let detector = MissionControlDetector()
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

        let header = NSMenuItem(title: "Space Manager v0.1", action: nil, keyEquivalent: "")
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
