import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Switches macOS virtual desktops (Spaces) and focuses target apps using ONLY safe native macOS transitions.
/// Never calls private SkyLight space-write APIs (which cause WindowServer Space window-overlap corruption on macOS 27).
final class SpaceSwitcher {
    private typealias CoreDockSendNotificationFunc = @convention(c) (CFString, UnsafeMutableRawPointer?) -> Void
    private let coreDockSendNotificationFn: CoreDockSendNotificationFunc?
    /// Incremented on every user-initiated switch so stale delayed callbacks never fire and fight each other.
    private var switchGeneration: Int = 0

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
        switchGeneration &+= 1
        let gen = switchGeneration

        if space.isCurrent {
            dismissMissionControlIfNeeded()
            return
        }

        let startSpaceID = allSpaces.first(where: { $0.isCurrent })?.id
        let exclusiveApp = findExclusiveApp(in: space, allSpaces: allSpaces)

        afterDismissingMissionControl(generation: gen) { [weak self] in
            guard let self, self.switchGeneration == gen else { return }
            // Prefer native exclusive-app activation first (most reliable, smooth macOS slide).
            if let app = exclusiveApp {
                self.activateAppWithSlideFallback(
                    pid: app.pid,
                    startSpaceID: startSpaceID,
                    targetSpaceID: space.id,
                    generation: gen,
                    refocusAfterSlide: false
                )
            } else if self.hasAccessibilityPermission {
                // Fallback for Spaces where every app also exists on other Spaces
                self.slideToSpace(targetSpaceID: space.id, generation: gen, completion: nil)
            } else if let firstApp = space.apps.first {
                self.activateApp(pid: firstApp.pid)
            }
        }
    }

    /// Switches to `space` and brings `app` to the front with native macOS smooth animation.
    func focusApp(_ app: AppEntry, in space: SpaceItem, allSpaces: [SpaceItem]) {
        switchGeneration &+= 1
        let gen = switchGeneration

        if space.isCurrent {
            afterDismissingMissionControl(generation: gen) { [weak self] in
                guard let self, self.switchGeneration == gen else { return }
                self.activateApp(pid: app.pid)
            }
            return
        }

        let startSpaceID = allSpaces.first(where: { $0.isCurrent })?.id
        let isExclusive = isAppExclusive(app, to: space, allSpaces: allSpaces)

        afterDismissingMissionControl(generation: gen) { [weak self] in
            guard let self, self.switchGeneration == gen else { return }
            if isExclusive {
                // Native macOS app activation slides straight to the app's Space in one smooth animation;
                // if the app ignores reopen/Space-switch (e.g. Tauri tray apps like Clash Verge), fall back to closed-loop sliding.
                self.activateAppWithSlideFallback(
                    pid: app.pid,
                    startSpaceID: startSpaceID,
                    targetSpaceID: space.id,
                    generation: gen,
                    refocusAfterSlide: true
                )
            } else if self.hasAccessibilityPermission {
                // Same app lives on multiple Spaces: slide to the exact target Space first, then raise it.
                self.slideToSpace(targetSpaceID: space.id, generation: gen) { [weak self] in
                    guard let self, self.switchGeneration == gen else { return }
                    self.activateApp(pid: app.pid)
                }
            } else {
                self.activateApp(pid: app.pid)
            }
        }
    }

    /// Activates `pid` and verifies after 0.30s whether macOS actually switched to `targetSpaceID`.
    /// Some tray/Tauri apps (e.g. Clash Verge) intercept reopen without triggering a Space switch;
    /// in that case, automatically falls back to closed-loop native Control + Arrow sliding.
    private func activateAppWithSlideFallback(
        pid: pid_t,
        startSpaceID: Int?,
        targetSpaceID: Int,
        generation gen: Int,
        refocusAfterSlide: Bool
    ) {
        activateApp(pid: pid)

        guard hasAccessibilityPermission else { return }

        // Wait 0.65s so long native multi-Space swooshes (e.g. Desktop 6 -> Desktop 2) fully settle
        // before deciding that openApplication failed to switch Spaces.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
            guard let self, self.switchGeneration == gen else { return }
            guard let state = self.currentPrimaryDisplaySpaces() else { return }
            // Already reached target Space, or macOS already moved away from startSpaceID via native swoosh
            if state.currentID == targetSpaceID || (startSpaceID != nil && state.currentID != startSpaceID) {
                return
            }
            // Still stuck on the exact starting Space -> fall back to closed-loop sliding
            self.slideToSpace(targetSpaceID: targetSpaceID, generation: gen) { [weak self] in
                guard let self, self.switchGeneration == gen else { return }
                if refocusAfterSlide {
                    self.activateApp(pid: pid)
                }
            }
        }
    }

    /// Closed-loop native Control + Left/Right Arrow sliding:
    /// sends one step at a time and reads the real current Space ID before sending the next step,
    /// so macOS transition animations never swallow keystrokes or overshoot.
    private func slideToSpace(
        targetSpaceID: Int,
        generation gen: Int,
        attemptsLeft: Int = 12,
        completion: (() -> Void)?
    ) {
        guard switchGeneration == gen else { return }
        guard let state = currentPrimaryDisplaySpaces(),
              let currentPos = state.spaceIDs.firstIndex(of: state.currentID),
              let targetPos = state.spaceIDs.firstIndex(of: targetSpaceID) else {
            completion?()
            return
        }

        let delta = targetPos - currentPos
        if delta == 0 || attemptsLeft <= 0 {
            completion?()
            return
        }

        // 0x7B = Left Arrow, 0x7C = Right Arrow
        let keyCode: CGKeyCode = delta > 0 ? 0x7C : 0x7B
        postControlArrow(keyCode: keyCode)

        // Wait 0.45s for macOS Space slide animation to fully commit before checking the next step
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.switchGeneration == gen else { return }
            self.slideToSpace(
                targetSpaceID: targetSpaceID,
                generation: gen,
                attemptsLeft: attemptsLeft - 1,
                completion: completion
            )
        }
    }

    private func currentPrimaryDisplaySpaces() -> (currentID: Int, spaceIDs: [Int])? {
        let bridge = SkyLightBridge.shared
        guard let cid = bridge.mainConnectionID(),
              let display = bridge.copyManagedDisplaySpaces(cid: cid).first,
              let current = display["Current Space"] as? [String: Any],
              let currentID = (current["id64"] as? Int) ?? (current["ManagedSpaceID"] as? Int),
              let spaces = display["Spaces"] as? [[String: Any]] else {
            return nil
        }
        let ids = spaces.compactMap { ($0["id64"] as? Int) ?? ($0["ManagedSpaceID"] as? Int) }
        return (currentID, ids)
    }

    private func postControlArrow(keyCode: CGKeyCode) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }
        // macOS SymbolicHotKeys 79/81 expect modifier 0x840000 (maskControl | maskSecondaryFn)
        let flags: CGEventFlags = [.maskControl, .maskSecondaryFn]
        keyDown.flags = flags
        keyUp.flags = flags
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
        // Always call activate() directly first (handles Tauri/Electron apps that ignore openApplication reopen),
        // then also call openApplication so macOS 14+ cooperative activation triggers Space swoosh reliably.
        runningApp.activate()
        if let bundleURL = runningApp.bundleURL {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.hidesOthers = false
            NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, _ in }
        }
    }

    /// Dismisses Mission Control if open and executes `action` after the exit transition settles.
    private func afterDismissingMissionControl(generation gen: Int, _ action: @escaping () -> Void) {
        if isMissionControlStillVisible() {
            coreDockSendNotificationFn?("com.apple.expose.awake" as CFString, nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                guard let self, self.switchGeneration == gen else { return }
                action()
            }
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
