# Space Manager 技术方案文档（v1）

> **目标**：在 macOS 上保留原生三指上滑进入调度中心（Mission Control）的习惯，同时在调度中心界面叠加展示**每个桌面（Space）里运行了哪些 App**（Dock 风格图标列表，悬停可看 App 名称与窗口数）。

---

## 1. 可行性评估与验证策略

无需关闭 SIP（系统完整性保护）。核心依赖 4 项底层能力：

| 底层能力 | 确定性 | 实现方式 | 兜底策略 |
| :--- | :---: | :--- | :--- |
| **1. 获取所有桌面列表（含顺序）** | 高 | 动态加载系统私有框架 `SkyLight` | 跨版本成熟稳定 |
| **2. 获取每个桌面里有哪些 App** | 高 | `SkyLight` 窗口归属映射 + `CGWindowList` + `NSRunningApplication` | 辅以 Accessibility API 补全 |
| **3. 感知进入/退出原生调度中心** | 需本机实测 | 监听 `Dock` 进程在 Mission Control 下的覆盖层窗口 | 结合触控板手势事件辅助 |
| **4. 浮层在调度中心内保持可见** | 需本机实测 | 无激活 `NSPanel` + 高窗口层级 + `.stationary` | 若系统屏蔽，切换为自定义总览浮层 |

---

## 2. 技术栈选型

- **语言与框架**：纯原生 Swift 6 + AppKit + SwiftUI（Swift Package Manager 构建）
- **AppKit**：菜单栏图标（`NSStatusItem`）、悬浮窗容器（`NSPanel`）、毛玻璃背景（`NSVisualEffectView`）、系统底层状态监听
- **SwiftUI**：浮层内部 UI 渲染（桌面卡片、Dock 风格 App 图标列表、悬停 Tooltip、淡入淡出动画）

---

## 3. 系统架构

```mermaid
flowchart LR
    subgraph System["macOS 底层"]
        SL["SkyLight.framework<br/>(Spaces 与窗口归属)"]
        CG["CoreGraphics / AppKit<br/>(窗口信息与 App 图标)"]
        Dock["Dock / WindowServer<br/>(Mission Control 状态)"]
    end

    subgraph Core["SpaceManager 核心层"]
        Detector["MissionControlDetector<br/>状态检测器"]
        Tracker["SpaceWindowTracker<br/>桌面-App 数据采集器"]
        Filter["WindowFilter & Aggregator<br/>去噪过滤与按 App 聚合"]
    end

    subgraph UI["展示层"]
        Panel["OverlayPanelController<br/>(NSPanel 高层级悬浮窗)"]
        View["SpacesOverlayView<br/>(SwiftUI 毛玻璃条)"]
        Menu["StatusBarController<br/>(菜单栏常驻入口)"]
    end

    Dock --> Detector
    SL --> Tracker
    CG --> Tracker
    Tracker --> Filter
    Detector -- "进入 / 退出事件" --> Panel
    Filter -- "SpaceSnapshot[]" --> View
    Panel --> View
    Menu --> Panel
```

---

## 4. 核心模块设计

### 4.1 桌面与窗口采集（`SpaceWindowTracker`）
通过 `dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)` 动态绑定：
- `SLSMainConnectionID()`
- `SLSCopyManagedDisplaySpaces()`
- `SLSCopyWindowsWithOptionsAndTags()` / `SLSCopySpacesForWindows()`
- 配合 `CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID)` 与 `NSRunningApplication` 映射 App 名称、Bundle ID 与高清图标。

### 4.2 窗口去噪与聚合（`WindowFilter`）
- 仅保留常规用户窗口（`kCGWindowLayer == 0`）
- 过滤系统宿主进程（`Dock`、`Window Server`、`Control Center`、`Notification Center` 等）与极小不可见浮层
- 同一桌面内按 App 分组去重并统计窗口数

### 4.3 调度中心状态监听（`MissionControlDetector`）
- 检测 `Dock` 进程在进入 Mission Control 时创建的系统覆盖层窗口，低开销触发浮层显示/隐藏。

### 4.4 悬浮窗展示（`OverlayPanelController`）
- 无激活无边框 `NSPanel`，配置高层级与 `[.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]`。

---

## 5. 分阶段计划

1. **Phase 0**：本机 `macOS 27.2.1` 底层 PoC 验证（SkyLight 数据采集 + Mission Control 检测 + 浮层穿透显示）
2. **Phase 1**：搭建正式 Swift 项目结构与 MVP 菜单栏应用（毛玻璃浮层 + Dock 风格 App 图标 + 悬停 Tooltip）
3. **Phase 2**：布局精调、多显示器适配与按需扩展（如点击切换桌面、自定义桌面名称）
