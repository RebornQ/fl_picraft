# ST1 诊断桌面端拖拽根因

## Goal

在 macOS 上**定位「应用窗口完全不响应拖拽」的根因**，输出一份
`research/diagnosis.md` 供 ST2 实施修复时直接对症下药。

## Parent Task

`.trellis/tasks/05-28-desktop-drag-drop-import/`

## Diagnostic Steps

按下列顺序执行，每一步收集证据后才进入下一步。**不要在此阶段做修复**——
ST1 只输出诊断结论。

### Step 1: 临时仪表化

在 `lib/features/image_import/presentation/widgets/image_drop_zone.dart`
的 `build` 内加 `debugPrint('[ImageDropZone] mounted: $sessionKind, formats=${dataSource.acceptedFormats.length}');`，
在 `onDropOver` / `onDropLeave` / `onPerformDrop` 各加一行 `debugPrint`。

> 仪表化只在 ST1 中使用，ST3 验证前必须清理或转 debug-only。

### Step 2: Clean Rebuild

```bash
flutter clean
flutter pub get
cd macos && pod install && cd ..   # 双保险刷新原生侧
flutter run -d macos
```

观察启动日志，确认：
- 是否打印 `[ImageDropZone] mounted`（进入 /stitch 或 /grid 时）
- 启动是否有 super_native_extensions 相关警告/错误

### Step 3: 尝试拖拽

进入长图拼接编辑器。从 Finder 拖一张 PNG 到窗口上：

| 观察项 | 含义 |
|--------|------|
| 光标变化（copy 加号） | OS 已认窗口为 drop target ✅ |
| `onDropOver` 日志触发 | DropRegion widget 层正常 ✅ |
| 松手后 `onPerformDrop` 触发 + 图片进列表 | 全链路打通 ✅ |
| 全部无反应 | 原生注册根本没生效，进入 Step 4 |

### Step 4: Minimal Example 对比（仅在 Step 3 完全失败时）

创建临时 `lib/_poc/drop_minimal.dart`：

```dart
import 'package:flutter/material.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

void main() => runApp(MaterialApp(
  home: Scaffold(
    body: DropRegion(
      formats: const [Formats.png, Formats.jpeg],
      onDropOver: (e) => DropOperation.copy,
      onPerformDrop: (e) => print('DROP ${e.session.items.length}'),
      child: Container(color: Colors.amber, alignment: Alignment.center,
        child: const Text('Drop here')),
    ),
  ),
));
```

`flutter run -d macos -t lib/_poc/drop_minimal.dart`，再拖一次：

- minimal example **能拖** → 主项目 widget 树有干扰，重点查
  `AppShell` → `StatefulShellRoute` → 内层 Scaffold → SafeArea → ImageDropZone
  链路；可能是 IndexedStack 切换或 PopScope 拦截
- minimal example **也不能拖** → 原生侧或构建侧问题，重点查
  `macos/Runner/Info.plist`（可能缺 doc types/UTI）、entitlements、
  super_native_extensions native binary 是否真的被链接（用
  `nm Build/Products/Debug/fl_picraft.app/Contents/MacOS/fl_picraft | grep -i super_native` 验证）

> POC 验证完后立即删除 `lib/_poc/drop_minimal.dart`。

### Step 5: 产出诊断报告

在任务目录写 `research/diagnosis.md`，包含：

- 各步骤的实际观察结果（截图或日志片段）
- 根因结论：**A**(stale build) / **B**(widget 树挂载时序) /
  **C**(原生 Info.plist 缺项) / **D**(其他)
- 推荐的 ST2 修复方向（具体到文件级别）

## Acceptance Criteria

- [ ] `research/diagnosis.md` 存在且包含明确根因结论
- [ ] 临时调试代码已记录（ST3 前需要清理）
- [ ] ST2 的实施方向能直接基于 diagnosis.md 落地

## Definition of Done

- ST1 输出文件 (`research/diagnosis.md`) 提交（或至少在工作区）
- 父任务 PRD 的 `## Decision` 节增补根因摘要

## Out of Scope

- 实施任何修复（留给 ST2）
- Windows / Linux 上的复测（macOS 优先；若 macOS 根因明确，跨平台共因或差异
  留给 ST2 评估）
