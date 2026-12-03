# 当前导出链路与基线依据

## 重复编解码的来源

| 阶段 | 当前代码 |
| --- | --- |
| 长图原图解码与拼接 | `lib/features/long_stitch/data/renderers/stitch_image_renderer.dart:66`；`stitch_editor_provider.dart:253` 的导出调用默认 PNG，在渲染器 `:180` 编码。 |
| 宫格底图与单格输出 | `lib/features/grid/data/renderers/grid_image_renderer.dart:68` 解码、`:108` 逐格处理、`:167` 编码为 PNG。替换图的解码位于 `:188`。 |
| 预览调度 | `lib/features/export/presentation/providers/preview_controller.dart:291` 取中间 PNG，`:304` 开始逐个调处理函数，`:337` 缓存最终字节，`:348` 按编辑状态缓存中间图。 |
| 水印与最终格式 | `lib/features/export/data/preview_renderer.dart:95` 先调用 `applyWatermark`，再调 `encodeForExport`。`watermark_renderer.dart:23` 解码中间图，`:94` 编码水印结果；`image_encoder.dart:30` 又解码一次以最终编码。 |
| 保存命中与未命中 | `lib/features/export/presentation/providers/export_controller.dart:93` 命中走 `persistOnly`，`:112` 未命中重建源。`lib/features/export/data/repositories/export_repository_impl.dart:145` 交给批量适配器逐格处理。 |

以上计数针对生产导出路径、有效输入以及水印成功绘制的情况。极窄图片或空白水印可短路。原图解码、Flutter 显示成品时的解码、导入时的 EXIF 归一化分开统计。

## 需要保留的历史契约

- `.trellis/tasks/archive/2026-05/05-20-preview-renderer-infra/prd.md` 定义预览防抖、保存暂停、同键复用最终字节和重试。
- `.trellis/tasks/archive/2026-05/05-27-block-save-during-export-preview/prd.md` 定义只有当前预览 Ready 才允许从 UI 保存。
- `.trellis/tasks/archive/2026-05/05-21-batch-export-all/prd.md` 和 `lib/features/export/data/datasources/batch_persist_adapter.dart:12` 定义按需 `next(i)`、目录取消、部分保存和 Web ZIP。
- `lib/features/image_import/data/utils/image_normalizer.dart:253` 独立处理 EXIF 归一化。这条路径不计入合成阶段的中间 PNG。

## 测量缺口

`test/benchmarks/stitch_export_benchmark_test.dart:46` 和 `test/benchmarks/grid_export_benchmark_test.dart:40` 主要使用纯色素材并直接调用各自渲染器，未覆盖导出页的水印与最终编码。开工时从实际入口补基线，固定输入、配置、构建模式与设备，分开记录计算和首次图像上屏、缓存命中、平台写入及 Web ZIP。记录中位耗时与波动、峰值内存与帧响应。本规划依据源码，尚无实测耗时数据。
