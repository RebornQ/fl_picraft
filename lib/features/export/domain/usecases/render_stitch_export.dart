import 'dart:typed_data';

import '../../../long_stitch/domain/usecases/stitch_render_request.dart';
import '../entities/export_format.dart';
import '../entities/watermark_config.dart';

/// Renders a stitch snapshot directly to final export bytes.
typedef RenderStitchExport =
    Future<Uint8List> Function(
      StitchRenderRequest source, {
      required WatermarkConfig watermark,
      required ExportFormat format,
      required int quality,
    });
