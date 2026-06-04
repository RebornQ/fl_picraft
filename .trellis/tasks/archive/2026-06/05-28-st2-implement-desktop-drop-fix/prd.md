# ST2 实施桌面端拖拽修复

## Goal

基于 ST1 的 `research/diagnosis.md` 结论，**最小入侵地修复**桌面三端拖拽
不生效问题。所有 AC 必须在 macOS 上手动验证通过；Windows / Linux 按可
构建+按钮导入正常作为下限门槛。

## Parent Task

`.trellis/tasks/05-28-desktop-drag-drop-import/`

## Blocked By

- `.trellis/tasks/05-28-st1-diagnose-desktop-drop/`（必须先输出 diagnosis.md）

## Scope (根因分支)

实施细节**待 ST1 结论填充**。可能的修复分支：

### 分支 A：仅需 clean rebuild
- `flutter clean` + `flutter pub get` + `pod install` 后即可工作
- ST2 工作内容降级为：把"重建步骤"写进 README 的"开发者准备"或
  `.trellis/spec/frontend/dependencies-and-platforms.md`
- 不改业务代码

### 分支 B：widget 树挂载时序
- 把 DropRegion 提升到更稳定的层级（保持 sessionKind 路由分发）
- 或在 ImageDropZone 包一个 `KeepAlive` / 加 `GlobalKey` 让重建时不丢
  native 注册
- 改动文件：`image_drop_zone.dart`、可能涉及 `app_shell.dart` 或
  路由 builder

### 分支 C：macOS 原生 Info.plist 缺项
- 在 `macos/Runner/Info.plist` 增补 `CFBundleDocumentTypes` 或
  `LSItemContentTypes` 让 OS 知道窗口接受 image 类型
- 改动文件：`macos/Runner/Info.plist`
- 同步检查 Windows runner（`windows/runner/win32_window.cpp`/manifest）
  和 Linux 的 GdkWindow accept 配置

### 分支 D：版本兼容/插件 bug
- 锁定可工作版本（如降级或升级到 git ref）
- 改动文件：`pubspec.yaml`、`pubspec.lock`

> ST2 实施前**必须**根据 diagnosis.md 选定一个主分支，且在本 PRD 的
> 「## Decision」节回填实际方案与改动列表。

## Requirements

- 修复后三端能从系统文件管理器拖单/多张图到目标编辑器
- 不破坏现有按钮导入、剪贴板粘贴、相册选择回归
- 不引入新的拖拽库
- 临时仪表化（debugPrint）必须清理或转 debug-only

## Acceptance Criteria

- [ ] 父任务 AC1~AC5 全部通过
- [ ] `flutter analyze` + `flutter test` 全绿
- [ ] 若改动了原生文件：CHANGELOG 在父任务 PRD 中记录

## Definition of Done

- 本 PRD 的「## Decision」节回填了实际方案
- 修复在 macOS 上手动验证通过
- 临时 debug 代码已清理
- 通知 ST3 接手验证 + spec 增补

## Decision (ADR-lite — 待回填)

**Context**: <从 diagnosis.md 复制>
**Decision**: 选择分支 ___（A/B/C/D）
**Consequences**: <实际改动范围、潜在副作用>
