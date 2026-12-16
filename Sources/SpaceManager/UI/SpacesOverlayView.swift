import AppKit
import SwiftUI

enum OverlayPosition: String {
    case bottom
    case top
}

final class OverlayViewModel: ObservableObject {
    @Published var spaces: [SpaceItem] = []
    @Published var hoveredInfo: String? = nil
    @Published var screenWidth: CGFloat = 1512
    @Published var isPresented: Bool = false
    @Published var position: OverlayPosition = .top
    var onSelectSpace: ((SpaceItem) -> Void)?
    var onSelectApp: ((SpaceItem, AppEntry) -> Void)?
}

struct DarkVisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.appearance = NSAppearance(named: .darkAqua)
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.appearance = NSAppearance(named: .darkAqua)
        nsView.material = .hudWindow
        nsView.blendingMode = .behindWindow
        nsView.state = .active
    }
}

struct SpacesOverlayView: View {
    @ObservedObject var viewModel: OverlayViewModel

    var body: some View {
        let nonEmptySpaces = viewModel.spaces.filter { !$0.apps.isEmpty }
        let isBottom = viewModel.position == .bottom

        VStack(spacing: 6) {
            if isBottom {
                tooltipSlot
            }

            if !nonEmptySpaces.isEmpty {
                ViewThatFits(in: .horizontal) {
                    spacesRow(nonEmptySpaces)
                    ScrollView(.horizontal, showsIndicators: false) {
                        spacesRow(nonEmptySpaces)
                    }
                    .frame(maxWidth: max(320, viewModel.screenWidth - 48))
                }
                .background(
                    ZStack {
                        DarkVisualEffectBackground()
                        Color.black.opacity(0.28)
                    }
                    .clipShape(Capsule())
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.32), radius: 12, x: 0, y: 4)
            }

            if !isBottom {
                tooltipSlot
            }
        }
        .padding(.vertical, 1)
        .frame(width: viewModel.screenWidth, height: 72, alignment: isBottom ? .bottom : .top)
        .opacity(viewModel.isPresented ? 1 : 0)
        .offset(y: viewModel.isPresented ? 0 : (isBottom ? 10 : -8))
        .scaleEffect(viewModel.isPresented ? 1.0 : 0.97, anchor: isBottom ? .bottom : .top)
        .animation(
            viewModel.isPresented
                ? .spring(response: 0.20, dampingFraction: 0.88)
                : .easeOut(duration: 0.10),
            value: viewModel.isPresented
        )
        .animation(.easeOut(duration: 0.10), value: viewModel.hoveredInfo)
    }

    private func spacesRow(_ spaces: [SpaceItem]) -> some View {
        HStack(spacing: 6) {
            ForEach(spaces) { space in
                CompactSpaceGroup(
                    space: space,
                    onHoverText: { info in
                        viewModel.hoveredInfo = info
                    },
                    onSelectSpace: {
                        viewModel.onSelectSpace?(space)
                    },
                    onSelectApp: { app in
                        viewModel.onSelectApp?(space, app)
                    }
                )
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var tooltipSlot: some View {
        if let info = viewModel.hoveredInfo {
            Text(info)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Color.black.opacity(0.86))
                        .overlay(
                            Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
                        )
                )
                .shadow(color: .black.opacity(0.45), radius: 6, x: 0, y: 3)
                .transition(.opacity)
        } else {
            Color.clear.frame(height: 24)
        }
    }
}

private struct CompactSpaceGroup: View {
    let space: SpaceItem
    let onHoverText: (String?) -> Void
    let onSelectSpace: () -> Void
    let onSelectApp: (AppEntry) -> Void
    @State private var isGroupHovered = false
    @State private var isHoveringIcon = false

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                if space.isCurrent {
                    Circle()
                        .fill(Color(red: 0.35, green: 0.68, blue: 1.0))
                        .frame(width: 5, height: 5)
                }
                Text(space.title)
                    .font(.system(size: 11, weight: space.isCurrent ? .semibold : .medium))
                    .foregroundColor(space.isCurrent || isGroupHovered ? .white : Color.white.opacity(0.85))
                    .lineLimit(1)
            }

            HStack(spacing: 4) {
                ForEach(space.apps) { app in
                    AppIconTile(
                        app: app,
                        size: 18,
                        onHoverText: { text in
                            isHoveringIcon = (text != nil)
                            if let text {
                                onHoverText(text)
                            } else if isGroupHovered {
                                onHoverText(space.isCurrent ? "\(space.title)（当前）" : "点击切换到 \(space.title)")
                            } else {
                                onHoverText(nil)
                            }
                        },
                        onTap: {
                            onSelectApp(app)
                        }
                    )
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule()
                .fill(
                    space.isCurrent
                        ? Color.white.opacity(isGroupHovered ? 0.24 : 0.18)
                        : Color.white.opacity(isGroupHovered ? 0.16 : 0.07)
                )
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    space.isCurrent
                        ? Color.white.opacity(0.45)
                        : Color.white.opacity(isGroupHovered ? 0.34 : 0.12),
                    lineWidth: space.isCurrent ? 0.9 : 0.65
                )
        )
        .contentShape(Capsule())
        .onTapGesture {
            onSelectSpace()
        }
        .onHover { hovering in
            isGroupHovered = hovering
            if hovering {
                NSCursor.pointingHand.push()
                if !isHoveringIcon {
                    onHoverText(space.isCurrent ? "\(space.title)（当前）" : "点击切换到 \(space.title)")
                }
            } else {
                NSCursor.pop()
                if !isHoveringIcon {
                    onHoverText(nil)
                }
            }
        }
        .animation(.easeOut(duration: 0.12), value: isGroupHovered)
    }
}

private struct AppIconTile: View {
    let app: AppEntry
    let size: CGFloat
    let onHoverText: (String?) -> Void
    let onTap: () -> Void
    @State private var isHovered = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Image(nsImage: app.icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .scaleEffect(isHovered ? 1.24 : 1.0)
                .animation(.spring(response: 0.18, dampingFraction: 0.72), value: isHovered)

            if app.windowCount > 1 {
                Text("\(app.windowCount)")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 3)
                    .padding(.vertical, 0.2)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(0.88))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
                    )
                    .offset(x: 3, y: 2)
            }
        }
        .padding(.trailing, app.windowCount > 1 ? 2 : 0)
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
        .onHover { hovering in
            isHovered = hovering
            if hovering {
                onHoverText("\(app.name) · \(app.windowCount) 个窗口 · 点击跳转")
            } else {
                onHoverText(nil)
            }
        }
    }
}
