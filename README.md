# Space Manager

一个轻量、原生的 macOS 菜单栏工具：保留原生三指上滑进入调度中心（Mission Control）的体验，并在调度中心界面自动浮现一条超薄深色胶囊条，一眼展示**每个非空桌面（Space）中正在运行的 App 图标列表**。

## 核心特性

- **无感触发**：保留原生三指上滑手势，进入调度中心 0ms 瞬出，点击/按 Esc/切换空间即刻收起
- **高对比度紧凑条**：自动隐藏空桌面，展示每个有 App 桌面的高清图标与多窗口角标，悬停查看 `App 名称 · 窗口数`
- **多屏与刘海自适应**：自动识别刘海屏/无刘海屏顶栏高度与当前鼠标所在显示器，支持菜单栏切换顶部/底部显示位置
- **轻量原生**：纯 Swift + AppKit + SwiftUI，无需关闭 SIP，低内存常驻菜单栏

## 本地构建与运行

```bash
./scripts/build-app.sh
open build/SpaceManager.app
```

> 可将 `build/SpaceManager.app` 拖入 `/Applications` 目录常驻使用。

## 文档

- [技术方案文档](docs/technical-design.md)
