import AppKit
import CoreGraphics
import Foundation

/// Snapshot of macOS Mission Control window indicators across OS versions.
struct MissionControlWindowState {
    let isMissionControlActive: Bool
    let hasExposeShield: Bool
    let spacesBarHeight: CGFloat?
}

/// Detects Mission Control entry/exit with zero false positives across macOS versions:
/// - macOS 26/27+: `WindowManager` `Spaces Bar` (layer 14) and `ExposeShieldWindow` (layer 19)
/// - macOS 14/15:  `com.apple.dock` (matched by PID, locale-independent) having >= 2 fullscreen
///                 layer-20 windows alongside a fullscreen layer-18 window on the same display.
final class MissionControlDetector {
    /// Callback receives (isInMissionControl, detectedSpacesBarHeight)
    var onStateChange: ((Bool, CGFloat?) -> Void)?

    private static var cachedDockPID: pid_t?

    private static func currentDockPID() -> pid_t? {
        if let pid = cachedDockPID, kill(pid, 0) == 0 {
            return pid
        }
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
        cachedDockPID = pid
        return pid
    }

    static func inspectWindowState() -> MissionControlWindowState {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return MissionControlWindowState(isMissionControlActive: false, hasExposeShield: false, spacesBarHeight: nil)
        }

        let screens = NSScreen.screens
        let primaryHeight = screens.first(where: { $0.frame.origin == .zero })?.frame.height ?? screens.first?.frame.height ?? 0
        let dockPID = currentDockPID()

        var hasWindowManagerSpacesBar = false
        var hasWindowManagerShield = false
        var spacesBarHeight: CGFloat? = nil

        var dockLayer20Counts: [Int: Int] = [:]
        var dockLayer0Counts: [Int: Int] = [:]
        var dockLayer18Screens: Set<Int> = []

        for win in list {
            let layer = (win[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -999
            guard let bounds = win[kCGWindowBounds as String] as? [String: Any],
                  let x = (bounds["X"] as? NSNumber)?.doubleValue,
                  let y = (bounds["Y"] as? NSNumber)?.doubleValue,
                  let w = (bounds["Width"] as? NSNumber)?.doubleValue,
                  let h = (bounds["Height"] as? NSNumber)?.doubleValue else {
                continue
            }

            // Do NOT rely on kCGWindowName (hidden without Screen Recording permission).
            if let owner = win[kCGWindowOwnerName as String] as? String, owner == "WindowManager" {
                if layer == 14 {
                    let matchesWidth = screens.contains { w >= Double($0.frame.width) - 2 }
                    if matchesWidth && h >= 20 && h <= 260 {
                        hasWindowManagerSpacesBar = true
                        spacesBarHeight = CGFloat(h)
                    }
                } else if layer == 19 {
                    let matchesFullScreen = screens.contains {
                        w >= Double($0.frame.width) - 2 && h >= Double($0.frame.height) - 2
                    }
                    if matchesFullScreen {
                        hasWindowManagerShield = true
                    }
                }
                continue
            }

            // macOS 14/15 fallback: match com.apple.dock by PID (avoids localized owner names like "程序坞").
            // Empirical fingerprint on macOS 15.8.4 (Sequoia):
            //   Launchpad:       1x layer 27
            //   Show Desktop:    1x layer 18
            //   App Expose:      1x layer 20 + 1x layer 18
            //   Mission Control (on entry/idle):   >= 2x fullscreen layer 20 + 1x layer 18
            //   Mission Control (on mouse move):   1x fullscreen layer 20 demotes to layer 0
            //                                      (1x layer 20 + 1x layer 0 + 1x layer 18)
            if let dockPID,
               let winPID = (win[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
               winPID == dockPID,
               (layer == 20 || layer == 18 || layer == 0) {
                guard let screenIndex = screens.firstIndex(where: { screen in
                    let screenQuartzX = Double(screen.frame.minX)
                    let screenQuartzY = Double(primaryHeight - screen.frame.maxY)
                    return abs(x - screenQuartzX) <= 2 &&
                        abs(y - screenQuartzY) <= 2 &&
                        abs(w - Double(screen.frame.width)) <= 2 &&
                        abs(h - Double(screen.frame.height)) <= 2
                }) else {
                    continue
                }
                if layer == 20 {
                    dockLayer20Counts[screenIndex, default: 0] += 1
                } else if layer == 0 {
                    dockLayer0Counts[screenIndex, default: 0] += 1
                } else {
                    dockLayer18Screens.insert(screenIndex)
                }
            }
        }

        let hasDockMissionControl = dockLayer18Screens.contains { screenIndex in
            let l20 = dockLayer20Counts[screenIndex] ?? 0
            let l0 = dockLayer0Counts[screenIndex] ?? 0
            return l20 >= 1 && (l20 + l0) >= 2
        }
        let hasDockExposeShield = !dockLayer18Screens.isEmpty

        return MissionControlWindowState(
            isMissionControlActive: hasWindowManagerSpacesBar || hasDockMissionControl,
            hasExposeShield: hasWindowManagerShield || hasDockExposeShield,
            spacesBarHeight: hasWindowManagerSpacesBar ? spacesBarHeight : nil
        )
    }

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
        let state = Self.inspectWindowState()
        let hasSpacesBar = state.isMissionControlActive
        let hasExposeShield = state.hasExposeShield
        let spacesBarHeight = state.spacesBarHeight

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
