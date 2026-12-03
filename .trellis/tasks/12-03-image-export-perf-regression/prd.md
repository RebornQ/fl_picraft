# 导出性能对照与跨端回归验收

依赖 [长图](../archive/2026-12/12-03-image-export-stitch-single-encode/prd.md) 与 [宫格](../archive/2026-12/12-03-image-export-grid-single-encode/prd.md) 两个子任务。用改造前基线验收 [父任务](../12-03-image-export-single-encode/prd.md) AC1–AC5，并交付可重跑的结论。

- [ ] 使用一致的素材、配置、构建模式和设备对比冷预览、设置刷新、保存命中与未命中、峰值内存。原生与 Web 分开记录，说明是否存在回退及对应阶段。已记录 macOS Profile、桌面实写和 Chrome 调试对照；Web 发布版、Web 峰值内存及格式切换计时仍待验。
- [x] 验证成品、预览字节及其大小、快速设置切换、缓存命中、取消/部分失败和 Web ZIP。Chrome ZIP 条目按顺序逐格与预览字节比较；移动相册行为由自动化测试覆盖，尚未在 Android/iOS 真机走完相册保存。
- [x] 定位并复测已发现的回退。长图移除不必要的像素混合后，原生设置刷新回退未再出现；Web 宫格逐格让出事件循环后，连续阻塞缩短，总刷新耗时的回退仍待在发布版复核。没有增加整张画布缓存。
- [x] 记录可运行命令、样例条件、结果和未覆盖环境：[原生](research/native-acceptance.md)、[Web](research/web-acceptance.md)。格式、静态分析、Flutter 测试（666 通过、5 跳过）、Chrome ZIP 测试和 21 项性能基准均已通过。
