# 导出性能对照与跨端回归验收

依赖 [长图](../archive/2026-12/12-03-image-export-stitch-single-encode/prd.md) 与 [宫格](../archive/2026-12/12-03-image-export-grid-single-encode/prd.md) 两个子任务。用改造前基线验收 [父任务](../12-03-image-export-single-encode/prd.md) AC1–AC5，并交付可重跑的结论。

- [x] 使用一致的素材、配置、构建模式和设备对比冷预览、设置刷新、保存命中与未命中、采样峰值内存。已记录 macOS Profile、桌面实写、原生 PNG/JPG 格式切换、Chrome 调试版与发布版；Web 另测主线程长任务。浏览器 RSS 是 Chrome 进程树采样，包含共享页和引擎开销，无法当作应用独占峰值。
- [x] 验证成品、预览字节和大小、快速设置切换、缓存命中、取消和部分失败。Chrome 验证 ZIP 条目的顺序与预览字节，并在切换设置、编辑及重新进入时逐格与冷渲染比较。
- [x] 优化并复测两处已定位的性能问题：长图跳过多余的像素混合；Web 宫格分步调度，并为每个预览控制器复用一份有限大小的裁切底图。原尺寸宫格的三组发布版 PNG 对照中，设置刷新中位时间比加缓存前短 32%–38%，Chrome RSS 采样峰值中位数从 1,365 降至 1,217 MiB。
- [x] 同批复测原始基线与当前版本：Chrome 发布版三种宫格场景各三对，18 次全部通过。原尺寸 PNG、缩小 PNG、原尺寸 JPG 的设置刷新中位数分别缩短 32%–36%、10%–13%、29%–67%。此前 JPG 超时未再出现。原生三轮对照未稳定复现长图 JPG→PNG 慢 612 ms 的差异。
- [ ] 关闭剩余性能差异。Chrome 原尺寸 JPG 的进程树 RSS 采样峰值中位数仍高约 8.6%，样本范围有重叠且峰值阶段不固定；原尺寸 PNG 高约 1.2%，缩小 PNG 低约 0.6%。原生宫格的无水印 JPG→PNG、关闭水印和调整画质仍稳定慢 85–174 ms，首次预览均更快。
- [x] 在 iPhone 16e 模拟器验证真实相册插件。拒绝权限时两条路径均未新增照片；手动授权后，`Fl PiCraft` 相册实际新增 1 张 JPG 长图和 9 张 PNG 宫格图，解码像素均与预览一致。九宫格 PNG 逐字节相同，JPG 仅多出 Photos 添加的 EXIF 元数据。RGB 黑角与 RGBA 透明圆角均已与改造前基线完成像素对照。
- [ ] 在 Android/iOS 真机复验相册保存。本机无已连接的真机，模拟器结果单独记录。
- [x] 记录可运行命令、样例条件、结果和未覆盖环境：[原生](research/native-acceptance.md)、[Web 调试版](research/web-acceptance.md)、[Web 发布版](research/web-release-acceptance.md)、[移动相册](research/mobile-acceptance.md)。格式、静态分析、Flutter 全量测试（666 通过、5 跳过）、Chrome 功能测试（2 项）和带标签的性能基准（21 项）均已通过。
