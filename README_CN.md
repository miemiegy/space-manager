<p align="center">
  <img src="Resources/AppIcon-1024.png" width="112" height="112" alt="Space Manager Icon" />
</p>

<h1 align="center">Space Manager</h1>

<p align="center">
  <strong>在 macOS 调度中心（Mission Control）里，一眼看清每个桌面都有哪些 App。</strong>
</p>

<p align="center">
  <a href="README.md">English</a> | <strong>简体中文</strong>
</p>

<p align="center">
  <img src="Resources/preview.jpg" width="100%" alt="Space Manager 调度中心预览效果" />
</p>

---

## 这是什么？

照常三指上滑进入 macOS 原生调度中心，**Space Manager** 会自动浮现一条极简深色磨砂胶囊条，直接列出每个有程序的桌面及其 App 图标，不再需要挨个点开猜哪个桌面放了什么软件。

- **保留原生习惯**：照常三指上滑触发，退出调度中心自动收起，零学习成本。
- **一眼看清**：自动隐藏空桌面，展示高清 App 图标与多窗口角标，悬停显示 App 名称与窗口数。
- **实用小设置**：菜单栏支持切换顶部/底部位置、是否包含最小化/隐藏窗口、以及开机自动启动。
- **轻量无负担**：纯原生 Swift 开发，无需关闭 SIP，无需屏幕录制或辅助功能权限。

## 安装使用

1. 前往 [Releases](https://github.com/miemiegy/space-manager/releases) 下载最新的 `SpaceManager-vX.Y.Z-macOS-arm64.dmg`。
2. 双击打开 `.dmg`，将 `SpaceManager.app` 拖入 `/Applications` 目录。
3. 因开源项目未购买 Apple 开发者付费公证，首次打开如遇系统拦截提示，在终端执行一次以下命令即可：
   ```bash
   xattr -cr /Applications/SpaceManager.app
   ```

## 本地构建

环境要求：macOS 14+、Swift 5.10+。

```bash
git clone https://github.com/miemiegy/space-manager.git
cd space-manager
./scripts/build-app.sh && open build/SpaceManager.app
```

> 想了解底层实现细节可查阅 [docs/technical-design.md](docs/technical-design.md)。

## 开源协议

[MIT](LICENSE)
