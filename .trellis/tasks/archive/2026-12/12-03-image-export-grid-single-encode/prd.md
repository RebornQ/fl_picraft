# 宫格逐格单次编码与按需保存

依赖 [长图和共享原语](../12-03-image-export-stitch-single-encode/prd.md)，对应 [父任务](../../../12-03-image-export-single-encode/prd.md) R1–R4。每批只解码一份底图，每格产出最终 PNG 或 JPG。预览一次生成全部最终字节，冷保存按适配器的节奏生成。

- [x] 九宫格九份成品只做九次最终编码，没有中间 PNG；覆盖有无水印、PNG/JPG、拖动缩放后的裁切、替换图与占位格。
- [x] 总数量、从左到右从上到下的顺序、透明度、最终画质和预览缓存行为保持兼容。
- [x] 桌面取消不请求任何格，发生单格处理或写入异常时保留已保存文件并准确计数；移动相册保存及 Web 单 ZIP 流程正确。
- [x] 后台批次在完成、取消和失败后释放资源，批次中按顺序处理出图，无整批单格像素累积。

实测与复测命令见[宫格预览基准](research/grid-export-preview-benchmark.md)。

[验证记录](research/work-commit.md)覆盖原生持久化适配器与 Chrome ZIP；实际设备性能和多帧 GIF/APNG 仍由跨端验收子任务复测。
