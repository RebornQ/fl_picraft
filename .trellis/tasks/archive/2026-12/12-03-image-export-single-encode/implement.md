# 实施计划

任务顺序为长图、宫格、对照验收。第一项在改动正式入口前记录改造前基线。

1. [长图导出单次编码与性能基线](../12-03-image-export-stitch-single-encode/prd.md)。建立可重跑的基准，提取共享像素水印与单次编码入口，先用长图验证预览和保存路径。
2. [宫格逐格单次编码与按需保存](../12-03-image-export-grid-single-encode/prd.md)。复用长图建立的水印与编码原语，改造宫格预览和保存。保持顺序、惰性拉取和部分失败计数。
3. [导出性能对照与跨端回归验收](../12-03-image-export-perf-regression/prd.md)。按同一工作负载复测，确认输出、缓存、写入和 Web 响应。只在有测量证据时追加对应的调度或内存优化。

## 验证命令

```sh
fvm dart format --output=none --set-exit-if-changed lib test
fvm flutter analyze
fvm flutter test
fvm flutter test --run-skipped --tags benchmark test/benchmarks/
```

在原生 Profile 与 Web 浏览器各走一次耗时、内存和功能对照。分段记录解码、合成、水印、最终编码、落盘/ZIP，端到端另记调度与预览首次实际显示。开发机 benchmark 用于前后比较，设备和浏览器观测值用来判断实际体验。

## 开工前核对

对照 PRD 验收编号和本任务的 `implement.jsonl`、`check.jsonl`。复杂任务设计与范围随本次规划提交审阅，后续收到明确实现授权时，按上述顺序进入实施。
