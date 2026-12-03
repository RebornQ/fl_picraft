# 执行与验证

1. 确认共享水印和成品编码入口后，拆分宫格底图/选区准备和逐格像素合成。
2. 改造宫格预览为一次批量调度，冷保存为按需请求。ZIP、目录、相册沿用 `BatchPersistAdapter`，确保取消与错误路径关闭会话。
3. 通过生产入口校验全批处理次数、顺序、选区、替换格、透明圆角、格式和水印。验证跳过后台的保存缓存命中、目标目录取消、第 K 张失败及 ZIP 结果。
4. 运行 `fvm flutter analyze`、`fvm flutter test test/features/grid test/features/export` 和带标签的宫格 benchmark。
