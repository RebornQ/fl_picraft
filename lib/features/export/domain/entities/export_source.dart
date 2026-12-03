import 'dart:typed_data';

import '../../../grid/domain/entities/grid_type.dart';
import '../../../grid/domain/usecases/grid_render_request.dart';
import '../../../long_stitch/domain/usecases/stitch_render_request.dart';

/// Source of a single stitched output or a batch of grid cells.
///
/// Sealed so the repository can exhaustively switch on the variant and
/// pick the right per-cell vs. single-shot branch.
sealed class ExportSource {
  const ExportSource();
}

/// Original stitch images and layout options captured for an export.
class StitchRenderExportSource extends ExportSource {
  const StitchRenderExportSource(this.request);

  final StitchRenderRequest request;
}

/// An already encoded single composite supplied by a caller.
class StitchExportSource extends ExportSource {
  const StitchExportSource(this.bytes);

  /// The encoded image bytes (PNG/JPG — format-agnostic, the encoder
  /// will re-encode in the user-selected output format).
  final Uint8List bytes;
}

/// Original grid image and layout options captured for an export.
class GridRenderExportSource extends ExportSource {
  const GridRenderExportSource(this.request);

  final GridRenderRequest request;

  int get cellCount => request.gridType.cellCount;
}

/// Already encoded cell images supplied by a caller. Each cell will be
/// watermarked, encoded, and saved as its own file.
class GridExportSource extends ExportSource {
  const GridExportSource(this.cells);

  final List<Uint8List> cells;
}
