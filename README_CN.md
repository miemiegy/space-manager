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
  <img src="Resources/preview.gif" width="85%" alt="Space Manager 调度中心演示动画" />
</p>

---

## 这是什么？

照常三指上滑进入 macOS 原生调度中心，**Space Manager** 会自动浮现一条极简深色磨砂胶囊条，直接列出每个有程序的桌面及其 App 图标，不再需要挨个点开猜哪个桌面放了什么软件。

- **保留原生习惯**：照常三指上滑触发，退出调度中心自动收起，零学习成本。
- **点击直达**：点击任意桌面卡片即可平滑切换到该桌面，点击具体 App 图标直接跳转并置顶该程序。
- **一眼看清**：自动隐藏空桌面，展示高清 App 图标与多窗口角标，悬停显示 App 名称与窗口数。
- **实用小设置**：菜单栏支持切换顶部/底部位置、是否包含最小化/隐藏窗口、开机自动启动，以及可选辅助功能以精准区分同名多桌面。
- **轻量无负担**：纯原生 Swift 开发，无需关闭 SIP，无需屏幕录制权限。

## 下载

前往 [Releases](https://github.com/mieyangzai/space-manager/releases) 下载最新通用版 `.dmg` 安装包（支持 Apple Silicon 与 Intel，**macOS 26+**）。

> **说明**：当前发布版本（`v0.2.2`）仅在 **macOS 26+** 上验证可用；**macOS 15 (Sequoia)** 兼容正在 `fix/macos-15-support` 分支测试中，**macOS 14** 尚未实测。

## 本地构建

环境要求：**macOS 26+**、Swift 5.10+。

```bash
git clone https://github.com/mieyangzai/space-manager.git
cd space-manager
./scripts/build-app.sh && open build/SpaceManager.app
```

> 想了解底层实现细节可查阅 [docs/technical-design.md](docs/technical-design.md)。

## 开源协议

[MIT](LICENSE)
