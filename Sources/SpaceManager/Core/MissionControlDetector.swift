import AppKit
import CoreGraphics
import Foundation

/// Detects Mission Control entry/exit with zero false positives by observing macOS WindowManager's
/// dedicated `Spaces Bar` (layer 14) and `ExposeShieldWindow` (layer 19) windows.
final class MissionControlDetector {
    /// Callback receives (isInMissionControl, detectedSpacesBarHeight)
    var onStateChange: ((Bool, CGFloat?) -> Void)?

    private var timer: DispatchSourceTimer?
    private var isInMissionControl = false
    private var lastHasExposeShield = false
    /// Locks re-entry after an early exit until the previous Spaces Bar disappears OR a new Mission Control starts.
    private var waitingForSpacesBarDismissal = false
    private var earlyExitTime: Date = .distantPast
    private var spaceChangeObserver: NSObjectProtocol?
    private var mouseMonitor: Any?
    private var keyMonitor: Any?

    func start() {
        // When user clicks another Space in Mission Control, activeSpaceDidChange fires immediately.
        spaceChangeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.triggerEarlyExit()
        }

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(30), leeway: .milliseconds(6))
        timer.setEventHandler { [weak self] in
            self?.poll()
        }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
        removeExitMonitors()
        if let observer = spaceChangeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            spaceChangeObserver = nil
        }
    }

    private func installExitMonitors() {
        removeExitMonitors()
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async {
                // Ignore clicks inside the top native Spaces Bar (e.g. clicking "+" or dragging desktops),
                // since those do not necessarily exit Mission Control.
                let mouse = NSEvent.mouseLocation
                if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
                    let distFromTop = screen.frame.maxY - mouse.y
                    if distFromTop <= 135 {
                        return
                    }
                }
                self?.triggerEarlyExit()
            }
        }
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 || event.keyCode == 36 || event.keyCode == 49 {
                DispatchQueue.main.async {
                    self?.triggerEarlyExit()
                }
            }
        }
    }

    private func removeExitMonitors() {
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    /// Called when the user clicks our own overlay capsule to switch Spaces,
    /// locking re-entry until Mission Control fully finishes dismissing.
    func markManualExit() {
        triggerEarlyExit()
    }

    private func triggerEarlyExit() {
        guard isInMissionControl else { return }
        isInMissionControl = false
        waitingForSpacesBarDismissal = true
        earlyExitTime = Date()
        removeExitMonitors()
        onStateChange?(false, nil)
    }

    private func poll() {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return
        }

        let screens = NSScreen.screens
        var hasSpacesBar = false
        var hasExposeShield = false
        var spacesBarHeight: CGFloat? = nil

        for win in list {
            guard let owner = win[kCGWindowOwnerName as String] as? String, owner == "WindowManager" else {
                continue
            }
            let layer = (win[kCGWindowLayer as String] as? Int) ?? -999
            guard let bounds = win[kCGWindowBounds as String] as? [String: Any],
                  let w = bounds["Width"] as? Double,
                  let h = bounds["Height"] as? Double else {
                continue
            }

            // Do NOT rely on kCGWindowName (hidden without Screen Recording permission).
            if layer == 14 {
                let matchesWidth = screens.contains { w >= Double($0.frame.width) - 2 }
                if matchesWidth && h >= 20 && h <= 260 {
                    hasSpacesBar = true
                    spacesBarHeight = CGFloat(h)
                }
            } else if layer == 19 {
                let matchesFullScreen = screens.contains {
                    w >= Double($0.frame.width) - 2 && h >= Double($0.frame.height) - 2
                }
                if matchesFullScreen {
                    hasExposeShield = true
                }
            }
        }

        let shieldJustAppeared = !lastHasExposeShield && hasExposeShield
        lastHasExposeShield = hasExposeShield

        if waitingForSpacesBarDismissal {
            // Unlock as soon as the old Spaces Bar disappears, OR if the user immediately re-entered
            // Mission Control (a brand new ExposeShieldWindow appeared > 0.15s after exit).
            if !hasSpacesBar {
                waitingForSpacesBarDismissal = false
                return
            }
            if shieldJustAppeared && Date().timeIntervalSince(earlyExitTime) > 0.15 {
                waitingForSpacesBarDismissal = false
            } else {
                return
            }
        }

        if !isInMissionControl {
            if hasSpacesBar {
                isInMissionControl = true
                installExitMonitors()
                onStateChange?(true, spacesBarHeight)
            }
        } else {
            if !hasSpacesBar {
                isInMissionControl = false
                removeExitMonitors()
                onStateChange?(false, nil)
            }
        }
    }
}
