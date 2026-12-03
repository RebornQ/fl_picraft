# Journal - Reborn (Part 2)

> Continuation from `journal-1.md` (archived at ~2000 lines)
> Started: 2026-05-23

---



## Session 60: ST4 final + parent close: extended_image migration arc complete

**Date**: 2026-05-23
**Task**: ST4 final + parent close: extended_image migration arc complete
**Branch**: `main`

### Summary

Final subtask of 05-22-brainstorm-fullscreen-preview-extended-image. Three intertwined deliverables in one cohesive cleanup commit (43dd483): (1) Rewrote preview_full_screen_dialog_test.dart from 776→843 lines, 27→25 tests all PASS — implemented failing-tests.md hand-off spec verbatim (16 rewrites + 4 deletions); 9 surviving tests preserved byte-identical; 3 new helpers (_gestureState pins ExtendedImageGesture not ExtendedImage; _primeImageDecode runs precacheImage to swap in real ExtendedImageGesture before ImageStream resolves; _dragFromBy 16-step controlled drag mirrors real user 60fps for ScaleGestureRecognizer arena resolution) inline documented. (2) ADR double update — ADR-0001 frontmatter Superseded by [ADR-0002] (2026-05-23) + new section at file end (original preserved); ADR-0002 new (258 lines) with Context / Decision / Consequences containing Post-ST2 Revision sub-bullet recording 'keep showDialog<void> not migrate to PageRouteBuilder(opaque:false) — main decision held, sub-decision reversed via layered decision-making' / Alternatives (B/C/photo_view_gallery) / Validation / References. (3) PoC cleanup — deleted lib/_poc/extended_image_poc.dart (364 lines, dir gone); removed kDebugMode-gated debug entry from home_screen.dart (foundation.dart import only used for kDebugMode, also removed); preserved archived poc-report.md + failing-tests.md as institutional records. flutter analyze 0 / dart format 0 changed / flutter test 546 PASS / 3 skip benchmark / 0 FAIL. Net stats: 7 files / +1059 / -800 — healthy cleanup. Archived ST4 + parent brainstorm together (parent [4/4 done] after ST4 archive). Closes the entire 4-subtask extended_image migration arc started 2026-05-22. ADR-0001 (Accepted → Superseded by ADR-0002) preserved as historical record.

### Main Changes

(Add details)

### Git Commits

| Hash | Message |
|------|---------|
| `43dd483` | (see git log) |

### Testing

- [OK] (Add test results)

### Status

[OK] **Completed**

### Next Steps

- None - task complete


## Session 61: Export page polish — skeleton copy & disclaimer position

**Date**: 2026-05-23
**Task**: Export page polish — skeleton copy & disclaimer position
**Branch**: `main`

### Summary

Two导出页 UX 微调：(1) PreviewSkeleton loading 文案 '加载中.../刷新中...' → '生成中.../重新生成中...'，与后端'合成新图'的实际语义对齐；(2) SaveDisclaimer 从 _ExportBody 末尾移到首位 (PreviewCard 之上)，让本地隐私承诺先于预览图被读到。保留底部 88dp FAB clearance、未动 PreviewLoading.staleBytes 字段 / SaveDisclaimer / PreviewCard 自身视觉。trellis-implement → trellis-check 全绿 (546 tests pass, analyze clean)。

### Main Changes

(Add details)

### Git Commits

| Hash | Message |
|------|---------|
| `b846c3f` | (see git log) |

### Testing

- [OK] (Add test results)

### Status

[OK] **Completed**

### Next Steps

- None - task complete


## Session 62: 长图拼接 compact 画布主导重设计

**Date**: 2026-05-24
**Task**: 长图拼接 compact 画布主导重设计
**Branch**: `main`

### Summary

重设计 compact 屏宽（<600 dp）下的长图拼接编辑器：用「持久编辑器底栏（3 chip：+ 添加 / 🖼 N/20 / ⚙ 参数）+ 触发式 modal sheets」替代原「strip + canvas + sheet 三段 Column」，画布占屏从 ~29% 提升到 ~72%。导出 CTA 保留在 AppBar action（D-4 反转，对齐 medium 行为）。medium / expanded / large 完全保持现状。新增 5 个 widget（StitchEditorBottomBar / StitchAddActionSheet / StitchImageSheet / StitchParamsSheet / StitchSheetGripHandle）+ 4 个 test 文件，复用 StitchVerticalImageList / StitchControlsPanel 零代码重复。Spec 更新 responsive-layout.md 新增「Mobile-first canvas-dominant editor」pattern + 修订 stitch_editor 行 + 补充 DraggableScrollableSheet 边界（persistent sheet 不要用 / trigger-fired modal 推荐用）。Tooltip 文案 retune「导出每张子图」→「导出拼图」。最终 565 测试全过、analyze clean、format clean。

### Main Changes

(Add details)

### Git Commits

| Hash | Message |
|------|---------|
| `8d4543b` | (see git log) |
| `c956cd8` | (see git log) |

### Testing

- [OK] (Add test results)

### Status

[OK] **Completed**

### Next Steps

- None - task complete


## Session 63: JPG 质量滑块：拖动中不再触发预览重生成，改为 onChangeEnd 提交

**Date**: 2026-05-24
**Task**: JPG 质量滑块：拖动中不再触发预览重生成，改为 onChangeEnd 提交
**Branch**: `main`

### Summary

导出页面 _QualitySlider 从 StatelessWidget 改造为 StatefulWidget：本地 _draftValue 缓冲拖动中值，Slider.onChanged 只 setState 草稿（数字 + 拇指实时跟随），Slider.onChangeEnd 才向上提交 setQuality。didUpdateWidget 在外部 value 变化时同步草稿，覆盖 PNG→JPG 切换与父 rebuild 场景。PreviewController / ExportController / ExportState 全部不动。新增 3 个 widget 测试覆盖 R1/R2/拖回原值短路。在 .trellis/spec/frontend/component-guidelines.md 沉淀新 convention 'Expensive-preview sliders submit on onChangeEnd, not onChanged' 含 What/Why/Example/When to apply/Required tests 五段，约束未来同类滑块。质量门：flutter analyze 0 issues、dart format 0 changes、目标测试 9/9、全套 567/567 通过。

### Main Changes

(Add details)

### Git Commits

| Hash | Message |
|------|---------|
| `bff9dd5` | (see git log) |

### Testing

- [OK] (Add test results)

### Status

[OK] **Completed**

### Next Steps

- None - task complete


## Session 64: 修复 stitch/grid editor AppBar 返回按钮的 go_router pop 崩溃

**Date**: 2026-05-24
**Task**: 修复 stitch/grid editor AppBar 返回按钮的 go_router pop 崩溃
**Branch**: `main`

### Summary

删除 StitchEditorScreen / GridEditorScreen AppBar 的 leading: Navigator.canPop(context) ? IconButton : null 整段（former line 99-106 / 174-181）。原代码企图在 StatefulShellRoute branch root 上条件渲染返回按钮，但 canPop 在某些瞬态（从 /export 返回 / 热重载）短暂返回 true，按钮渲染并被点击时 GoRouter currentConfiguration 已空，触发 _handlePopPageWithRouteMatch 的 isNotEmpty 断言崩溃。修复彻底对齐 spec/frontend/component-guidelines.md 的 'a tab root is not back-able; use the bottom nav instead' 契约——branch root 不应该有返回按钮，由 AppShell.PopScope 统一处理 Android back / iOS edge-swipe 回 home tab。新增 4 个 widget 测试（每 editor 2 个），用 triple-finder 覆盖（AppBar.leading == null + Icons.arrow_back not found + Tooltip 返回 not found）锁定契约。质量门：flutter analyze 0 issues、dart format 0 changes、571/571 全套测试通过（含 4 新增）、AppShell 5/5 PopScope 测试不退化。0 findings during trellis-check audit.

### Main Changes

(Add details)

### Git Commits

| Hash | Message |
|------|---------|
| `1017715` | (see git log) |

### Testing

- [OK] (Add test results)

### Status

[OK] **Completed**

### Next Steps

- None - task complete


## Session 65: 长图拼接工具栏 Tab 化改造

**Date**: 2026-05-26
**Task**: 长图拼接工具栏 Tab 化改造
**Branch**: `main`

### Summary

把 StitchControlsPanel 扁平控件重构为动态 3/4 Tab + 横向卡片。引入原子 setter（selectMovieSubtitleMode / selectNormalMode / toggleOrientation）保证耦合字段单次发射，避免 (horizontal+subtitleOnlyMode=true) 错位帧。基础 Tab 横向卡片（方向 / 普通拼接 / 电影台词）；电影台词卡片在横向模式下隐藏，电影台词 Tab 仅在 subtitleOnlyMode=true 时存在。TabBarView 禁 swipe、TabController length 动态切换（ref.listen + postFrame dispose）。StitchControlsSheet maxHeight 提升到 max(260, min(h*0.30, 400))。新增 3 个卡片 widget + 1 个 setter 测试，删除 stitch_mode_segmented。575 tests pass，analyze/format clean。沉淀两条 spec：state-management.md 加 atomic multi-field setter pattern；component-guidelines.md 加 dynamic TabBar + nested horizontal scroll pattern。

### Main Changes

(Add details)

### Git Commits

| Hash | Message |
|------|---------|
| `620ebb8` | (see git log) |
| `afbadc7` | (see git log) |

### Testing

- [OK] (Add test results)

### Status

[OK] **Completed**

### Next Steps

- None - task complete


## Session 66: Compact 参数面板从 modal 改内联 toggle 容器

**Date**: 2026-05-26
**Task**: Compact 参数面板从 modal 改内联 toggle 容器
**Branch**: `main`

### Summary

把长图拼接编辑器 compact (<600dp) 的参数 sheet 从 showModalBottomSheet 弹窗，改造为内联可折叠 StitchInlineControlsContainer (200dp 固定高度 + AnimatedSize + FadeTransition + ValueKey cross-fade)。新增 stitchControlsInlineVisibleProvider (StateProvider<bool>, 不持久化) 驱动显隐，_ParamsChip 改 ConsumerWidget 实现 FilledButton.icon ⇄ tonalIcon toggle。同步修复 TabBar 不可滚动 (isScrollable: true + tabAlignment: TabAlignment.start) 与滚动时 TabBar 不固定问题——通过 StitchControlsPanel 引入 LayoutBuilder dual-mode 契约，兼容有界 (compact inline) 与无界 (medium sheet / expanded dock 的 SingleChildScrollView) 三种父容器。medium/expanded/large 布局不变；showStitchParamsSheet 函数保留备用。Spec 沉淀：responsive-layout.md 新增 tri-form variant (sheet+inline+panel) 与 LayoutBuilder dual-mode pattern。wireframe 草图同步更新 3 处文本。质量门槛：dart format clean / flutter analyze clean / flutter test 583 passed 0 failed。

### Main Changes

(Add details)

### Git Commits

| Hash | Message |
|------|---------|
| `8d52bd0` | (see git log) |

### Testing

- [OK] (Add test results)

### Status

[OK] **Completed**

### Next Steps

- None - task complete


## Session 67: 移动端拼图入口收纳到二级页面

**Date**: 2026-05-27
**Task**: 移动端拼图入口收纳到二级页面
**Branch**: `main`

### Summary

compact (<600dp) 下把 long-stitch / grid 编辑器从底部导航 tab 收纳为从首页 FeatureCard push 的二级页面：新增 /m/stitch /m/grid 根级 sibling 路由覆盖 AppShell；AppBottomNavBar 在 compact 仅渲染 [功能大全, 设置]，桌面端 4-tab 不变；编辑器顶层 PopScope 用 Navigator.canPop 单一信号驱动 AppBar 返回箭头 + 退出二次确认 + 共享 showDiscardEditorDialog；确认后 controller.clear() + Navigator.pop()。spec 沉淀新 convention，桌面端零退化（608/608 测试 +14 新增）。

### Main Changes

(Add details)

### Git Commits

| Hash | Message |
|------|---------|
| `03e9677` | (see git log) |
| `9de3eb5` | (see git log) |
| `9583992` | (see git log) |

### Testing

- [OK] (Add test results)

### Status

[OK] **Completed**

### Next Steps

- None - task complete


## Session 68: compact long-stitch: auto-expand inline params panel on first image add

**Date**: 2026-05-27
**Task**: compact long-stitch: auto-expand inline params panel on first image add
**Branch**: `main`

### Summary

Wired StitchEditorController's existing ref.listen to flip stitchControlsInlineVisibleProvider on empty↔non-empty image-list edges (compact viewport only; medium/expanded/large untouched). Mid-session add/remove/reorder preserve the user's explicit [⚙ 参数] chip choice via a stateWasEmpty snapshot shared with the subtitle-reset rule. Added 8 controller-level tests covering R3 (auto-expand) / R4 (auto-collapse) / R5 (no clobber) plus first-fire guard and clear→re-import re-expand. Spec updates across three files: component-guidelines.md (compact editor 'auto-expand on image-list edges' UX convention), state-management.md (testing-nuance pointer on the existing ref.listen pattern), quality-guidelines.md (new 'Poke the consumer to fire ref.listen side-effects on lazy Provider.family derivations' pattern with readVisible helper, captured from a 6/8 test-failure debug session). Side commit (436286f): orientation card visual redesign — single distribute glyph replaced with a 1dp-framed box plus dual chevron arrows.

### Main Changes

(Add details)

### Git Commits

| Hash | Message |
|------|---------|
| `a6f0421` | (see git log) |
| `436286f` | (see git log) |

### Testing

- [OK] (Add test results)

### Status

[OK] **Completed**

### Next Steps

- None - task complete


## Session 69: Block save CTA until export preview ready + MD3 disabled tokens

**Date**: 2026-05-28
**Task**: Block save CTA until export preview ready + MD3 disabled tokens
**Branch**: `main`

### Summary

Added canSaveProvider combining (preview is PreviewReady) + !isSaving + canExport; SaveActionButton now consumes it. Applied explicit MD3 disabled tokens (surfaceContainerHighest bg + onSurface@38% fg + elevation: 0) on the FAB so it visibly grays out when not tappable — default Flutter MD3 disabled treatment was too subtle. Override export_screen_a11y_test harness to PreviewReady because MD3 disabled tokens intentionally fail WCAG 4.5:1 (SC 1.4.3 exempts disabled, but Flutter textContrastGuideline doesn't differentiate). Sank two specs in component-guidelines.md: Convention 'Save CTA gated by preview-ready state' and Gotcha 'FAB.extended default disabled tokens too subtle'; cross-referenced in state-management.md NotifierProvider<SealedState> pattern. +17 tests (9 canSaveProvider unit + 8 SaveActionButton widget); 636 total green. flutter analyze 0 / dart format 0 diff.

### Main Changes

(Add details)

### Git Commits

| Hash | Message |
|------|---------|
| `c9ab52d` | (see git log) |

### Testing

- [OK] (Add test results)

### Status

[OK] **Completed**

### Next Steps

- None - task complete


## Session 70: 桌面拖拽修复：换 desktop_drop 绕过 irondash macOS 26 Tahoe 崩溃

**Date**: 2026-06-05
**Task**: 桌面拖拽修复：换 desktop_drop 绕过 irondash macOS 26 Tahoe 崩溃
**Branch**: `main`

### Summary

桌面端拖拽导入不生效。诊断历程：先假设 macOS xcconfig 缺 include Pods-Runner，经 A/B 实验(隔离 DerivedData)证伪——Flutter-Debug.xcconfig 早已 include，CocoaPods 集成一直正常；建 minimal DropRegion POC 真机启动即闪退，解析崩溃报告锁定根因：super_drag_and_drop 的 irondash_engine_context 0.5.5 在 macOS 26 Tahoe 上注册 DropRegion 时, getFlutterView 的 weak FlutterView 引用被 ARC 回收, objc_loadWeakRetained 解引用 nil → EXC_BAD_ACCESS(0x8)；主 app 同路径静默失败致 onDropOver 永不触发(光标不变)。上游 superlistapp/super_native_extensions#545 已知此崩溃但未修复, 两仓库 2025-06 停更。方案：改用 desktop_drop 0.7.1(独立 native, 强引用 FlutterViewController)。关键点：DropTarget enable 门控在 TickerMode.of(context) 上, 防 StatefulShellRoute.indexedStack 下双 DropTarget 广播导致跨编辑器串扰(R3)；macOS security-scoped bookmark 读取 Finder 拖入文件；图片类型过滤移到 Dart 层；保留 super_clipboard。flutter analyze clean, 645 测试通过, 新增 datasource 单测 x9。待用户: macOS 真机最终确认 + Windows/Linux floor 自测(AC6)。教训：配置层无验证不盲改, A/B + 崩溃堆栈定因果。

### Main Changes

(Add details)

### Git Commits

| Hash | Message |
|------|---------|
| `0437d2e` | (see git log) |

### Testing

- [OK] (Add test results)

### Status

[OK] **Completed**

### Next Steps

- None - task complete


## Session 71: 长图导出单次编码与性能基线
<!-- trellis-session: v=2 fp=7d1366d187aff7a9 -->

**Date**: 2026-12-03
**Task**: 长图导出单次编码与性能基线
**Branch**: `main`

### Summary

长图合成和水印在同一后台任务的像素画布上完成，最后只编码一次；保存命中缓存时直接复用预览成品。

### Main Changes

- 拆出可复用的像素水印和最终编码入口，供长图预览、保存及后续宫格迁移使用。

### Git Commits

| Hash | Message |
|------|---------|
| `ce5305a` | feat(export): 长图导出仅编码一次 |

### Testing

- [OK] 全量测试 651 项通过、4 项跳过；静态分析、格式和 git diff --check 通过。
- [OK] 同一台 macOS、同一批 20 张 1080p 截图，首次预览从 13.4–19.8 秒降至 7.9–8.9 秒（对应场景缩短 38%–57%）。

### Status

[OK] **Completed**

### Next Steps

- 宫格子任务复用共享像素处理；性能验收子任务复测关闭 PNG 水印、调整无水印 JPG 画质各慢约 2.3 秒的场景，并核对内存与跨端表现。


## Session 72: 宫格逐格单次编码与按需保存
<!-- trellis-session: v=2 fp=655a799cc1c9cb59 -->

**Date**: 2026-12-03
**Task**: 宫格逐格单次编码与按需保存
**Branch**: `main`

### Summary

宫格底图每批解码一次，每格在内存中完成裁切、圆角和水印后直接编码为最终格式。保存命中预览缓存时复用成品；冷保存按适配器请求渲染，结束后释放会话。

### Git Commits

| Hash | Message |
|------|---------|
| `7f48b0a` | feat(export): 宫格导出逐格单次编码 |

### Testing

- [OK] 全量原生测试 664 项通过、4 项跳过；Chrome 单 ZIP 的九个条目字节与预览一致；浮点 TIFF 带水印的 PNG 和 JPG 与旧路径一致。静态分析、格式和 git diff --check 通过。
- [OK] 同机九宫格首次预览从 1.19–1.53 秒降至 0.74–0.94 秒，各配置耗时缩短 22%–44%；关闭 PNG 水印和调整无水印 JPG 画质的单次测量分别增加 0.17 秒和 0.14 秒。

### Status

[OK] **Completed**

### Next Steps

- 在跨端验收中复测长图与宫格设置刷新、保存、峰值内存和浏览器响应；单独核对多帧 GIF/APNG。


## Session 73: Web 九宫格内存诊断与验收记录
<!-- trellis-session: v=2 fp=2af0a365c954bcfc -->

**Date**: 2026-12-04
**Task**: Web 九宫格内存诊断与验收记录
**Branch**: `main`

### Summary

在 Chrome 发布版原尺寸九宫格 JPG 流程中，确认前序渲染的可回收分配推高后续冷保存的内存峰值。四份验收文档已提交；仅结束本次会话，性能验收任务仍为进行中。

### Main Changes

- 连续设置刷新后冷保存的渲染进程峰值中位数由 387 升至 521 MiB。新页面单独冷保存为 381 → 377 MiB，耗时 2.18 → 1.00 秒。

### Git Commits

| Hash | Message |
|------|---------|
| `ef8fe09` | docs(export): 记录 Web 宫格内存归因与验收进度 |

### Testing

- [OK] 完成 28 次 Chrome 发布版探针：六组普通对照、两组回收追踪、三组单独冷保存和三组保存前等时对照。格式、数量和大小检查通过。此次只提交文档。

### Status

[OK] **Completed**

### Next Steps

- 定位格式切换与水印阶段的临时分配点，减少连续操作的峰值；使用无主动回收的发布版探针复测。
- 在 Android/iOS 真机复验相册保存；已通过的 iOS 模拟器结果单独保留。


## Session 74: 图片导出跨端验收收尾
<!-- trellis-session: v=2 fp=32a9e7c5e3485b85 -->

**Date**: 2026-12-04
**Task**: 图片导出跨端验收收尾
**Branch**: `main`

### Summary

按用户确认，本次收尾不再追踪 Web 连续操作后的短时内存峰值优化，也不要求 Android 和 iOS 真机复验相册保存。归档清单保留两项未完成的事实；两项均未标作通过。

### Main Changes

- 导出性能对照与跨端回归验收子任务已归档。保留第 73 次会话的诊断结果及 iOS 模拟器验收记录。

### Git Commits

| Hash | Message |
|------|---------|
| `ef8fe09` | docs(export): 记录 Web 宫格内存归因与验收进度 |

### Status

[OK] **Completed**


## Session 75: 图片导出单次编码：父任务验收与归档
<!-- trellis-session: v=2 fp=0e6502a31f39f808 -->

**Date**: 2026-12-04
**Task**: 图片导出单次编码：父任务验收与归档
**Branch**: `main`

### Summary

父任务和三个子任务均已归档。AC1–AC4 通过，AC5 按确认范围通过；Web 连续操作的短时内存峰值优化和 Android/iOS 真机相册复验不作为本次验收条件，保留原始记录。

### Main Changes

- 长图和九宫格在像素上完成合成、水印及格式准备，每张成品只编码一次；缓存命中时直接保存最终字节。归档后校正父任务和子任务间的链接。

### Git Commits

| Hash | Message |
|------|---------|
| `ce5305a` | feat(export): 长图导出仅编码一次 |
| `7f48b0a` | feat(export): 宫格导出逐格单次编码 |
| `1696a2d` | perf(export): 优化不透明像素处理与 Web 宫格调度 |
| `7a2ef4a` | test(export): 添加导出性能基准与对照记录 |
| `a96aa51` | perf(export): 复用 Web 宫格预览底图 |
| `cf39d93` | test(export): 补齐发布版与格式切换验收 |
| `d885233` | perf(export): 复用原生宫格预览底图 |
| `246db3e` | docs(export): 记录 Web 宫格裁切与内存对照 |
| `ef8fe09` | docs(export): 记录 Web 宫格内存归因与验收进度 |

### Testing

- [OK] 复核既有结果：Flutter 667 项通过、5 项跳过；Chrome 功能测试 2 项、性能基准 21 项通过。本次归档检查通过。

### Status

[OK] **Completed**
