import 'package:flutter/foundation.dart';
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

typedef GridPreviewBinding = ({
  Future<List<Uint8List>> Function(GridExportJob) render,
  VoidCallback clear,
});

/// Instantiated once per preview controller. Save keeps the original renderer.
final gridPreviewBindingFactoryProvider =
    Provider<GridPreviewBinding Function()>((ref) {
      final renderer = ref.watch(gridExportRendererProvider);
      return () {
        // A custom renderer may override the stateless preview behavior.
        if (renderer is GridExportRenderer &&
            renderer.runtimeType == GridExportRenderer) {
          final scope = GridPreviewScope(renderer);
          return (render: scope.render, clear: scope.clear);
        }
        return (render: renderer.renderPreview, clear: () {});
      };
    });
