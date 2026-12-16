import AppKit
import CoreGraphics
import SwiftUI

private final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class OverlayPanelController {
    private let viewModel = OverlayViewModel()
    private var panel: NonActivatingPanel?
    private var hostingView: NSHostingView<SpacesOverlayView>?
    private var isVisible = false

    init() {
        setupPanel()
    }

    private func setupPanel() {
        let rootView = SpacesOverlayView(viewModel: viewModel)
        let hosting = NSHostingView(rootView: rootView)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        self.hostingView = hosting

        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let panel = NonActivatingPanel(
            contentRect: NSRect(x: screenFrame.minX, y: screenFrame.maxY - 152, width: screenFrame.width, height: 112),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.appearance = NSAppearance(named: .darkAqua)
        let highLevel = Int(CGWindowLevelForKey(.assistiveTechHighWindow))
        panel.level = NSWindow.Level(rawValue: highLevel)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = hosting
        panel.alphaValue = 0
        // Keep the transparent panel in the window list across all spaces so we never trigger a Space switch
        panel.orderFrontRegardless()

        self.panel = panel
    }

    private var hideWorkItem: DispatchWorkItem?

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

    func show(spaces: [SpaceItem], spacesBarHeight: CGFloat? = nil) {
        guard let panel else { return }
        hideWorkItem?.cancel()
        hideWorkItem = nil

        let screen = activeScreen()
        let screenFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleFrame = screen?.visibleFrame ?? screenFrame

        viewModel.hoveredInfo = nil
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

        panel.setFrame(NSRect(x: originX, y: originY, width: screenFrame.width, height: height), display: true)

        isVisible = true
        panel.ignoresMouseEvents = false
        panel.alphaValue = 1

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
        viewModel.hoveredInfo = nil
        hideWorkItem?.cancel()

        // Immediately stop intercepting mouse events so clicks pass straight through
        panel.ignoresMouseEvents = true

        if immediate {
            viewModel.isPresented = false
            panel.alphaValue = 0
            return
        }

        viewModel.isPresented = false
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isVisible else { return }
            self.panel?.alphaValue = 0
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11, execute: work)
    }
}
