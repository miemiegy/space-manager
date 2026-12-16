import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Switches macOS virtual desktops (Spaces) and focuses target apps using ONLY safe native macOS transitions.
/// Never calls private SkyLight space-write APIs (which cause WindowServer Space window-overlap corruption on macOS 27).
final class SpaceSwitcher {
    private typealias CoreDockSendNotificationFunc = @convention(c) (CFString, UnsafeMutableRawPointer?) -> Void
    private let coreDockSendNotificationFn: CoreDockSendNotificationFunc?

    var hasAccessibilityPermission: Bool {
        AXIsProcessTrusted()
    }

    init() {
        if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification") {
            self.coreDockSendNotificationFn = unsafeBitCast(sym, to: CoreDockSendNotificationFunc.self)
        } else {
            self.coreDockSendNotificationFn = nil
        }
    }

    func requestAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Switches to `space` with native macOS smooth animation (never causes window overlap).
    func switchToSpace(_ space: SpaceItem, allSpaces: [SpaceItem]) {
        if space.isCurrent {
            dismissMissionControlIfNeeded()
            return
        }

        let currentPos = allSpaces.first(where: { $0.isCurrent })?.positionIndex ?? 0
        let delta = space.positionIndex - currentPos
        let exclusiveApp = findExclusiveApp(in: space, allSpaces: allSpaces)

        afterDismissingMissionControl { [weak self] in
            guard let self else { return }
            // Always prefer native exclusive-app activation first (most reliable, smooth macOS slide).
            if let app = exclusiveApp {
                self.activateApp(pid: app.pid)
            } else if self.hasAccessibilityPermission && delta != 0 {
                // Fallback for Spaces where every app also exists on other Spaces
                self.slideSpaces(delta: delta, completion: nil)
            } else if let firstApp = space.apps.first {
                self.activateApp(pid: firstApp.pid)
            }
        }
    }

    /// Switches to `space` and brings `app` to the front with native macOS smooth animation.
    func focusApp(_ app: AppEntry, in space: SpaceItem, allSpaces: [SpaceItem]) {
        if space.isCurrent {
            afterDismissingMissionControl { [weak self] in
                self?.activateApp(pid: app.pid)
            }
            return
        }

        let currentPos = allSpaces.first(where: { $0.isCurrent })?.positionIndex ?? 0
        let delta = space.positionIndex - currentPos
        let isExclusive = isAppExclusive(app, to: space, allSpaces: allSpaces)

        afterDismissingMissionControl { [weak self] in
            guard let self else { return }
            if isExclusive {
                // Native macOS app activation slides straight to the app's Space in one smooth animation.
                self.activateApp(pid: app.pid)
            } else if self.hasAccessibilityPermission && delta != 0 {
                // Same app lives on multiple Spaces: slide to the exact target Space first, then raise it.
                self.slideSpaces(delta: delta) {
                    self.activateApp(pid: app.pid)
                }
            } else {
                self.activateApp(pid: app.pid)
            }
        }
    }

    /// Sends native Control + Left/Right Arrow key events to slide across Spaces smoothly.
    private func slideSpaces(delta: Int, completion: (() -> Void)?) {
        let steps = abs(delta)
        guard steps > 0 else {
            completion?()
            return
        }
        // 0x7B = Left Arrow, 0x7C = Right Arrow
        let keyCode: CGKeyCode = delta > 0 ? 0x7C : 0x7B
        let stepInterval: TimeInterval = 0.14

        for i in 0..<steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + stepInterval * Double(i)) {
                self.postControlArrow(keyCode: keyCode)
            }
        }

        if let completion {
            let totalWait = stepInterval * Double(steps) + 0.18
            DispatchQueue.main.asyncAfter(deadline: .now() + totalWait, execute: completion)
        }
    }

    private func postControlArrow(keyCode: CGKeyCode) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }
        keyDown.flags = .maskControl
        keyUp.flags = .maskControl
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    private func isAppExclusive(_ app: AppEntry, to space: SpaceItem, allSpaces: [SpaceItem]) -> Bool {
        let appearances = allSpaces.filter { sp in
            sp.apps.contains(where: { $0.id == app.id })
        }
        return appearances.count == 1 && appearances.first?.id == space.id
    }

    private func findExclusiveApp(in space: SpaceItem, allSpaces: [SpaceItem]) -> AppEntry? {
        space.apps.first { app in
            isAppExclusive(app, to: space, allSpaces: allSpaces)
        }
    }

    private func activateApp(pid: pid_t) {
        guard let runningApp = NSRunningApplication(processIdentifier: pid) else { return }
        if runningApp.isHidden {
            runningApp.unhide()
        }
        if let bundleURL = runningApp.bundleURL {
            // NSWorkspace.openApplication works reliably from non-activating menu bar agents on macOS 14+,
            // triggering macOS's native Space slide and bringing the app to the front.
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.hidesOthers = false
            NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, error in
                if error != nil {
                    DispatchQueue.main.async {
                        runningApp.activate()
                    }
                }
            }
        } else {
            runningApp.activate()
        }
    }

    /// Dismisses Mission Control if open and executes `action` after the exit transition settles.
    private func afterDismissingMissionControl(_ action: @escaping () -> Void) {
        if isMissionControlStillVisible() {
            coreDockSendNotificationFn?("com.apple.expose.awake" as CFString, nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: action)
        } else {
            action()
        }
    }

    private func dismissMissionControlIfNeeded() {
        guard isMissionControlStillVisible() else { return }
        coreDockSendNotificationFn?("com.apple.expose.awake" as CFString, nil)
    }

    private func isMissionControlStillVisible() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let screens = NSScreen.screens
        for win in list {
            guard let owner = win[kCGWindowOwnerName as String] as? String, owner == "WindowManager" else {
                continue
            }
            let layer = (win[kCGWindowLayer as String] as? Int) ?? -999
            if layer == 14,
               let bounds = win[kCGWindowBounds as String] as? [String: Any],
               let w = bounds["Width"] as? Double,
               let h = bounds["Height"] as? Double,
               h >= 20 && h <= 260,
               screens.contains(where: { w >= Double($0.frame.width) - 2 }) {
                return true
            }
        }
        return false
    }
}
