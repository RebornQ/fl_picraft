# 执行与验证

1. 对同一组真实长图和九宫格，重复测 PNG/JPG × 水印关闭/开启，并验证有最终字节缓存与无缓存的保存。
2. 运行原生 Profile 和 Web 的实测对照，记录各阶段耗时、首次图像显示、设置刷新、写入、峰值内存和 Web 卡顿。同步验证桌面取消、部分失败、移动保存与浏览器 ZIP。
3. 针对实测回退修正并复测。将基线与改造后数据、设备/浏览器、限制和结论写入任务研究记录。无法取得的数据保持明确待验状态。
4. 运行 `fvm dart format --output=none --set-exit-if-changed lib test`、`fvm flutter analyze`、`fvm flutter test` 和 `fvm flutter test --run-skipped --tags benchmark test/benchmarks/`。
