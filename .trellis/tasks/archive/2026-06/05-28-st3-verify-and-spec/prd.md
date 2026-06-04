# ST3 验证 + spec 增补

## Goal

在 ST2 修复落地后，跑完手动 + 自动验证矩阵，并把本轮的经验沉淀到
`.trellis/spec/frontend/` 下相关文档，避免后来者重复踩坑。

## Parent Task

`.trellis/tasks/05-28-desktop-drag-drop-import/`

## Blocked By

- `.trellis/tasks/05-28-st2-implement-desktop-drop-fix/`

## Verification Matrix

### macOS（必跑）

- [ ] 从 Finder 拖单张 PNG 到 `/stitch` → 进入缩略图列表
- [ ] 从 Finder 拖单张 JPEG 到 `/grid` → 渲染网格预览
- [ ] 拖多张图到 `/stitch` 且超过 `kMaxImportSessionImages` → 触发"已达上限"
      SnackBar
- [ ] 拖 hover 时 `onDragOver` 高亮（若 UI 有挂回调）
- [ ] 长图拼接编辑器与宫格切图编辑器互不串扰
- [ ] 现有按钮导入、剪贴板粘贴、相册选择回归

### Windows / Linux（下限验证）

- [ ] `flutter build windows` / `flutter build linux` 成功
- [ ] 按钮导入路径不回归
- [ ] 用户自行测试拖拽并把结果回写父任务 journal

### 自动化

- [ ] `flutter analyze` 全绿
- [ ] `flutter test` 全绿
- [ ] 若 ST2 加了 widget 测试，确认覆盖到了拖拽链路（`DropRegion` 难以
      在 widget test 中模拟原生事件，覆盖到 datasource 单测即可）

## Spec 增补

根据 ST2 实际改动方向，在 `.trellis/spec/frontend/` 增补：

### 必做：dependencies-and-platforms.md

补一段「桌面拖拽配置 Checklist」：
- macOS：entitlements、deployment target、Info.plist 必要键
- Windows：win32 runner 的拖拽接受声明
- Linux：GTK runner 注意事项
- 升级 Flutter SDK 后必跑的 clean rebuild 步骤

### 选做：component-guidelines.md

若 ST2 改了 `ImageDropZone` 的挂载契约（例如要求挂在某层之外），
更新现有的 `ImageDropZone` 例子。

## Acceptance Criteria

- [ ] 所有「必跑」项打钩
- [ ] spec 文档已增补且与代码现状一致
- [ ] 父任务 PRD 的 `## Acceptance Criteria` 全部勾选完成
- [ ] 临时调试代码（来自 ST1 仪表化）确认已清理

## Definition of Done

- 父任务可以 `task.py finish` 并归档
- 若涉及原生改动，提交时 commit message 在 body 段交代各平台 checklist
