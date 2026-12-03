import 'dart:typed_data';

import '../../../grid/domain/usecases/grid_render_request.dart';
import '../entities/export_format.dart';
import '../entities/watermark_config.dart';

/// Editor and export settings shared by preview and uncached save.
class GridExportJob {
  const GridExportJob({
    required this.source,
    required this.watermark,
    required this.format,
    required this.quality,
  });

  final GridRenderRequest source;
  final WatermarkConfig watermark;
  final ExportFormat format;
  final int quality;
}

/// Produces final bytes without exposing mutable rasters to callers.
abstract interface class RenderGridExport {
  Future<List<Uint8List>> renderPreview(GridExportJob job);

  Future<GridExportSession> open(GridExportJob job);
}

/// Pulls one final image at a time from a prepared grid. The caller issues
/// sequential pulls and closes the session when persistence ends.
abstract interface class GridExportSession {
  Future<Uint8List> renderCell(int index);

  Future<void> close();
}
