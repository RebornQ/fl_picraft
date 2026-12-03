# 宫格任务本地提交清单

工作提交：`7f48b0a`（`feat(export): 宫格导出逐格单次编码`）。该提交包含下列代码、测试和项目规范；基准与验收记录随任务归档。

- `.trellis/spec/frontend/directory-structure.md`
- `.trellis/spec/frontend/state-management.md`
- `lib/app/grid_export_renderer.dart`
- `lib/features/export/data/preview_renderer.dart`
- `lib/features/export/data/repositories/export_repository_impl.dart`
- `lib/features/export/domain/entities/export_source.dart`
- `lib/features/export/domain/repositories/export_repository.dart`
- `lib/features/export/domain/usecases/render_grid_export.dart`
- `lib/features/export/presentation/providers/export_controller.dart`
- `lib/features/export/presentation/providers/export_renderers.dart`
- `lib/features/export/presentation/providers/preview_controller.dart`
- `lib/features/export/presentation/providers/process_bytes_fn.dart`（移除旧注入点）
- `lib/features/grid/data/renderers/grid_image_renderer.dart`
- `lib/features/grid/presentation/screens/grid_editor_screen.dart`
- `test/features/export/presentation/export_controller_test.dart`
- `test/features/export/presentation/providers/export_controller_save_cache_hit_test.dart`
- `test/features/export/presentation/providers/grid_export_pipeline_test.dart`
- `test/features/export/presentation/providers/grid_export_web_test.dart`
- `test/features/export/presentation/providers/preview_controller_test.dart`
- `test/features/export/presentation/providers/stitch_export_pipeline_test.dart`

验证：Flutter 全量原生测试 664 项通过（含两项浮点 TIFF 水印兼容测试）、4 项跳过；Chrome 宫格 ZIP 回归通过；静态分析、格式和 `git diff --check` 通过。耗时及复测命令见[宫格预览基准](grid-export-preview-benchmark.md)。

待验收：两帧透明索引 GIF 的试验中，旧链路再次处理 APNG 时触发 PNG filter `RangeError`，新链路生成的 PNG 可解出两帧，JPG 可解码但与旧链路字节有差异。多帧 GIF/APNG 留到跨端验收单独核对，不以旧链路逐字节一致作为该探针的结论。
