# 消除图片合成导出的重复编解码

## 目标

缩短长图和宫格在导出页生成首次有效预览的等待，保留当前预览与保存一致性、画面效果和各平台保存行为。优化覆盖 PNG 和 JPG，每种格式均验证开启及关闭文字水印。

## 背景

编辑器当前将长图或每格宫格先编码为中间 PNG，水印和最终格式转换各自又收取字节。每个成品在无水印时编码 2 次、中间解码 1 次，在水印成功绘制时编码 3 次、中间解码 2 次。首次预览以及最终字节缓存未命中的保存受影响。调用链及现有测量缺口见 [源码调查](research/current-pipeline.md)。

## 需求

| 编号 | 要求 |
| --- | --- |
| R1 | 一次渲染内，解码各输入素材，复用同一宫格底图。用同一任务里的可操作像素完成裁切、缩放、拼接或分格、圆角、水印。每张成品只执行一次所选格式编码，不生成或解码中间 PNG。 |
| R2 | 预览与缓存未命中的保存共用渲染逻辑。`PreviewReady` 的文件大小来自最终字节，命中相同配置时保存直接写入这批字节。保留防抖、保存期间暂停调度、失败重试、重新进入页面的缓存命中和就绪后才可保存。旧任务完成不能把新的输入或已离开的页面恢复成旧预览。 |
| R3 | 保留成品尺寸、排版、裁切、顺序和水印效果。PNG 保留透明度，JPG 在成品阶段铺白底并采用选定画质。保留导入时的 EXIF 归一化行为。 |
| R4 | 宫格按从左到右、从上到下生成。桌面和移动端仍通过 `BatchPersistAdapter.next(i)` 按需生产并保存，桌面取消不消耗单格渲染结果，中途失败保留已保存的文件及其计数。Web 仍下载单个 ZIP。 |
| R5 | 以改造前的实际导出路径为基线，验证首次预览得到可复现的改善，切换水印、格式和 JPG 画质后刷新、保存和峰值内存没有明显回退。原生与 Web 分开记录，区分处理时间和平台写入时间。 |

## 验收标准

- [x] AC1（R1）通过实际预览和保存缓存未命中的入口验证，长图最终编码 1 次，九宫格最终编码 9 次，中间编码和中间解码均为 0。涵盖有、无水印与 PNG、JPG；宫格同一批次底图只解码 1 次。
- [x] AC2（R2）预览与保存的最终字节一致，缓存命中时渲染调用次数为 0，文件大小等于最终字节长度之和。连续改设置、清空、离页或切换来源时只有当前请求能更新就绪状态。
- [x] AC3（R3）验证横拼、竖拼、字幕带与去黑边、宫格裁切和替换、透明圆角、可见和不可见水印。PNG 对比解码后的像素，JPG 验证可解码性、尺寸、白底、水印与画质参数；EXIF 宽高和方向回归测试通过。
- [x] AC4（R4）验证宫格输出顺序、文件名、目录取消时无逐格拉取、第 K 张失败时已写入文件保留且计数正确，以及 Web ZIP 条目数、顺序和格式。
- [x] AC5（R5，按本次确认范围）用同一设备、输入素材和构建模式记录改造前后的首次进入导出预览、调整设置后刷新、缓存命中保存、缓存未命中处理与写入、峰值内存及 Web 长任务或帧响应。使用真实照片或截图，报告结果与波动；有明显回退时定位对应阶段，修正后复测。通过静态分析和相关测试。下文记录本次排除的两项。

### 验收证据

| 编号 | 核对结果 |
| --- | --- |
| AC1 | [长图](../12-03-image-export-stitch-single-encode/prd.md)和[宫格](../12-03-image-export-grid-single-encode/prd.md)的生产调用链直接在像素上完成合成和水印，再编码成品。次数由调用链核对；[桌面实写对照](../12-03-image-export-perf-regression/research/native-acceptance.md#desktop-file-persistence)验证两类导出的 PNG、JPG 与水印开关共八种组合。 |
| AC2 | [长图集成测试](../../../../../test/features/export/presentation/providers/stitch_export_pipeline_test.dart)和[宫格集成测试](../../../../../test/features/export/presentation/providers/grid_export_pipeline_test.dart)核对预览大小、缓存命中时复用最终字节，以及未命中保存的字节一致性。[预览回归测试](../../../../../test/features/export/presentation/providers/preview_controller_test.dart)覆盖设置更新、缓存恢复和过期结果。 |
| AC3 | 长图与宫格子任务的像素和成品回归通过，覆盖布局、裁切、替换格、圆角、水印和输出格式。[导入回归](../../../../../test/features/image_import/data/image_normalizer_test.dart)验证 EXIF 旋转后的宽高和方向。 |
| AC4 | 宫格集成测试核对逐格顺序、文件名、取消和部分失败计数；[Chrome ZIP 测试](../../../../../test/features/export/presentation/providers/grid_export_web_test.dart)核对九个条目的顺序、格式与预览字节。 |
| AC5 | [原生](../12-03-image-export-perf-regression/research/native-acceptance.md)与 [Chrome 发布版](../12-03-image-export-perf-regression/research/web-release-acceptance.md)分开对照。原生宫格最终复测的三项设置刷新比改造前快 62–69 ms。Chrome 原尺寸 JPG 首次预览中位数从 2469 降至 1312 ms，单独冷保存从 2175 降至 996 ms。格式和静态分析通过；Flutter 667 项通过、5 项跳过，Chrome 功能测试 2 项及性能基准 21 项通过。 |

### 本次验收范围之外的两项

按[第 74 次会话记录](../../../../workspace/Reborn/journal-2.md#session-74-图片导出跨端验收收尾)，以下两项不作为本次验收条件，原始结果保留：

- **Web 连续操作后的短时内存峰值优化。** [诊断记录](../12-03-image-export-perf-regression/research/web-renderer-memory.md)显示，连续切换设置后冷保存的渲染进程峰值中位数为 387 → 521 MiB；新页面单独冷保存为 381 → 377 MiB。连续流程的峰值尚未降低。
- **Android 和 iOS 真机相册复验。** [iPhone 16e 模拟器验收](../12-03-image-export-perf-regression/research/mobile-acceptance.md)通过，真机复验未执行。

## 范围外

编辑界面与交互改版、导入服务重新设计、新增图像格式或字体、替换图像库、降输出分辨率、改变默认质量。常驻工作线程、Web Worker 或额外画布缓存只有在基准证明必要时再评估，现有预览与导出契约继续适用。
