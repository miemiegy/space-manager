import AppKit
import CoreGraphics
import Foundation

/// Detects Mission Control entry/exit by observing the full-screen layer-20 window created by com.apple.dock,
/// combined with active space change notifications to hide promptly on exit.
final class MissionControlDetector {
    var onStateChange: ((Bool) -> Void)?

    private var timer: DispatchSourceTimer?
    private var dockPID: pid_t = -1
    private var isInMissionControl = false
    private var suppressUntil: Date = .distantPast
    private var spaceChangeObserver: NSObjectProtocol?
    private var mouseMonitor: Any?
    private var keyMonitor: Any?

    func start() {
        refreshDockPID()

        // When user clicks another Space in Mission Control, activeSpaceDidChange fires immediately.
        spaceChangeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.triggerEarlyExit(suppressFor: 0.40)
        }

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(35), leeway: .milliseconds(8))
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
        // Clicking anywhere on Mission Control (a window, a desktop thumbnail, or empty space) exits Mission Control.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async {
                self?.triggerEarlyExit(suppressFor: 0.45)
            }
        }
        // Pressing Escape / Return / Space exits Mission Control.
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 || event.keyCode == 36 || event.keyCode == 49 {
                DispatchQueue.main.async {
                    self?.triggerEarlyExit(suppressFor: 0.45)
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
        suppressUntil = Date().addingTimeInterval(duration)
        removeExitMonitors()
        onStateChange?(false)
    }

    private func refreshDockPID() {
        dockPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier ?? -1
    }

    private func poll() {
        if Date() < suppressUntil { return }

        if dockPID <= 0 {
            refreshDockPID()
            if dockPID <= 0 { return }
        }

        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return
        }

        let screens = NSScreen.screens
        var detectedMC = false

        for win in list {
            let pid = (win[kCGWindowOwnerPID as String] as? pid_t) ?? -1
            guard pid == dockPID else { continue }

            let layer = (win[kCGWindowLayer as String] as? Int) ?? -999
            if layer == 20,
               let bounds = win[kCGWindowBounds as String] as? [String: Any],
               let w = bounds["Width"] as? Double,
               let h = bounds["Height"] as? Double {
                let matchesAnyScreen = screens.contains { screen in
                    w >= Double(screen.frame.width) - 2 && h >= Double(screen.frame.height) - 2
                }
                if matchesAnyScreen {
                    detectedMC = true
                    break
                }
            }
        }

        if detectedMC != isInMissionControl {
            isInMissionControl = detectedMC
            if detectedMC {
                installExitMonitors()
            } else {
                removeExitMonitors()
            }
            onStateChange?(detectedMC)
        }
    }
}
