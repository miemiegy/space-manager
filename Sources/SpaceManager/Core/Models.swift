import AppKit
import Foundation

struct AppEntry: Identifiable, Hashable {
    let id: String // bundleIdentifier or ownerName
    let pid: pid_t
    let name: String
    let icon: NSImage
    let windowCount: Int

    static func == (lhs: AppEntry, rhs: AppEntry) -> Bool {
        lhs.id == rhs.id && lhs.pid == rhs.pid && lhs.name == rhs.name && lhs.windowCount == rhs.windowCount
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(pid)
        hasher.combine(name)
        hasher.combine(windowCount)
    }
}

struct SpaceItem: Identifiable, Equatable {
    let id: Int
    let index: Int
    let positionIndex: Int
    let displayUUID: String
    let isFullscreen: Bool
    let isCurrent: Bool
    let apps: [AppEntry]

    var title: String {
        if isFullscreen, let first = apps.first {
            return first.name
        }
        return "桌面 \(index)"
    }
}
