<p align="center">
  <img src="Resources/AppIcon-1024.png" width="128" height="128" alt="Space Manager Icon" />
</p>

<h1 align="center">Space Manager</h1>

<p align="center">
  一个极致轻量、纯原生的 macOS 菜单栏工具：<br/>
  保留原生三指上滑进入调度中心（Mission Control）的习惯，在调度中心自动展示每个非空桌面里正在运行的 App 图标。
</p>

<p align="center">
  <a href="README.md">English</a> | <strong>简体中文</strong>
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/platform-macOS%2014%2B-blue?style=flat-square" />
  <img alt="Language" src="https://img.shields.io/badge/Swift-5.10%2B-orange?style=flat-square" />
  <img alt="SIP" src="https://img.shields.io/badge/SIP-No%20Disable%20Required-brightgreen?style=flat-square" />
  <img alt="License" src="https://img.shields.io/badge/license-MIT-lightgrey?style=flat-square" />
</p>

---

## 为什么做这个工具？

在 macOS 上同时开 5～10 个虚拟桌面（Spaces）工作时，三指上滑进入调度中心（Mission Control）默认顶部只有一排小小的文字标签（`桌面 1`、`桌面 2`、`桌面 3`……），很难一眼看清每个桌面里到底放了哪些 App。

**Space Manager** 的目标非常纯粹：
- **不破坏原生习惯**：照常三指上滑进入系统原生调度中心，无需改系统手势、无需记新快捷键；
- **一眼扫清全局**：在调度中心顶栏正下方优雅浮现一条超薄深色磨砂胶囊条，只列出有 App 的桌面及其高清 App 图标，悬停即可查看 `App 名称 · 窗口数`；
- **极致轻量与隐私友好**：纯原生 Swift + AppKit + SwiftUI 构建，**无需关闭 SIP**，**无需申请屏幕录制或辅助功能权限**，低内存常驻菜单栏。

---

## 核心特性

- **零误触发、丝滑进出**：精准识别原生调度中心状态，呼出自动隐藏程序坞或切换桌面绝不误弹；后台缓存预热实现进入瞬间 0ms 弹出，点击窗口 / 按 Esc / 切换桌面时干脆收起不回弹。
- **所见即所得 & 双模式切换**：默认仅显示每个桌面当前展开可见的 App（自动过滤已最小化到程序坞的窗口及无用后台辅助窗口）；菜单栏可一键勾选 **「包含最小化/隐藏窗口」** 切换模式。
- **高对比度紧凑胶囊条**：深色半透明磨砂材质，浅色/深色系统模式下都清晰锐利；自动隐藏空桌面，不遮挡缩略图与窗口预览。
- **多屏与刘海屏自适应**：自动读取当前显示器 `Spaces Bar` 高度与鼠标所在屏幕，支持菜单栏一键切换顶部 / 底部显示位置。
- **原生开机自启**：基于 macOS 官方 `SMAppService` 登录项实现，菜单栏一键勾选。

---

## 实现原理

Space Manager 完全基于 macOS 原生系统能力，核心由 4 个轻量模块协作完成（详细设计见 [docs/technical-design.md](docs/technical-design.md)）：

```mermaid
flowchart LR
    WM["WindowManager<br/>(layer 14 / 19)"] --> Detector["MissionControlDetector<br/>调度中心状态机"]
    SL["SkyLight.framework<br/>(Spaces & 窗口归属)"] --> Tracker["SpaceWindowTracker<br/>桌面与 App 采集"]
    CG["CGWindowList & AppKit<br/>(窗口元数据 & App 图标)"] --> Tracker
    Detector -- "进入 / 退出事件" --> Panel["OverlayPanelController<br/>无激活高层级 NSPanel"]
    Tracker -- "缓存快照 [SpaceItem]" --> View["SpacesOverlayView<br/>SwiftUI 深色磨砂胶囊条"]
    Panel --> View
```

1. **桌面与窗口归属采集（免 SIP）**
   - 通过 `dlopen` 动态绑定系统内置 `SkyLight.framework` 的 `SLSMainConnectionID`、`SLSCopyManagedDisplaySpaces`、`SLSCopyWindowsWithOptionsAndTags`（`options = 0x2` 精准过滤已最小化与离屏辅助窗口）以及 `SLSCopySpacesForWindows`。
   - 配合公开 API `CGWindowListCopyWindowInfo` 和 `NSRunningApplication`，将每个桌面里的窗口按 App 去重聚合，统计窗口数量并获取高清原生图标。
2. **调度中心进出检测（免权限、零误触发）**
   - 不依赖需要屏幕录制权限的窗口标题，也不依赖易与“自动隐藏程序坞”冲突的 Dock 窗口。
   - 直接观测系统 `WindowManager` 进程在进入调度中心时创建的专属层级窗口（`layer == 14` 顶栏与 `layer == 19` 全屏遮罩层），并配合退出锁定状态机防止退出动画期间回弹重现。
3. **不抢焦点的悬浮展示**
   - 使用自定义 `NonActivatingPanel`（覆写 `canBecomeKey = false` / `canBecomeMain = false`），配置 `assistiveTechHighWindow` 窗口层级与 `[.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]`，保证在调度中心内不被系统缩小、也不触发意外空间跳转。

---

## 安装与使用

### 方式一：直接下载 DMG（推荐）
1. 前往 [Releases](https://github.com/miemiegy/space-manager/releases) 下载最新版本的 `SpaceManager-vX.Y.Z-macOS-arm64.dmg`。
2. 双击 `.dmg`，将 `SpaceManager.app` 拖入 `/Applications` 目录。
3. **首次打开说明**：由于本开源项目采用自签名构建（未购买 Apple 开发者公证），首次打开如提示“无法验证开发者”或“已损坏”，在终端执行一次以下命令即可正常启动：
   ```bash
   xattr -cr /Applications/SpaceManager.app
   ```
4. 启动后会在顶部菜单栏显示小图标，可按需开启 **「开机自动启动」**、切换 **「显示位置」** 或勾选 **「包含最小化/隐藏窗口」**。

### 方式二：从源码本地构建

要求：macOS 14+、Swift 5.10+（Xcode 或 Command Line Tools）。

```bash
git clone https://github.com/miemiegy/space-manager.git
cd space-manager

# 编译并打包为 build/SpaceManager.app
./scripts/build-app.sh
open build/SpaceManager.app

# 或者一键构建可分发的 .dmg 安装包
./scripts/build-dmg.sh 0.1.0
```

---

## 项目结构

```text
space-manager/
├── Package.swift
├── LICENSE
├── README.md                             # 英文文档
├── README_CN.md                          # 简体中文文档
├── Resources/
│   ├── AppIcon.icns
│   └── AppIcon-1024.png
├── Sources/SpaceManager/
│   ├── SpaceManagerApp.swift             # 入口、菜单栏控制、SMAppService 开机自启
│   ├── Core/
│   │   ├── Models.swift                  # SpaceItem / AppEntry 数据模型
│   │   ├── SkyLightBridge.swift          # SkyLight 私有框架动态绑定
│   │   ├── SpaceWindowTracker.swift      # 桌面与可见/最小化 App 采集聚合
│   │   └── MissionControlDetector.swift  # WindowManager 调度中心状态机检测
│   └── UI/
│       ├── OverlayPanelController.swift  # 无激活高层级 NSPanel 与多屏/刘海适配
│       └── SpacesOverlayView.swift       # SwiftUI 深色磨砂紧凑胶囊条与悬停提示
├── scripts/
│   ├── build-app.sh                      # Release 编译并打包 .app
│   └── build-dmg.sh                      # 一键生成拖拽式 .dmg 安装包
└── docs/
    └── technical-design.md               # 技术方案设计文档
```

---

## License

本项目基于 [MIT License](LICENSE) 开源。
