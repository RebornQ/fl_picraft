import 'dart:developer' show Timeline;

import 'package:flutter/foundation.dart';

import '../features/export/data/image_encoder.dart';
import '../features/export/data/watermark_renderer.dart';
import '../features/export/domain/entities/export_format.dart';
import '../features/export/domain/entities/watermark_config.dart';
import '../features/long_stitch/data/renderers/stitch_image_renderer.dart';
import '../features/long_stitch/domain/usecases/stitch_render_request.dart';

/// Runs composition, watermarking and encoding in one background job.
Future<Uint8List> renderStitchExport(
  StitchRenderRequest source, {
  required WatermarkConfig watermark,
  required ExportFormat format,
  required int quality,
}) {
  return compute(_render, (
    source: source,
    watermark: watermark,
    format: format,
    quality: quality,
  ), debugLabel: 'stitch.export');
}

typedef _StitchExportJob = ({
  StitchRenderRequest source,
  WatermarkConfig watermark,
  ExportFormat format,
  int quality,
});

Uint8List _render(_StitchExportJob job) {
  final canvas = composeStitch(job.source);
  Timeline.timeSync(
    'stitch.watermark',
    () => drawWatermark(canvas, job.watermark),
  );
  return Timeline.timeSync(
    'stitch.encode',
    () => encodeExportImage(canvas, job.format, quality: job.quality),
  );
}
