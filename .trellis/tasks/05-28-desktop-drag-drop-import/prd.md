# 桌面端拖拽导入图片修复

## Goal

让 macOS / Windows / Linux 用户能够直接把系统文件管理器中的图片**拖拽**到
**长图拼接编辑器**或**宫格切图编辑器**完成导入。当前所有桌面三端「应用窗口
完全不响应拖拽（连光标都不变）」——脚手架代码已完整，原生注册已存在，但
OS 不把窗口视为 drop target。

## What I already know

代码层面，拖拽导入的脚手架**已经存在且看起来正确**：

- `pubspec.yaml`：`super_drag_and_drop: ^0.9.0`（已解析到 0.9.1，pub.dev 最新）
  + `super_clipboard: ^0.9.0` + `super_native_extensions: 0.9.1`。
- `lib/features/image_import/data/datasources/drag_drop_datasource.dart`：8 种
  图片格式 + 字节读取链路完整。
- `lib/features/image_import/presentation/widgets/image_drop_zone.dart`：
  `DropRegion` 包装，回调 → `addFromDrop(raw)`。
- 已挂载位置：
  - `stitch_editor_screen.dart:221`（长图拼接编辑器 body）
  - `grid_editor_screen.dart:266`（宫格切图编辑器 body）
- 平台原生注册（已确认）：
  - `macos/Flutter/GeneratedPluginRegistrant.swift` → 含
    `SuperNativeExtensionsPlugin.register(...)`
  - `windows/flutter/generated_plugin_registrant.cc` → 含
    `SuperNativeExtensionsPluginCApiRegisterWithRegistrar(...)`
  - `linux/flutter/generated_plugin_registrant.cc` → 含
    `super_native_extensions_plugin_register_with_registrar(...)`
- macOS entitlements（debug + release）已开启
  `com.apple.security.files.user-selected.read-write` +
  `com.apple.security.files.downloads.read-write`；deployment target = 11.0。
- 工具链：Flutter 3.38.9 stable + Rust 1.94.0。
- 既有 spec：`.trellis/spec/frontend/dependencies-and-platforms.md` 已经记录
  super_drag_and_drop 是 desktop+mobile+web 统一首选。

## 已确认的用户输入

- **平台范围**：macOS、Windows、Linux 三端都要支持。
- **目标页面**：长图拼接编辑器（`/stitch`、`/m/stitch`）+ 宫格切图编辑器
  （`/grid`、`/m/grid`）。**首页 / AppShell 不在本轮范围**。
- **症状**：应用窗口**完全不响应**拖拽——光标都不变（即 OS 根本不把窗口
  视为 drop target；不是 `evaluateDropOver` 返回 `none`、也不是 `addFromDrop`
  失败那种"事件收到了但下游出错"）。

## Requirements (locked)

- R1: 在 macOS / Windows / Linux 三端均能从系统文件管理器拖拽**单张或多张**
  图片到目标编辑器，完成与按钮导入等价的导入流程。
- R2: 拖拽时光标必须有可视反馈（hover 显示 copy 操作）。
- R3: 不允许跨编辑器串扰（stitch 拖入只进 stitch，grid 拖入只进 grid）——
  当前 `sessionKind` 已经强制；继续保持。
- R4: 与现有 `image_import` 流程共享同一个 controller、错误提示、容量上限。
- R5: 不引入新的拖拽库（保留 super_drag_and_drop 作唯一来源，避免与
  super_clipboard 互冲）。

## Acceptance Criteria (locked)

- [ ] AC1: 在 macOS 上从 Finder 拖一张 PNG 到长图拼接编辑器，光标变为 copy，
      松手后图片成功进入缩略图列表。
- [ ] AC2: 在 macOS 上从 Finder 拖一张 JPEG 到宫格切图编辑器，光标变为 copy，
      松手后图片成功导入并渲染网格预览。
- [ ] AC3: 拖拽 hover 时 `onDragOver` 回调被触发（可通过日志或调试 UI 确认）。
- [ ] AC4: 拖入会话已满时显示「已达上限 N 张」SnackBar，不做无效解码。
- [ ] AC5: 不破坏现有按钮导入、剪贴板粘贴、相册选择三条入口的回归
      （`flutter test` 全绿）。
- [ ] AC6: Windows / Linux 由用户自行回归测试（本仓库主开发环境是 macOS；
      Windows/Linux 验证以「构建可跑+按钮导入正常」为门槛，拖拽实际行为
      用户自检并回写 journal）。

## Definition of Done

- macOS 上手动验证 AC1~AC4 通过
- `flutter analyze` + `flutter test` 全绿
- 若修复涉及原生侧（entitlements / Info.plist / 构建脚本）：在 PRD 记录并
  增补 `.trellis/spec/frontend/dependencies-and-platforms.md` 或
  `component-guidelines.md`
- 诊断脚本/日志在合入前清理或转为 debug-only 路径

## Out of Scope

- 首页 / AppShell 全局拖拽（本轮明确不做）
- Web 端拖拽
- 移动端拖拽（iOS / Android 无桌面拖拽语义）
- 拖入文件夹/递归目录、拖入非图片类型的提示改进
- 换库到 `desktop_drop` 或并行兜底

## Decision (ADR-lite)

**Context**: 拖拽导入脚手架早已写好，但三端 OS 全部不认窗口为 drop target，
光标不变。说明问题不在 Flutter 层下游（onDropOver / extract / controller），
而在 native 注册或 widget 树挂载时序。

**Decision**: 采用 **A. 先诊断再对症下药**——
1. 通过加日志 + clean rebuild + minimal example 对比来定位根因
2. 根据诊断结果选择最小入侵的修复（可能是 entitlements、可能是挂载位置、
   可能是构建脚本，禁止盲目升级或换库）
3. 保留 super_drag_and_drop，不引入 desktop_drop

**ST1 诊断结论（2026-05-29，含一次被证伪的假说）**：

⚠️ 第一个假说「macOS xcconfig 缺 `#include` Pods-Runner」**已被 A/B 实验
证伪**。真相：`macos/Flutter/Flutter-Debug.xcconfig` 自身已 `#include`
Pods-Runner（Flutter 标准生成），CocoaPods 集成一直正常，框架一直被正确
链接。`pod install` 的「base configuration」警告是无害 false alarm。所有
native 试改已恢复，`git status macos/` 干净。

**当前确定的事实**：配置 / 链接 / 插件注册 / 窗口 / entitlements 全部正常
（逐项排除见 diagnosis.md 表格）。根因落在**运行时**，sandbox 无法模拟
Finder 拖文件，需真机日志定位。

**待真机验证的假说（按概率）**：
- H-B（最高）：DropRegion 在 `StatefulShellRoute.indexedStack` 中 attach
  异常（changelog fix #147 同类问题；「光标不变」吻合 onDropOver 未触发）。
- H-A（中）：`_kAcceptedDropFormats` 不接受文件拖拽的 `Formats.fileUri`。
- H-C（低）：hot-reload 破坏 drag context（冷启可排除）。

完整证据链、排除表、真机判读指南：
`.trellis/tasks/05-28-st1-diagnose-desktop-drop/research/diagnosis.md`

**Consequences**:
- ST2 实施分支**不能现在锁定**，必须等真机日志区分 H-A/H-B/H-C 后再选——
  这是从 xcconfig 盲改教训中得到的纪律：无验证不修改。
- 已在 `image_drop_zone.dart` 加 `[DIAG-ST1]` 仪表化（mount / onDropOver /
  onDropLeave / onPerformDrop / extracted），供真机一次性区分假说，ST3 清理。
- ST3 spec 增补内容改为「桌面拖拽真机诊断方法论」+「pod install base-config
  警告是 false alarm」，而非原先的 xcconfig 修复项。

## Implementation Plan (subtasks)

- **ST1 诊断**：在 macOS 上：
  1. 在 `image_drop_zone.dart` 临时加 `debugPrint` 在 `onDropOver` /
     `onPerformDrop` / build 时打印 mount 信息
  2. 执行 `flutter clean && flutter pub get && flutter run -d macos`
     冷启重跑
  3. 进入 `/stitch`，从 Finder 拖 PNG，观察：
     - 光标是否变化（OS 层注册是否生效）
     - 是否打印 onDropOver（widget 层是否收到事件）
     - 若都没有，写一个 minimal example（只在 root MaterialApp 下挂一个
       DropRegion）排除项目深层 widget 树的影响
  4. 把诊断结论与根因写入 `research/diagnosis.md`

- **ST2 修复**：根据 ST1 结论实施最小修复。可能的方向（按概率降序）：
  - clean rebuild 即可解决（构建产物 stale）
  - macOS Info.plist 增补 `CFBundleDocumentTypes`/`NSDocumentTypes` 让 OS
    认窗口为 drop target
  - 把 DropRegion 提升到 `MaterialApp.builder` 层（让 native 注册早于路由
    切换）—— **如果选这个方案，sessionKind 路由必须通过 route inspection
    分发，需要新的 provider/服务**
  - 修复 widget 树重建破坏 native 注册的时序问题

- **ST3 验证 + spec**：
  - macOS AC1~AC4 手动验证
  - `flutter analyze` + `flutter test`
  - 在 `.trellis/spec/frontend/dependencies-and-platforms.md`（或
    `component-guidelines.md`）补一段「desktop drag-drop 配置 checklist」
    避免后来者重复踩坑
  - Windows / Linux 用户自行回归并回写 journal

## Research References

待 ST1 完成后写入：
- `research/diagnosis.md` — 诊断过程 + 根因结论

## Technical Notes

- `super_drag_and_drop` 的 DropRegion 不走 Flutter 手势竞技场，因此可以
  **排除** `grid_preview_canvas.dart:211` 那个 `HitTestBehavior.opaque`
  GestureDetector 干扰拖拽的可能性。
- macOS 沙盒下从外部 drop 进来的文件路径自带 security-scoped 访问权限，
  仅在 drop 事件生命周期内有效。`DragDropDataSource._readFormat` 已经在
  `getFile` 回调里同步 `readAll`，权限窗口内完成读取——这一路径无需改。
- 项目 spec 已经把 `super_drag_and_drop` 锚定为唯一拖拽来源（见
  `dependencies-and-platforms.md` line 34）；本轮不动这个决策。
