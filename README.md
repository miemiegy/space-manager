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
  <img src="Resources/preview.jpg" width="100%" alt="Space Manager Preview in Mission Control" />
</p>

---

## What It Does

Swipe up with three fingers to open macOS Mission Control as usual—**Space Manager** quietly shows a slim dark capsule bar listing every non-empty desktop Space and its app icons, so you never have to guess which Space holds which app.

- **Native gesture, zero friction**: works with your native three-finger swipe up; disappears cleanly on exit.
- **Clean & clear**: hides empty Spaces, shows crisp app icons with window counts, and reveals the app name on hover.
- **Flexible menu bar options**: toggle Top/Bottom position, include minimized/hidden windows, and Launch at Login.
- **Lightweight & privacy-friendly**: native Swift app, no SIP disable, no Screen Recording or Accessibility permissions required.

## Install

1. Download `SpaceManager-vX.Y.Z-macOS-arm64.dmg` from [Releases](https://github.com/miemiegy/space-manager/releases).
2. Open the `.dmg` and drag `SpaceManager.app` into `/Applications`.
3. Since this open-source app is not notarized with a paid Apple Developer account, run this once in Terminal if macOS blocks the first launch:
   ```bash
   xattr -cr /Applications/SpaceManager.app
   ```

## Build from Source

Requires macOS 14+ and Swift 5.10+.

```bash
git clone https://github.com/miemiegy/space-manager.git
cd space-manager
./scripts/build-app.sh && open build/SpaceManager.app
```

> Curious about the internals? See [docs/technical-design.md](docs/technical-design.md).

## License

[MIT](LICENSE)
