# Diagnosis: 桌面端拖拽不生效根因

> 状态：**根因已由 macOS 崩溃堆栈决定性确认**（见下方「最终根因」）。
> 是 `irondash_engine_context` 0.5.5 在 macOS 26 Tahoe 上的 weak 引用崩溃，
> 属上游库兼容 bug，非项目代码问题。

## 🎯 最终根因（崩溃堆栈铁证，2026-05-29）

真机跑 POC（`lib/_poc/drop_test.dart`，IndexedStack 外的单一 DropRegion）
**启动即闪退**。解析 `~/Library/Logs/DiagnosticReports/Fl PiCraft-*.ips`：

```
EXC_BAD_ACCESS (SIGSEGV)  KERN_INVALID_ADDRESS at 0x0000000000000008
  libobjc.A.dylib            objc_loadWeakRetained          ← 解引用失效 weak 指针
  irondash_engine_context    +[IrondashEngineContextPlugin getFlutterView:]
  super_native_extensions    irondash_engine_context::…::get_flutter_view
  super_native_extensions    PlatformDropContext::new       ← 创建 drop context
  super_native_extensions    DropManager::new_context       ← 注册 DropRegion 时
  super_native_extensions    DropManager…on_method_call…    ← Dart 端 DropRegion 挂载触发
```

**机制**：DropRegion 挂载 → super_native_extensions 调
`irondash_engine_context.getFlutterView()` 拿 FlutterView 去
`registerForDraggedTypes` → irondash 内部 `objc_loadWeakRetained` 一个**已被
释放的 FlutterView/engine weak 引用** → 解引用 `0x8`（≈nil+ivar offset）→ 段错误。

**环境**（poc.log 头部 + crash 元数据）：
- macOS **26.2 (Tahoe)** / SDK `macosx26.2` / Xcode 26 (`DTXcode 2630`)
- Flutter 3.38.9 + `irondash_engine_context` 0.5.5 + `super_native_extensions` 0.9.1

**为何两个症状同源**：
- POC：DropRegion 首帧即注册，此刻 weak 引用已失效 → **直接崩溃**。
- 主 app：同一条 `getFlutterView` weak 路径在 Tahoe 上失效 → drag 注册到无效
  view（或静默失败）→ **`onDropOver` 永不触发 → 光标不变**。

**上游现状**：`irondash_engine_context` 0.5.5 / `super_native_extensions`
0.9.1 均已是 pub.dev 最新发布版，**无现成修复版可升**。WebSearch 确认
macOS 26 Tahoe 的 ARC 普遍激进回收 dangling weak 引用，暴露大量 Obj-C
teardown 崩溃（OBS / browsers 等同类报告），本 crash 属此类。

**上游 issue #545（决定性）**：`superlistapp/super_native_extensions#545`
标题即 `EXC_BAD_ACCESS … getFlutterView: > objectForKey: > KERN_INVALID_ADDRESS
at 0x8`——与本崩溃**逐字一致**，确认根因 100% 正确。但该 issue **2025-09-12
被 0 评论静默关闭，无关联修复 PR**；且 super_native_extensions 与 irondash
两仓库 commit **均停在 2025-06-11**，此后无任何提交。

→ **结论修正**：上游知道此 bug 但**从未修复、且已停更**。因此「dependency_override
到 git main」无效（main ≈ 已发布版，无 Tahoe 修复）。可行修复收窄为：
①换 `desktop_drop`（独立 native，绕开 irondash 的 weak getFlutterView）；
②自维护 irondash patch（weak→strong / 改 view 获取，需懂 Rust+Swift）；
③暂禁拖拽等生态跟进。社区另有 fork `irondash_plus_engine_context` 0.6.2，
但小众（22 下载）未验证、且包名不同无法直接 override，仅作记录。

**结论**：这是 **上游库 (irondash) × macOS 26 Tahoe 的兼容性 bug**，
不是 fl_picraft 代码问题。修复需在「换库 / git override / 暂时禁用 / 等上游」
之间做依赖策略权衡——交用户决策。

---

> 以下为达成上述结论前的完整排查记录（含一个被证伪的假说），保留以备复盘。

## ⚠️ 诚实记录：第一个假说被实验证伪

**初始假说（错误）**：macOS `Debug/Release.xcconfig` 缺 `#include`
`Pods-Runner.xcconfig` → `super_native_extensions` 没链接 → 拖拽失效。

**证伪过程（A/B 实验）**：
1. 在 `AppInfo.xcconfig`（Runner target 真正的 base config）加了
   `$(CONFIGURATION)` include。
2. 对比实验：**禁用该 include + 全新隔离 DerivedData**
   (`-derivedDataPath /tmp/dd_ab_off`) 跑 `xcodebuild -showBuildSettings`。
3. 结果：`OTHER_LDFLAGS` 仍含全部 10 个 `-framework`（含
   `super_native_extensions`），`PODS_ROOT` 仍有值——**有没有这个 include
   完全一样**。
4. 真相：`macos/Flutter/Flutter-Debug.xcconfig` 自己第一行就
   `#include? "Pods/Target Support Files/Pods-Runner/Pods-Runner.debug.xcconfig"`
   （Flutter 标准生成，Xcode 按 SRCROOT 解析成功），通过 project-base 链
   `Debug.xcconfig → Flutter-Debug.xcconfig` 早已正确集成 CocoaPods。

**结论**：CocoaPods 集成**一直正常**，框架一直被正确链接。`pod install` 的
「did not set the base configuration」警告是**无害的 false alarm**（它只静态
检查 native target 的 `baseConfigurationReference` 是否字面指向 Pods config，
不解析 xcconfig 内部 include；project-base 链已完成集成）。

**所有 native 改动已恢复**：`git status macos/` 干净。教训——配置层缺乏真机
验证时不要盲改；A/B + 隔离环境才能定因果。

## 已排除项（高置信度，均在 sandbox 内验证）

| 假说 | 结论 | 依据 |
|------|------|------|
| xcconfig 缺 pods include | ❌ 证伪 | A/B 实验，框架链接不依赖它 |
| super_native_extensions 没链接 | ❌ 排除 | `OTHER_LDFLAGS` 含 `-framework "super_native_extensions"` ×4 |
| MainFlutterWindow 自定义破坏 drag 注册 | ❌ 排除 | `MainFlutterWindow.swift` 标准：`contentViewController = FlutterViewController()` + 标准 `RegisterGeneratedPlugins`，未替换 contentView |
| 插件未注册 | ❌ 排除 | 三端 GeneratedPluginRegistrant 均含 SuperNativeExtensions |
| entitlements 缺失 | ❌ 排除 | debug+release 均有 `files.user-selected.read-write` |
| 版本过旧 | ❌ 排除 | `^0.9.0` 解析到 0.9.1（pub.dev 最新） |
| DropRegion 代码用法错误 | ❌ 排除 | `image_drop_zone.dart` 相对 HEAD 仅有本次诊断仪表化，HEAD 用法标准 |
| grid GestureDetector 抢手势 | ❌ 排除 | super_drag_and_drop 不走 Flutter 手势竞技场 |

## 待真机验证的假说（按概率排序）

### H-B（最高概率）：DropRegion 在 IndexedStack 中 attach 异常

- 两个编辑器（stitch / grid）都挂了 `ImageDropZone`，且都活在
  `StatefulShellRoute.indexedStack` 的不同 branch 里——**IndexedStack 同时
  保活两个 DropRegion**。
- super_drag_and_drop changelog 有专门的 fix **#147「ensure drop regions
  are attached when invoking events」**——drop region 没正确 attach 时收不到
  任何事件。
- **症状吻合**：用户报告「光标都不变」= OS 没把窗口/区域当 drop target =
  `onDropOver` 根本没被调用。这正是 attach 异常的表现（formats 不匹配会
  显示「禁止」光标，而非「不变」）。

### H-A（中概率）：formats 不接受文件拖拽

- 从 Finder 拖的是**文件**，item 主要提供 `Formats.fileUri`；而
  `_kAcceptedDropFormats` 只列了内容格式（png/jpeg/gif/webp/bmp/tiff/heic/
  heif）。PNG 文件理论上能 `canProvide(Formats.png)`，但若实际不匹配，
  `evaluateDropOver` 返回 `none`。
- **反证**：若是这个原因，光标会变成「禁止」符号（onDropOver 被调但返回
  none），与「光标不变」不完全吻合。所以概率次于 H-B。

### H-C（低概率）：hot-reload 破坏 drag context / stale build

- changelog fix #61「do not recreate drag and drop contexts on hot reload」。
- 若用户用 hot reload 测试而非冷启，可能命中。冷启 (`flutter run`) 可排除。

## 真机诊断步骤（必须由用户执行）

sandbox 无法模拟 Finder 拖文件。已在 `image_drop_zone.dart` 加 `[DIAG-ST1]`
仪表化（mount / onDropOver / onDropLeave / onPerformDrop / extracted）。请：

```bash
flutter clean && flutter pub get
flutter run -d macos          # 必须冷启，不要 hot reload
```

进入「长图拼接」编辑器，从 Finder 拖一张 PNG 到窗口，观察控制台：

| 日志现象 | 指向 | 下一步修复 |
|----------|------|-----------|
| 只有 `mount`，拖动时无 `onDropOver` | **H-B**（attach） | 把 DropRegion 提升出 IndexedStack，或升级/patch super_drag_and_drop，或换 attach 时机 |
| 有 `onDropOver` 但 `decided=DropOperation.none` | **H-A**（formats） | 给 `_kAcceptedDropFormats` 加 `Formats.fileUri` + extract 端读 file URI |
| 有 `onPerformDrop` 但 `extracted=0` | 读取链路 | 修 `_readFirstSupported` / `getFile` |
| 全链路日志都有、图片仍没进列表 | controller/UI | 查 `addFromDrop` 下游 |

把控制台 `[ImageDropZone]` 日志贴回，即可做**确定性**修复（不再盲改）。

## 给 ST2 的指引

ST2 的实施分支**必须**等真机日志确定 H-A / H-B / H-C 后再选。当前 native
配置已确认正常且已恢复干净，无需再动 macOS 工程文件。仪表化保留至 ST3
验证通过后清理。
