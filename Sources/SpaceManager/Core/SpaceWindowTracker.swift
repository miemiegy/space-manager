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
    /// When `includeMinimized` is false (default), only visible on-space windows are included.
    /// When true, minimized and hidden (`Cmd+H`) app windows belonging to each Space are also included.
    func captureSnapshot(includeMinimized: Bool = false) -> [SpaceItem] {
        guard skyLight.isAvailable, let cid = skyLight.mainConnectionID() else {
            return []
        }

        let displays = skyLight.copyManagedDisplaySpaces(cid: cid)
        guard !displays.isEmpty else { return [] }

        // Build raw space metadata across displays (primary display first)
        struct RawSpace {
            let id: Int
            let index: Int
            let positionIndex: Int
            let displayUUID: String
            let isFullscreen: Bool
            let isCurrent: Bool
        }

        var rawSpaces: [RawSpace] = []
        var desktopCounter = 0

        // Focus on the first (primary) display
        if let primaryDisplay = displays.first {
            let displayUUID = (primaryDisplay["Display Identifier"] as? String) ?? ""
            let currentDict = primaryDisplay["Current Space"] as? [String: Any]
            let currentID = (currentDict?["id64"] as? Int) ?? (currentDict?["ManagedSpaceID"] as? Int) ?? -1
            let spaces = primaryDisplay["Spaces"] as? [[String: Any]] ?? []

            for (posIdx, sp) in spaces.enumerated() {
                let spID = (sp["id64"] as? Int) ?? (sp["ManagedSpaceID"] as? Int) ?? -1
                let spType = (sp["type"] as? Int) ?? 0
                let isFullscreen = (spType == 4)
                if !isFullscreen {
                    desktopCounter += 1
                }
                rawSpaces.append(RawSpace(
                    id: spID,
                    index: desktopCounter,
                    positionIndex: posIdx,
                    displayUUID: displayUUID,
                    isFullscreen: isFullscreen,
                    isCurrent: spID == currentID
                ))
            }
        }

        // Build per-space visible (non-minimized) window ID sets when filtering minimized windows out
        var visibleWindowsBySpace: [Int: Set<Int>] = [:]
        var allVisibleWindowIDs: Set<Int> = []
        if !includeMinimized {
            for sp in rawSpaces {
                let wids = skyLight.copyVisibleWindowIDs(cid: cid, spaceID: sp.id)
                visibleWindowsBySpace[sp.id] = wids
                allVisibleWindowIDs.formUnion(wids)
            }
        }

        // Collect regular app windows metadata via CGWindowList
        guard let windowList = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return rawSpaces.map {
                SpaceItem(
                    id: $0.id,
                    index: $0.index,
                    positionIndex: $0.positionIndex,
                    displayUUID: $0.displayUUID,
                    isFullscreen: $0.isFullscreen,
                    isCurrent: $0.isCurrent,
                    apps: []
                )
            }
        }

        // Map: spaceID -> [appKey: (pid, name, icon, count, firstSeenOrder)]
        struct AppAcc {
            let pid: pid_t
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
                  let pid = win[kCGWindowOwnerPID as String] as? pid_t,
                  let owner = win[kCGWindowOwnerName as String] as? String else {
                continue
            }

            if !includeMinimized && !allVisibleWindowIDs.contains(wid) {
                continue
            }

            if ignoredOwners.contains(owner) { continue }

            if let bounds = win[kCGWindowBounds as String] as? [String: Any],
               let w = bounds["Width"] as? Double,
               let h = bounds["Height"] as? Double {
                // Filter tiny helper strips (e.g. Chrome's off-screen 415x84 helper)
                let minW: Double = includeMinimized ? 200 : 50
                let minH: Double = includeMinimized ? 120 : 50
                if w < minW || h < minH { continue }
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

            // Skip menu bar / background-only daemons; skip hidden apps (Cmd+H) in visible-only mode
            if let app = runningApp {
                if app.activationPolicy != .regular {
                    continue
                }
                if !includeMinimized && app.isHidden {
                    continue
                }
            }

            let appKey = runningApp?.bundleIdentifier ?? owner
            let appName = runningApp?.localizedName ?? owner
            let appIcon = runningApp?.icon ?? NSWorkspace.shared.icon(for: .applicationBundle)

            let targetSpaceIDs: [Int]
            if includeMinimized {
                targetSpaceIDs = skyLight.copySpacesForWindow(cid: cid, windowID: wid)
            } else {
                targetSpaceIDs = rawSpaces.compactMap { sp in
                    visibleWindowsBySpace[sp.id]?.contains(wid) == true ? sp.id : nil
                }
            }

            for sid in targetSpaceIDs {
                var dict = spaceAppMap[sid] ?? [:]
                if var existing = dict[appKey] {
                    existing.count += 1
                    dict[appKey] = existing
                } else {
                    orderCounter += 1
                    dict[appKey] = AppAcc(pid: pid, name: appName, icon: appIcon, count: 1, order: orderCounter)
                }
                spaceAppMap[sid] = dict
            }
        }

        return rawSpaces.map { sp in
            let dict = spaceAppMap[sp.id] ?? [:]
            let sortedApps = dict.map { (key, acc) in
                (acc.order, AppEntry(id: key, pid: acc.pid, name: acc.name, icon: acc.icon, windowCount: acc.count))
            }
            .sorted { $0.0 < $1.0 }
            .map { $0.1 }

            return SpaceItem(
                id: sp.id,
                index: sp.index,
                positionIndex: sp.positionIndex,
                displayUUID: sp.displayUUID,
                isFullscreen: sp.isFullscreen,
                isCurrent: sp.isCurrent,
                apps: sortedApps
            )
        }
    }
}
