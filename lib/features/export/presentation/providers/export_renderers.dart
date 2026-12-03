import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/grid_export_renderer.dart';
import '../../../../app/stitch_export_renderer.dart';
import '../../domain/usecases/render_grid_export.dart';
import '../../domain/usecases/render_stitch_export.dart';

/// Shared stitch renderer for previews and saves that miss the cache.
final renderStitchExportProvider = Provider<RenderStitchExport>((ref) {
  return renderStitchExport;
});

/// Shared grid renderer for previews and saves that miss the cache.
final gridExportRendererProvider = Provider<RenderGridExport>((ref) {
  return const GridExportRenderer();
});
