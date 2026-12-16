import CoreGraphics
import Foundation

/// Dynamically binds required SkyLight private framework symbols (no SIP disable required).
final class SkyLightBridge {
    static let shared = SkyLightBridge()

    private typealias SLSMainConnectionIDFunc = @convention(c) () -> Int32
    private typealias SLSCopyManagedDisplaySpacesFunc = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias SLSCopySpacesForWindowsFunc = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias SLSCopyWindowsWithOptionsAndTagsFunc = @convention(c) (
        Int32,
        Int32,
        CFArray,
        UInt32,
        UnsafeMutablePointer<UInt64>,
        UnsafeMutablePointer<UInt64>
    ) -> Unmanaged<CFArray>?

    private let handle: UnsafeMutableRawPointer?
    private let mainConnectionIDFn: SLSMainConnectionIDFunc?
    private let copyManagedDisplaySpacesFn: SLSCopyManagedDisplaySpacesFunc?
    private let copySpacesForWindowsFn: SLSCopySpacesForWindowsFunc?
    private let copyWindowsWithOptionsAndTagsFn: SLSCopyWindowsWithOptionsAndTagsFunc?

    var isAvailable: Bool {
        mainConnectionIDFn != nil && copyManagedDisplaySpacesFn != nil && (copyWindowsWithOptionsAndTagsFn != nil || copySpacesForWindowsFn != nil)
    }

    private init() {
        let path = "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight"
        self.handle = dlopen(path, RTLD_LAZY)
        self.mainConnectionIDFn = SkyLightBridge.loadSymbol(handle, "SLSMainConnectionID", as: SLSMainConnectionIDFunc.self)
        self.copyManagedDisplaySpacesFn = SkyLightBridge.loadSymbol(handle, "SLSCopyManagedDisplaySpaces", as: SLSCopyManagedDisplaySpacesFunc.self)
        self.copySpacesForWindowsFn = SkyLightBridge.loadSymbol(handle, "SLSCopySpacesForWindows", as: SLSCopySpacesForWindowsFunc.self)
        self.copyWindowsWithOptionsAndTagsFn = SkyLightBridge.loadSymbol(handle, "SLSCopyWindowsWithOptionsAndTags", as: SLSCopyWindowsWithOptionsAndTagsFunc.self)
    }

    private static func loadSymbol<T>(_ handle: UnsafeMutableRawPointer?, _ name: String, as type: T.Type) -> T? {
        guard let handle, let sym = dlsym(handle, name) else { return nil }
        return unsafeBitCast(sym, to: type)
    }

    func mainConnectionID() -> Int32? {
        mainConnectionIDFn?()
    }

    func copyManagedDisplaySpaces(cid: Int32) -> [[String: Any]] {
        guard let cf = copyManagedDisplaySpacesFn?(cid)?.takeRetainedValue(),
              let displays = cf as? [[String: Any]] else {
            return []
        }
        return displays
    }

    func copySpacesForWindow(cid: Int32, windowID: Int) -> [Int] {
        let widArray = [NSNumber(value: windowID)] as CFArray
        // Mask 0x7 covers user spaces, fullscreen spaces, and system spaces
        guard let cf = copySpacesForWindowsFn?(cid, 0x7, widArray)?.takeRetainedValue(),
              let spaceIDs = cf as? [Int] else {
            return []
        }
        return spaceIDs
    }

    /// Returns visible (non-minimized, non-hidden) window IDs belonging to a specific Space.
    func copyVisibleWindowIDs(cid: Int32, spaceID: Int) -> Set<Int> {
        guard let fn = copyWindowsWithOptionsAndTagsFn else { return [] }
        var setTags: UInt64 = 0
        var clearTags: UInt64 = 0
        let spaceArray = [NSNumber(value: spaceID)] as CFArray
        // options = 0x2 filters out minimized and off-screen helper windows
        guard let cf = fn(cid, 0, spaceArray, 0x2, &setTags, &clearTags)?.takeRetainedValue(),
              let wids = cf as? [Int] else {
            return []
        }
        return Set(wids)
    }
}
