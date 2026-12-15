import AppKit
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

final class SpaceWindowTracker {
    private let skyLight = SkyLightBridge.shared

    private let ignoredOwners: Set<String> = [
        "Window Server", "Dock", "程序坞",
        "Control Center", "ControlCentre", "控制中心",
        "Notification Center", "NotificationCenter", "通知中心",
        "Spotlight", "聚焦", "Wallpaper", "墙纸",
        "SystemUIServer", "TextInputMenuAgent", "AutoFill",
        "SpaceManager"
    ]

    /// Captures all Spaces (for the main/active display first) and the aggregated apps in each Space.
    func captureSnapshot() -> [SpaceItem] {
        guard skyLight.isAvailable, let cid = skyLight.mainConnectionID() else {
            return []
        }

        let displays = skyLight.copyManagedDisplaySpaces(cid: cid)
        guard !displays.isEmpty else { return [] }

        // Build raw space metadata across displays (primary display first)
        struct RawSpace {
            let id: Int
            let index: Int
            let isFullscreen: Bool
            let isCurrent: Bool
        }

        var rawSpaces: [RawSpace] = []
        var desktopCounter = 0

        // For v0.1, focus on the first (primary) display; if multiple displays exist, include primary
        if let primaryDisplay = displays.first {
            let currentDict = primaryDisplay["Current Space"] as? [String: Any]
            let currentID = (currentDict?["id64"] as? Int) ?? (currentDict?["ManagedSpaceID"] as? Int) ?? -1
            let spaces = primaryDisplay["Spaces"] as? [[String: Any]] ?? []

            for sp in spaces {
                let spID = (sp["id64"] as? Int) ?? (sp["ManagedSpaceID"] as? Int) ?? -1
                let spType = (sp["type"] as? Int) ?? 0
                let isFullscreen = (spType == 4)
                if !isFullscreen {
                    desktopCounter += 1
                }
                rawSpaces.append(RawSpace(
                    id: spID,
                    index: desktopCounter,
                    isFullscreen: isFullscreen,
                    isCurrent: spID == currentID
                ))
            }
        }

        // Build per-space visible (non-minimized) window ID sets directly from SkyLight
        var visibleWindowsBySpace: [Int: Set<Int>] = [:]
        var allVisibleWindowIDs: Set<Int> = []
        for sp in rawSpaces {
            let wids = skyLight.copyVisibleWindowIDs(cid: cid, spaceID: sp.id)
            visibleWindowsBySpace[sp.id] = wids
            allVisibleWindowIDs.formUnion(wids)
        }

        // Collect regular app windows metadata via CGWindowList
        guard let windowList = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return rawSpaces.map {
                SpaceItem(id: $0.id, index: $0.index, isFullscreen: $0.isFullscreen, isCurrent: $0.isCurrent, apps: [])
            }
        }

        // Map: spaceID -> [appKey: (name, icon, count, firstSeenOrder)]
        struct AppAcc {
            let name: String
            let icon: NSImage
            var count: Int
            let order: Int
        }

        var spaceAppMap: [Int: [String: AppAcc]] = [:]
        var runningAppCache: [pid_t: NSRunningApplication] = [:]
        var orderCounter = 0

        for win in windowList {
            let layer = (win[kCGWindowLayer as String] as? Int) ?? -1
            guard layer == 0 else { continue }

            guard let wid = win[kCGWindowNumber as String] as? Int,
                  allVisibleWindowIDs.contains(wid),
                  let pid = win[kCGWindowOwnerPID as String] as? pid_t,
                  let owner = win[kCGWindowOwnerName as String] as? String else {
                continue
            }

            if ignoredOwners.contains(owner) { continue }

            if let bounds = win[kCGWindowBounds as String] as? [String: Any],
               let w = bounds["Width"] as? Double,
               let h = bounds["Height"] as? Double {
                if w < 50 || h < 50 { continue }
            }

            if let alpha = win[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }

            let runningApp: NSRunningApplication?
            if let cached = runningAppCache[pid] {
                runningApp = cached
            } else {
                let fetched = NSRunningApplication(processIdentifier: pid)
                if let fetched {
                    runningAppCache[pid] = fetched
                }
                runningApp = fetched
            }

            // Skip menu bar / background-only daemons and hidden apps (Cmd+H)
            if let app = runningApp {
                if app.activationPolicy != .regular || app.isHidden {
                    continue
                }
            }

            let appKey = runningApp?.bundleIdentifier ?? owner
            let appName = runningApp?.localizedName ?? owner
            let appIcon = runningApp?.icon ?? NSWorkspace.shared.icon(for: .applicationBundle)

            for sp in rawSpaces {
                guard visibleWindowsBySpace[sp.id]?.contains(wid) == true else { continue }
                var dict = spaceAppMap[sp.id] ?? [:]
                if var existing = dict[appKey] {
                    existing.count += 1
                    dict[appKey] = existing
                } else {
                    orderCounter += 1
                    dict[appKey] = AppAcc(name: appName, icon: appIcon, count: 1, order: orderCounter)
                }
                spaceAppMap[sp.id] = dict
            }
        }

        return rawSpaces.map { sp in
            let dict = spaceAppMap[sp.id] ?? [:]
            let sortedApps = dict.map { (key, acc) in
                (acc.order, AppEntry(id: key, name: acc.name, icon: acc.icon, windowCount: acc.count))
            }
            .sorted { $0.0 < $1.0 }
            .map { $0.1 }

            return SpaceItem(
                id: sp.id,
                index: sp.index,
                isFullscreen: sp.isFullscreen,
                isCurrent: sp.isCurrent,
                apps: sortedApps
            )
        }
    }
}
