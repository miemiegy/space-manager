<p align="center">
  <img src="Resources/AppIcon-1024.png" width="112" height="112" alt="Space Manager Icon" />
</p>

<h1 align="center">Space Manager</h1>

<p align="center">
  <strong>See which apps are in each desktop Space at a glance inside macOS Mission Control.</strong>
</p>

<p align="center">
  <strong>English</strong> | <a href="README_CN.md">简体中文</a>
</p>

<p align="center">
  <img src="Resources/preview.gif" width="85%" alt="Space Manager Demo in Mission Control" />
</p>

---

## What It Does

Swipe up with three fingers to open macOS Mission Control as usual—**Space Manager** quietly shows a slim dark capsule bar listing every non-empty desktop Space and its app icons, so you never have to guess which Space holds which app.

- **Native gesture, zero friction**: works with your native three-finger swipe up; disappears cleanly on exit.
- **Click to jump**: click any Space to switch directly to it, or click an app icon to jump straight to that app and bring it to front.
- **Clean & clear**: hides empty Spaces, shows crisp app icons with window counts, and reveals the app name on hover.
- **Flexible menu bar options**: toggle Top/Bottom position, include minimized/hidden windows, Launch at Login, and optional Accessibility mode for precise multi-Space same-app switching.
- **Lightweight & privacy-friendly**: native Swift app, no SIP disable or Screen Recording permission required.

## Download

Download the latest universal `.dmg` (Apple Silicon & Intel, **macOS 26+**) from [Releases](https://github.com/mieyangzai/space-manager/releases).

> **Note:** The current release (`v0.2.2`) is verified on **macOS 26+**. Compatibility for **macOS 15 (Sequoia)** is in progress on the `fix/macos-15-support` branch, and **macOS 14** has not been tested yet.

## Build from Source

Requires **macOS 26+** and Swift 5.10+.

```bash
git clone https://github.com/mieyangzai/space-manager.git
cd space-manager
./scripts/build-app.sh && open build/SpaceManager.app
```

> Curious about the internals? See [docs/technical-design.md](docs/technical-design.md).

## License

[MIT](LICENSE)
