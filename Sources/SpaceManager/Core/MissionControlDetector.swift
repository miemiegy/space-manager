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
    private var hadShieldWindow = false
    private var suppressUntil: Date = .distantPast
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
            self?.triggerEarlyExit(suppressFor: 0.45)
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
                self?.triggerEarlyExit(suppressFor: 0.40)
            }
        }
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 || event.keyCode == 36 || event.keyCode == 49 {
                DispatchQueue.main.async {
                    self?.triggerEarlyExit(suppressFor: 0.40)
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

    private func triggerEarlyExit(suppressFor duration: TimeInterval) {
        guard isInMissionControl else { return }
        isInMissionControl = false
        hadShieldWindow = false
        suppressUntil = Date().addingTimeInterval(duration)
        removeExitMonitors()
        onStateChange?(false, nil)
    }

    private func poll() {
        if Date() < suppressUntil { return }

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
            // WindowManager layer 14 full-width top strip = Spaces Bar;
            // WindowManager layer 19 full-screen overlay = ExposeShieldWindow.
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

        if !isInMissionControl {
            // Enter immediately as soon as Mission Control's Spaces Bar appears
            if hasSpacesBar {
                isInMissionControl = true
                hadShieldWindow = hasExposeShield
                installExitMonitors()
                onStateChange?(true, spacesBarHeight)
            }
        } else {
            if hasExposeShield {
                hadShieldWindow = true
            }
            // Exit immediately when ExposeShieldWindow disappears (starts exiting 0.5s before Spaces Bar),
            // or when Spaces Bar itself disappears.
            let shieldJustExited = hadShieldWindow && !hasExposeShield
            if !hasSpacesBar || shieldJustExited {
                isInMissionControl = false
                hadShieldWindow = false
                // Brief suppress if Spaces Bar is still finishing its fade-out after shield exited
                if shieldJustExited && hasSpacesBar {
                    suppressUntil = Date().addingTimeInterval(0.45)
                }
                removeExitMonitors()
                onStateChange?(false, nil)
            }
        }
    }
}
