import AppKit
import ApplicationServices
import CoreGraphics
import SwiftUI

private final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class OverlayPanelController {
    private let viewModel = OverlayViewModel()
    private var panel: NonActivatingPanel?
    private var hostingView: FirstMouseHostingView<SpacesOverlayView>?
    private var isVisible = false
    private var hideWorkItem: DispatchWorkItem?

    // Global fallback for macOS 15 Mission Control, where WindowServer/Dock
    // blocks hover and click events from reaching floating NSPanels while Mission Control is active.
    private var hoverTimer: DispatchSourceTimer?
    private var globalClickMonitor: Any?
    private var eventTap: CFMachPort?
    private var eventTapSource: CFRunLoopSource?
    private var swallowNextMouseUp = false

    init() {}

    private func buildPanel(frame: NSRect) -> NonActivatingPanel {
        let rootView = SpacesOverlayView(viewModel: viewModel)
        let hosting = FirstMouseHostingView(rootView: rootView)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        hosting.sizingOptions = []
        self.hostingView = hosting

        let panel = NonActivatingPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.appearance = NSAppearance(named: .darkAqua)
        let highLevel = Int(CGWindowLevelForKey(.assistiveTechHighWindow))
        panel.level = NSWindow.Level(rawValue: highLevel)
        // Omit .stationary and create fresh per show() so macOS 15 Mission Control composits the panel cleanly.
        panel.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.hidesOnDeactivate = false

        let container = NSView(frame: NSRect(origin: .zero, size: frame.size))
        container.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: container.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        panel.contentView = container
        panel.alphaValue = 1
        return panel
    }

    var position: OverlayPosition = .top {
        didSet {
            viewModel.position = position
        }
    }

    var onSelectSpace: ((SpaceItem) -> Void)? {
        get { viewModel.onSelectSpace }
        set { viewModel.onSelectSpace = newValue }
    }

    var onSelectApp: ((SpaceItem, AppEntry) -> Void)? {
        get { viewModel.onSelectApp }
        set { viewModel.onSelectApp = newValue }
    }

    private func activeScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func overlayPoint(fromAppKit pt: NSPoint) -> CGPoint? {
        guard let frame = panel?.frame else { return nil }
        return CGPoint(x: pt.x - frame.minX, y: frame.maxY - pt.y)
    }

    private func overlayPoint(fromQuartz pt: CGPoint) -> CGPoint? {
        guard let frame = panel?.frame else { return nil }
        let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height ?? 0
        let panelQuartzTop = primaryHeight - frame.maxY
        return CGPoint(x: pt.x - frame.minX, y: pt.y - panelQuartzTop)
    }

    private func handleOverlayClick(at overlayPoint: CGPoint) -> Bool {
        guard isVisible, let hit = viewModel.hitTest(overlayPoint: overlayPoint) else {
            return false
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let app = hit.app {
                self.viewModel.onSelectApp?(hit.space, app)
            } else {
                self.viewModel.onSelectSpace?(hit.space)
            }
        }
        return true
    }

    private func startInteractionMonitors() {
        stopInteractionMonitors()

        // Poll NSEvent.mouseLocation while visible (25ms) so hover highlight and tooltip
        // work reliably inside macOS 15 Mission Control even without Accessibility permission.
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(25), leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in
            guard let self, self.isVisible else { return }
            let pt = NSEvent.mouseLocation
            if let overlayPt = self.overlayPoint(fromAppKit: pt) {
                self.viewModel.updateHover(at: overlayPt)
            }
        }
        timer.resume()
        self.hoverTimer = timer

        // If Accessibility permission is granted, install a temporary CGEventTap while the overlay
        // is visible so clicks on the capsule are swallowed cleanly and never leak to Mission Control.
        if AXIsProcessTrusted() {
            let mask = (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue)
            let refcon = Unmanaged.passUnretained(self).toOpaque()
            let callback: CGEventTapCallBack = { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let controller = Unmanaged<OverlayPanelController>.fromOpaque(refcon).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = controller.eventTap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }
                guard controller.isVisible else {
                    return Unmanaged.passUnretained(event)
                }
                if type == .leftMouseUp {
                    if controller.swallowNextMouseUp {
                        controller.swallowNextMouseUp = false
                        return nil
                    }
                    return Unmanaged.passUnretained(event)
                }
                if type == .leftMouseDown,
                   let overlayPt = controller.overlayPoint(fromQuartz: event.location),
                   controller.handleOverlayClick(at: overlayPt) {
                    controller.swallowNextMouseUp = true
                    return nil
                }
                return Unmanaged.passUnretained(event)
            }

            if let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: CGEventMask(mask),
                callback: callback,
                userInfo: refcon
            ) {
                let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
                CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
                CGEvent.tapEnable(tap: tap, enable: true)
                self.eventTap = tap
                self.eventTapSource = source
                return
            }
        }

        // Fallback without Accessibility permission: trigger switch when click coordinates land on the capsule.
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in
            guard let self, self.isVisible else { return }
            let pt = NSEvent.mouseLocation
            if let overlayPt = self.overlayPoint(fromAppKit: pt) {
                _ = self.handleOverlayClick(at: overlayPt)
            }
        }
    }

    private func stopInteractionMonitors() {
        hoverTimer?.cancel()
        hoverTimer = nil
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source = eventTapSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            }
            CFMachPortInvalidate(tap)
            eventTap = nil
            eventTapSource = nil
        }
        swallowNextMouseUp = false
    }

    func show(spaces: [SpaceItem], spacesBarHeight: CGFloat? = nil) {
        hideWorkItem?.cancel()
        hideWorkItem = nil

        let screen = activeScreen()
        let screenFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleFrame = screen?.visibleFrame ?? screenFrame

        viewModel.clearHover()
        viewModel.screenWidth = screenFrame.width
        viewModel.position = position
        viewModel.spaces = spaces

        let height: CGFloat = 72
        let originX = screenFrame.minX
        let originY: CGFloat

        if position == .bottom {
            originY = screenFrame.minY + 18
        } else {
            // Prefer real Spaces Bar height reported by WindowManager; fallback to menuBarHeight + 115
            let topOffset: CGFloat
            if let barH = spacesBarHeight {
                topOffset = barH + 24
            } else {
                let menuBarHeight = max(24, screenFrame.maxY - visibleFrame.maxY)
                topOffset = menuBarHeight + 115
            }
            originY = screenFrame.maxY - topOffset - height
        }

        let targetFrame = NSRect(x: originX, y: originY, width: screenFrame.width, height: height)

        // Recreate a fresh panel on each show so macOS 15 Mission Control treats it as an active overlay.
        if let old = panel {
            old.orderOut(nil)
            panel = nil
            hostingView = nil
        }

        let freshPanel = buildPanel(frame: targetFrame)
        self.panel = freshPanel
        isVisible = true
        freshPanel.orderFrontRegardless()
        startInteractionMonitors()

        DispatchQueue.main.async { [weak self] in
            self?.viewModel.isPresented = true
        }
    }

    func updateSpaces(_ spaces: [SpaceItem]) {
        guard isVisible else { return }
        viewModel.spaces = spaces
    }

    func hide(immediate: Bool = false) {
        guard let panel, isVisible else { return }
        isVisible = false
        stopInteractionMonitors()
        viewModel.clearHover()
        hideWorkItem?.cancel()

        // Immediately stop intercepting mouse events so clicks pass straight through
        panel.ignoresMouseEvents = true

        if immediate {
            viewModel.isPresented = false
            panel.orderOut(nil)
            self.panel = nil
            self.hostingView = nil
            return
        }

        viewModel.isPresented = false
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isVisible else { return }
            self.panel?.orderOut(nil)
            self.panel = nil
            self.hostingView = nil
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11, execute: work)
    }
}
