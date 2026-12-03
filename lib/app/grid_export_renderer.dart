import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../features/export/data/image_encoder.dart';
import '../features/export/data/watermark_renderer.dart';
import '../features/export/domain/entities/export_format.dart';
import '../features/export/domain/entities/watermark_config.dart';
import '../features/export/domain/usecases/render_grid_export.dart';
import '../features/grid/data/renderers/grid_image_renderer.dart';
import '../features/grid/domain/usecases/grid_render_request.dart';

/// Connects the grid pixel renderer to the shared export operations.
class GridExportRenderer implements RenderGridExport {
  const GridExportRenderer();

  @override
  Future<List<Uint8List>> renderPreview(GridExportJob job) {
    if (kIsWeb) return _renderWebPreview(job);
    return compute(_renderPreview, job, debugLabel: 'grid.export.preview');
  }

  Future<List<Uint8List>> _renderWebPreview(
    GridExportJob job, {
    PreparedGrid? grid,
    bool Function()? isCurrent,
  }) async {
    final session = await _openLocal(job, grid: grid);
    try {
      final result = <Uint8List>[];
      for (var i = 0; i < session.cellCount; i++) {
        if (isCurrent != null && !isCurrent()) {
          throw StateError('Grid preview source was invalidated.');
        }
        result.add(await session.renderCell(i));
      }
      return result;
    } finally {
      await session.close();
    }
  }

  @override
  Future<GridExportSession> open(GridExportJob job) async {
    if (kIsWeb) return _openLocal(job);
    return _NativeGridExportSession.open(job);
  }

  Future<_LocalGridExportSession> _openLocal(
    GridExportJob job, {
    PreparedGrid? grid,
  }) async {
    final rasterizer = _GridExportRasterizer(job, grid: grid);
    // Run the first cell in a separate browser task from base preparation.
    await Future<void>.delayed(Duration.zero);
    return _LocalGridExportSession(rasterizer);
  }
}

/// Grid preview lifetime. Retains only one eligible prepared crop.
class GridPreviewScope {
  GridPreviewScope(this._renderer);

  final GridExportRenderer _renderer;
  ({GridRenderRequest request, PreparedGrid grid})? _entry;
  int _generation = 0;

  Future<List<Uint8List>> render(GridExportJob job) {
    final generation = _generation;
    final entry = _entry;
    final source = job.source;
    final cached = entry != null && _sameSource(entry.request, source)
        ? entry.grid
        : null;
    if (cached == null) _entry = null;

    if (!kIsWeb) return _renderNative(job, cached);

    final grid = cached ?? prepareGrid(source);
    if (cached == null && _canRetainGrid(source, grid)) {
      _entry = (request: source, grid: grid);
    }
    return _renderer._renderWebPreview(
      job,
      grid: grid,
      isCurrent: () => generation == _generation,
    );
  }

  Future<List<Uint8List>> _renderNative(
    GridExportJob job,
    PreparedGrid? cached,
  ) async {
    if (job.source.cellReplacements.isNotEmpty) {
      return _renderer.renderPreview(job);
    }
    final generation = _generation;
    final result = await compute(_renderScopedPreview, (
      job: job,
      cached: cached,
    ), debugLabel: 'grid.export.preview');
    // Disposing, replacing the source, or retrying cannot revive an old crop.
    final retained = result.retained;
    if (retained != null && _generation == generation) {
      _entry = (request: job.source, grid: retained);
    }
    return result.bytes;
  }

  void clear() {
    _generation++;
    _entry = null;
  }

  static bool _sameSource(GridRenderRequest a, GridRenderRequest b) =>
      identical(a.sourceBytes, b.sourceBytes) &&
      a.gridType == b.gridType &&
      a.spacing == b.spacing &&
      a.cornerRadius == b.cornerRadius &&
      a.sourceOffset == b.sourceOffset &&
      a.sourceScale == b.sourceScale &&
      a.cellReplacements.isEmpty &&
      b.cellReplacements.isEmpty;
}

bool _canRetainGrid(GridRenderRequest source, PreparedGrid grid) {
  const maxRawBytes = 16 * 1024 * 1024;
  final rawBytes = grid.cacheableRawBytes;
  return source.cellReplacements.isEmpty &&
      rawBytes != null &&
      rawBytes <= maxRawBytes;
}

List<Uint8List> _renderPreview(GridExportJob job) =>
    _renderCells(_GridExportRasterizer(job));

({List<Uint8List> bytes, PreparedGrid? retained}) _renderScopedPreview(
  ({GridExportJob job, PreparedGrid? cached}) request,
) {
  final rasterizer = _GridExportRasterizer(request.job, grid: request.cached);
  return (
    bytes: _renderCells(rasterizer),
    retained:
        request.cached == null &&
            _canRetainGrid(request.job.source, rasterizer.grid)
        ? rasterizer.grid
        : null,
  );
}

List<Uint8List> _renderCells(_GridExportRasterizer rasterizer) => [
  for (var i = 0; i < rasterizer.grid.cellCount; i++) rasterizer.renderCell(i),
];

class _GridExportRasterizer {
  _GridExportRasterizer(GridExportJob job, {PreparedGrid? grid})
    : grid = grid ?? prepareGrid(job.source),
      _watermark = job.watermark,
      _format = job.format,
      _quality = job.quality;

  final PreparedGrid grid;
  final WatermarkConfig _watermark;
  final ExportFormat _format;
  final int _quality;

  Uint8List renderCell(int index) {
    var canvas = grid.renderCell(index);
    // The old intermediate PNG converted these formats to 8-bit before
    // watermark blending. Preserve that pixel behavior without a codec pass.
    if ((canvas.isHdrFormat && canvas.format != img.Format.uint16) ||
        (canvas.bitsPerChannel < 8 &&
            !canvas.hasPalette &&
            canvas.numChannels > 1)) {
      canvas = canvas.convert(format: img.Format.uint8);
    }
    Timeline.timeSync(
      'grid.watermark',
      () => drawWatermark(canvas, _watermark),
    );
    return Timeline.timeSync(
      'grid.encode',
      () => encodeExportImage(canvas, _format, quality: _quality),
    );
  }
}

// Web cannot use Dart isolates. Keep the prepared base for the next pull
// and release it when the ZIP adapter completes or aborts.
class _LocalGridExportSession implements GridExportSession {
  _LocalGridExportSession(this._rasterizer);

  _GridExportRasterizer? _rasterizer;

  int get cellCount => _rasterizer!.grid.cellCount;

  @override
  Future<Uint8List> renderCell(int index) async {
    final rasterizer = _rasterizer;
    if (rasterizer == null) throw StateError('Grid export session is closed.');
    final bytes = rasterizer.renderCell(index);
    // Yield a browser event-loop turn between cells and before ZIP creation.
    await Future<void>.delayed(Duration.zero);
    return bytes;
  }

  @override
  Future<void> close() async {
    _rasterizer = null;
  }
}

/// One native worker owns the prepared base and answers only adapter pulls.
class _NativeGridExportSession implements GridExportSession {
  _NativeGridExportSession(
    this._worker,
    this._replies,
    this._messages,
    this._commands,
  );

  final Isolate _worker;
  final ReceivePort _replies;
  final StreamIterator<Object?> _messages;
  final SendPort _commands;
  bool _closed = false;

  static Future<_NativeGridExportSession> open(GridExportJob job) async {
    final replies = ReceivePort();
    final messages = StreamIterator<Object?>(replies);
    Isolate? worker;
    try {
      worker = await Isolate.spawn(
        _serveCells,
        (job: job, replies: replies.sendPort),
        onError: replies.sendPort,
        onExit: replies.sendPort,
        debugName: 'grid.export.save',
      );
      final commands = await _readReply<SendPort>(messages);
      return _NativeGridExportSession(worker, replies, messages, commands);
    } catch (_) {
      worker?.kill(priority: Isolate.immediate);
      replies.close();
      await messages.cancel();
      rethrow;
    }
  }

  @override
  Future<Uint8List> renderCell(int index) async {
    if (_closed) throw StateError('Grid export session is closed.');
    _commands.send(index);
    return _readReply<Uint8List>(_messages);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _worker.kill(priority: Isolate.immediate);
    _replies.close();
    await _messages.cancel();
  }
}

void _serveCells(({GridExportJob job, SendPort replies}) args) {
  final rasterizer = _GridExportRasterizer(args.job);
  final replies = args.replies;
  final commands = ReceivePort();
  commands.listen((index) {
    replies.send(rasterizer.renderCell(index as int));
  });
  replies.send(commands.sendPort);
}

Future<T> _readReply<T extends Object>(StreamIterator<Object?> messages) async {
  if (await messages.moveNext()) {
    final reply = messages.current;
    if (reply is T) return reply;
    if (reply case [final String error, final String stack]) {
      throw RemoteError(error, stack);
    }
  }
  // The worker can exit without a reply. Fail the current pull rather
  // than leaving the batch adapter waiting on a dead worker.
  throw StateError('Grid export worker stopped.');
}
