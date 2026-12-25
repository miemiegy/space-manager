# macOS 15 兼容进展与回归说明（`fix/macos-15-support`）

> 本文档记录本次在 Intel Mac（`macOS 15.8.4`）上的问题定位、修复内容与待办清单，方便后续在 **Apple Silicon（macOS 26+）** 机器上继续回归测试与合入发版。

## 1. 背景与根因

- 用户在 **Intel Mac（`x86_64`、`macOS 15.8.4` Sequoia）** 上安装原版 `v0.2.2` 后，三指上滑进入调度中心时悬浮条完全不出现。
- **根因是 macOS 系统版本差异，不是芯片架构差异**（原 `scripts/build-app.sh` 已默认构建 `arm64 + x86_64` Universal 二进制）：
  1. 原版 `v0.2.2` 仅检测 `macOS 26/27+` 的 `WindowManager` 窗口（`layer 14` Spaces Bar / `layer 19` ExposeShieldWindow）。
  2. 在 `macOS 15.8.4` 上，调度中心窗口归属 `com.apple.dock`（中文系统 owner 名为 `"程序坞"`，必须按 PID 匹配）。
  3. **交互时窗口层变化**：刚进入/静止时为全屏 `L=18` ×1 + 全屏 `L=20` ×2+；**移动鼠标时**其中一个全屏 `L=20` 会降级为全屏 `L=0`（变成 `L=18` ×1 + `L=20` ×1 + `L=0` ×1）。
  4. **窗口事件路由限制**：
     - 保留 `.stationary` 时悬浮条可见，但 `macOS 15` 调度中心不给 `NSPanel` 派发 hover/click；
     - 去掉 `.stationary` 但复用启动时创建的旧窗口，进入调度中心时会被系统藏起，退出桌面时闪一下；
     - `mc=true` 期间 `NSEvent.addGlobalMonitorForEvents` 也被拦截（直到退出调度中心才收到事件）。

## 2. 本分支改动清单（commit `0052ae4`）

| 文件 | 改动要点 |
| --- | --- |
| `Sources/SpaceManager/Core/MissionControlDetector.swift` | 抽出 `inspectWindowState()`；保留 `WindowManager` 检测（macOS 26+），新增 `com.apple.dock`（按 PID）兜底，使用 Quartz/AppKit 坐标对齐的 `screenIndex` 匹配同屏全屏窗口，条件为 `L=18` 存在、`L=20 >= 1` 且 `L=20 + L=0 >= 2`。 |
| `Sources/SpaceManager/UI/OverlayPanelController.swift` | 移除 `.stationary`，改为 `show()` 时按需创建新 `NSPanel`、`hide()` 时 `orderOut(nil)` 销毁；使用 `FirstMouseHostingView`（`acceptsFirstMouse -> true`）+ 容器约束固定尺寸；`show()` 期间启动 `25ms` `NSEvent.mouseLocation` 悬停轮询（零权限驱动高亮与 Tooltip）；已授权辅助功能时挂载临时 `CGEventTap` 吞掉胶囊条上的 `leftMouseDown`/`leftMouseUp` 实现零穿透点击，未授权时回退 `globalClickMonitor`。 |
| `Sources/SpaceManager/UI/SpacesOverlayView.swift` | 新增 `HitTargetsPreferenceKey` 与 `overlay` 坐标系，上报每个桌面卡片与 App 图标矩形；支持外部悬停状态（`hoveredSpaceID` / `hoveredAppKey`）与原生 `onHover` 协同。 |
| `Sources/SpaceManager/Core/SpaceSwitcher.swift` | `isMissionControlStillVisible()` 复用 `MissionControlDetector.inspectWindowState()`；退出调度中心后的等待时间从 `0.18s` 调整为 `0.35s`（匹配 macOS 15 退出动画耗时）。 |

> 注意：`main` 分支（commit `8e47a35`）仅更新了中英文 README，暂标明 `v0.2.2` 仅在 **macOS 26+** 验证可用，并提示 `macOS 15` 兼容在本分支测试中。

## 3. 已验证状态（Intel `macOS 15.8.4`）

- [x] 三指上滑正常弹出悬浮条，移动鼠标不消失
- [x] 退出调度中心干净收起，不再闪一下
- [x] 悬停高亮、图标放大、App 名称 Tooltip 正常（零权限）
- [x] 授予辅助功能权限后，点击桌面卡片与 App 图标可零穿透正常跳转
- [x] `SkyLight` 接口与 Universal 构建方案正常（打包只需一个 Universal `.dmg`）

## 4. 在 M 系列（macOS 26+）上的回归测试清单

- [ ] **构建运行**：`./scripts/build-app.sh && open build/SpaceManager.app`
- [ ] **弹出与收起**：三指上滑弹出、移动鼠标保持显示、退出调度中心不闪烁
- [ ] **悬停与点击**：悬停高亮/放大/Tooltip 无闪烁冲突；点击桌面卡片与 App 图标无重复触发、跳转正常
- [ ] **未授权辅助功能表现**：在 macOS 26+ 未授权辅助功能时，原生 `SwiftUI` 点击是否仍正常工作（如出现重复触发或兼容性问题，可用 `if #available(macOS 26, *)` 分流：`macOS 26+` 保持原 `.stationary` + 原生事件路径，`macOS 15` 走本分支按需创建 + 轮询 + `CGEventTap` 路径）
- [ ] **顶部位置间距**：分别在 macOS 26+ 与 macOS 15 上确认胶囊条与原生 Spaces Bar 间距是否合适

## 5. 已知踩坑与提醒

1. **不需要拆长期分支或拆多个安装包**：代码在同一二进制里通过运行时分支兼容 `macOS 15` 与 `macOS 26+`，发版依然只需打一个 **Universal（`arm64 + x86_64`）`.dmg`**。
2. **辅助功能权限与 ad-hoc 签名**：每次重新编译都会改变 ad-hoc 签名哈希，导致 macOS TCC 辅助功能勾选失效；且同一台机器若同时存在 `/Applications/SpaceManager.app` 与 `build/SpaceManager.app`（同 Bundle ID），极易授权错对象。测试或正式安装后只保留一份，必要时执行 `tccutil reset Accessibility com.miemiegy.SpaceManager`。
3. **本分支 `macOS 14` 尚未真机实测**，若无实测数据，README 建议写明支持 `macOS 15` 与 `macOS 26+`（`macOS 14` 待验证）。

## 6. 后续待办（TODO）

- [ ] 在 Apple Silicon（`macOS 26+`）完成第 4 节全部回归测试
- [ ] （可选）在 `macOS 15` 额外验证三指下滑 **App Exposé** 是否会误弹出（目前按 `L=18` + `L=20 >= 1` + `L=20 + L=0 >= 2` 区分）
- [ ] （可选）如需要在 `macOS 15` 上微调未授权辅助功能时的菜单栏提示文案（明确标注开启辅助功能可获得调度中心零穿透点击）
- [ ] 将 `fix/macos-15-support` 合并回 `main`（注意解决 README 冲突）
- [ ] 更新 `README.md` / `README_CN.md`：标明已支持 `macOS 15`（需辅助功能实现零穿透点击）与 `macOS 26+`
- [ ] 视情况更新 `Package.swift` / `Info.plist` 版本号并打包发布 `v0.2.3` Universal `.dmg`
- [ ] 合并发版后可删除本文件，或将其精简合并入正式开发文档
