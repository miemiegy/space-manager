<p align="center">
  <img src="Resources/AppIcon-1024.png" width="128" height="128" alt="Space Manager Icon" />
</p>

<h1 align="center">Space Manager</h1>

<p align="center">
  A lightweight, native macOS menu bar utility that enhances Mission Control:<br/>
  keep your native three-finger swipe up gesture, and see which apps are running in every non-empty Space at a glance.
</p>

<p align="center">
  <strong>English</strong> | <a href="README_CN.md">简体中文</a>
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-macOS%2014%2B-blue?style=flat-square" />
  <img alt="Language" src="https://img.shields.io/badge/Swift-5.10%2B-orange?style=flat-square" />
  <img alt="SIP" src="https://img.shields.io/badge/SIP-No%20Disable%20Required-brightgreen?style=flat-square" />
  <img alt="License" src="https://img.shields.io/badge/license-MIT-lightgrey?style=flat-square" />
</p>

---

## Why Space Manager?

When working across 5–10 macOS virtual desktops (Spaces), swiping up with three fingers into Mission Control only shows a row of plain text labels (`Desktop 1`, `Desktop 2`, `Desktop 3`...) by default—making it hard to tell which apps live in which Space.

**Space Manager** stays completely out of your way until you need it:
- **Zero habit change**: keep using macOS's native three-finger swipe up gesture for Mission Control—no custom shortcuts required.
- **Instant overview**: displays a sleek, ultra-slim dark frosted capsule bar right below the top Spaces bar, listing every non-empty desktop and its high-resolution app icons (hover any icon to see `App Name · Window Count`).
- **Native, lightweight & privacy-friendly**: built purely with Swift + AppKit + SwiftUI. **No SIP disable**, **no Screen Recording permission**, and **no Accessibility permission** required.

---

## Features

- **Zero False Positives & Smooth Transitions**: detects native Mission Control via `WindowManager` system layers—never triggered by auto-hiding Dock or switching Spaces. Pre-warmed snapshot caching ensures instant 0ms entry, and early-exit locking prevents flicker on dismiss.
- **WYSIWYG & Dual Display Modes**: by default, only shows currently visible (non-minimized) windows in each Space while filtering out hidden/helper windows; toggle **"Include Minimized / Hidden Windows"** from the menu bar anytime.
- **High-Contrast Slim Capsule**: dark translucent glass styling that stays crisp on both Light and Dark macOS appearances, automatically hiding empty Spaces.
- **Multi-Display & Notch Aware**: adapts automatically to notched MacBooks and external displays by reading the live `Spaces Bar` height and following the screen under your cursor; switch between Top / Bottom placement from the menu bar.
- **Launch at Login**: native macOS `SMAppService` integration right in the menu bar.

---

## How It Works

Space Manager combines four lightweight native macOS modules (see [docs/technical-design.md](docs/technical-design.md) for details):

```mermaid
flowchart LR
    WM["WindowManager<br/>(layer 14 / 19)"] --> Detector["MissionControlDetector<br/>State Machine"]
    SL["SkyLight.framework<br/>(Spaces & Window Ownership)"] --> Tracker["SpaceWindowTracker<br/>Space & App Aggregator"]
    CG["CGWindowList & AppKit<br/>(Metadata & App Icons)"] --> Tracker
    Detector -- "Enter / Exit Events" --> Panel["OverlayPanelController<br/>Non-Activating High-Level NSPanel"]
    Tracker -- "Cached [SpaceItem]" --> View["SpacesOverlayView<br/>SwiftUI Dark Frosted Capsule"]
    Panel --> View
```

1. **Spaces & App Collection (No SIP Disable)**
   - Dynamically binds `SkyLight.framework` via `dlopen` (`SLSMainConnectionID`, `SLSCopyManagedDisplaySpaces`, `SLSCopyWindowsWithOptionsAndTags` with `options = 0x2` to exclude minimized/helper windows, and `SLSCopySpacesForWindows`).
   - Combines `CGWindowListCopyWindowInfo` and `NSRunningApplication` to group windows per app, count open windows, and fetch native high-DPI icons.
2. **Permission-Free Mission Control Detection**
   - Does not rely on `kCGWindowName` (which requires Screen Recording permission) or Dock windows (which conflict with auto-hiding Dock).
   - Observes macOS `WindowManager`'s dedicated Mission Control layers (`layer == 14` for the Spaces Bar and `layer == 19` for the full-screen shield), paired with a dismissal-lock state machine to prevent bounce-back during exit animations.
3. **Non-Activating Overlay Panel**
   - Uses a custom `NonActivatingPanel` (`canBecomeKey = false`, `canBecomeMain = false`) at `.assistiveTechHighWindow` level with `[.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]`, keeping the overlay visible and unscaled in Mission Control without ever triggering unwanted Space switches.

---

## Installation

### Option 1: Download DMG (Recommended)
1. Download the latest `SpaceManager-vX.Y.Z-macOS-arm64.dmg` from [Releases](https://github.com/miemiegy/space-manager/releases).
2. Open the `.dmg` and drag `SpaceManager.app` into `/Applications`.
3. **First-launch note**: because this open-source app is ad-hoc signed (not notarized with a paid Apple Developer account), if macOS reports it cannot verify the developer or the app is damaged, run this once in Terminal:
   ```bash
   xattr -cr /Applications/SpaceManager.app
   ```
4. Launch `SpaceManager` from `/Applications` and configure **Launch at Login**, **Position (Top / Bottom)**, or **Include Minimized/Hidden Windows** from the menu bar icon.

### Option 2: Build from Source

Requirements: macOS 14+, Swift 5.10+ (Xcode or Command Line Tools).

```bash
git clone https://github.com/miemiegy/space-manager.git
cd space-manager

# Build & bundle build/SpaceManager.app
./scripts/build-app.sh
open build/SpaceManager.app

# Or build a distributable .dmg installer
./scripts/build-dmg.sh 0.1.0
```

---

## Project Structure

```text
space-manager/
├── Package.swift
├── LICENSE
├── README.md                             # English README
├── README_CN.md                          # Simplified Chinese README
├── Resources/
│   ├── AppIcon.icns
│   └── AppIcon-1024.png
├── Sources/SpaceManager/
│   ├── SpaceManagerApp.swift             # Entry point, menu bar UI, SMAppService launch at login
│   ├── Core/
│   │   ├── Models.swift                  # SpaceItem / AppEntry models
│   │   ├── SkyLightBridge.swift          # Dynamic SkyLight.framework bindings
│   │   ├── SpaceWindowTracker.swift      # Space & visible/minimized app aggregation
│   │   └── MissionControlDetector.swift  # WindowManager layer-based state machine
│   └── UI/
│       ├── OverlayPanelController.swift  # Non-activating NSPanel & multi-display positioning
│       └── SpacesOverlayView.swift       # SwiftUI slim dark frosted capsule & hover tooltip
├── scripts/
│   ├── build-app.sh                      # Release build & .app bundler
│   └── build-dmg.sh                      # Drag-and-drop .dmg packager
└── docs/
    └── technical-design.md               # Technical design document
```

---

## License

Released under the [MIT License](LICENSE).
