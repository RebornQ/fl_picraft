import 'dart:developer' show Timeline, TimelineTask;

import 'package:flutter/foundation.dart';

import '../../../../core/errors/user_facing_messages.dart';
import '../../domain/entities/export_format.dart';
import '../../domain/entities/export_request.dart';
import '../../domain/entities/export_source.dart';
import '../../domain/entities/save_result.dart';
import '../../domain/repositories/export_repository.dart';
import '../../domain/usecases/render_grid_export.dart';
import '../../domain/usecases/render_stitch_export.dart';
import '../../domain/usecases/suggested_name.dart';
import '../datasources/batch_persist_adapter.dart';
import '../datasources/file_dialog_save_datasource.dart';
import '../datasources/gallery_saver_datasource.dart';
import '../datasources/web_blob_download_datasource.dart';
import '../preview_renderer.dart';

/// Signature for the **single-file** platform-dispatch step used by
/// the stitch path. Exposed so tests can inject a deterministic fake
/// without needing real plugin channels.
///
/// Grid / multi-image paths use [BatchPersistAdapter] instead — see
/// the `batch_persist_adapter.dart` interface.
typedef PersistAdapter =
    Future<SaveResult> Function(
      Uint8List bytes,
      ExportFormat format,
      String fileName,
    );

/// Default [ExportRepository] implementation.
///
/// Composes the existing watermark rasterizer (`05-08-watermark`) with
/// the new per-format encoder and a platform-dispatching save adapter.
///
/// Two dispatch surfaces:
///   * Single-file (stitch) exports render and write through [_persist].
///   * Grid / multi-image path delegates to a [BatchPersistAdapter]
///     so the per-platform "1 dialog / 1 download" UX collapses N
///     OS confirms into 1 (PRD §05-21-batch-export-all).
///
/// The dispatch rules live HERE so presentation widgets never branch
/// on `kIsWeb` / `defaultTargetPlatform` themselves — UI just calls
/// [exportAndSave] and renders the [SaveResult].
class ExportRepositoryImpl implements ExportRepository {
  ExportRepositoryImpl({
    GallerySaverDataSource? gallery,
    FileDialogSaveDataSource? fileDialog,
    WebBlobDownloadDataSource? webDownload,
    RenderStitchExport? renderStitch,
    RenderGridExport? renderGrid,
    @visibleForTesting BatchPersistAdapter? batchAdapter,
    @visibleForTesting PersistAdapter? persistOverride,
  }) : _gallery = gallery ?? const GallerySaverDataSource(),
       _fileDialog = fileDialog ?? const FileDialogSaveDataSource(),
       _webDownload = webDownload ?? const WebBlobDownloadDataSource(),
       _batchAdapter = batchAdapter ?? defaultBatchPersistAdapter(),
       _renderStitch = renderStitch,
       _renderGrid = renderGrid,
       _persistOverride = persistOverride;

  final GallerySaverDataSource _gallery;
  final FileDialogSaveDataSource _fileDialog;
  final WebBlobDownloadDataSource _webDownload;
  final BatchPersistAdapter _batchAdapter;
  final RenderStitchExport? _renderStitch;
  final RenderGridExport? _renderGrid;
  final PersistAdapter? _persistOverride;

  @override
  Future<SaveResult> exportAndSave(ExportRequest request) async {
    switch (request.source) {
      case final StitchRenderExportSource source:
        return _exportSingle(() => _processStitch(source, request), request);
      case StitchExportSource(:final bytes):
        return _exportSingle(() => _processOne(bytes, request), request);
      case final GridRenderExportSource source:
        return _exportRenderedGrid(source, request);
      case GridExportSource(:final cells):
        if (cells.isEmpty) return const SaveFailure('没有可导出的内容');
        return _persistGrid(
          total: cells.length,
          format: request.format,
          next: (index) => _processOne(cells[index], request),
        );
    }
  }

  @override
  Future<SaveResult> persistOnly(
    List<Uint8List> processed,
    ExportFormat format,
  ) async {
    if (processed.isEmpty) {
      return const SaveFailure('没有可导出的内容');
    }
    // Single-cell shortcut: stitch cache hit. Bypass the batch adapter
    // entirely so the UX is byte-identical to a stitch export (one
    // file, no per-cell index suffix).
    if (processed.length == 1) {
      try {
        final name = suggestedName(format);
        return await _persist(processed.single, format, name);
      } catch (e) {
        return SaveFailure(exportFailureMessage(e));
      }
    }

    return _persistGrid(
      total: processed.length,
      format: format,
      next: (index) async => processed[index],
    );
  }

  // ---- per-shape pipelines ----------------------------------------------

  Future<SaveResult> _exportSingle(
    Future<Uint8List> Function() render,
    ExportRequest request,
  ) async {
    try {
      final processed = await render();
      final name = suggestedName(request.format);
      final result = await _persist(processed, request.format, name);
      return result;
    } catch (e) {
      return SaveFailure(exportFailureMessage(e));
    }
  }

  Future<Uint8List> _processStitch(
    StitchRenderExportSource source,
    ExportRequest request,
  ) async {
    final render = _renderStitch;
    if (render == null) {
      throw StateError('Stitch export renderer is not configured.');
    }
    final timeline = TimelineTask()..start('export.process');
    try {
      return await render(
        source.request,
        watermark: request.watermark,
        format: request.format,
        quality: request.quality,
      );
    } finally {
      timeline.finish();
    }
  }

  Future<SaveResult> _exportRenderedGrid(
    GridRenderExportSource source,
    ExportRequest request,
  ) async {
    final job = GridExportJob(
      source: source.request,
      watermark: request.watermark,
      format: request.format,
      quality: request.quality,
    );
    GridExportSession? session;
    try {
      return await _persistGrid(
        total: source.cellCount,
        format: job.format,
        next: (index) async {
          final renderer = _renderGrid;
          if (renderer == null) {
            throw StateError('Grid export renderer is not configured.');
          }
          // Opening here avoids work until a platform actually requests
          // bytes (for example, after a desktop folder is selected).
          final timeline = TimelineTask()..start('export.process');
          try {
            final active = session ??= await renderer.open(job);
            return await active.renderCell(index);
          } finally {
            timeline.finish();
          }
        },
      );
    } finally {
      await session?.close();
    }
  }

  /// The adapter decides when to request each output and owns partial
  /// save accounting. Its `next` calls are sequential and never prefetch.
  Future<SaveResult> _persistGrid({
    required int total,
    required ExportFormat format,
    required Future<Uint8List> Function(int index) next,
  }) async {
    final timeline = TimelineTask()..start('export.save');
    try {
      return await _batchAdapter.persistMany(
        total: total,
        next: (index) async => index >= 0 && index < total ? next(index) : null,
        format: format,
        at: DateTime.now(),
      );
    } finally {
      timeline.finish();
    }
  }

  /// Watermark composite + final encode.
  ///
  /// Thin wrapper around the public [processExportBytes] function
  /// (`lib/features/export/data/preview_renderer.dart`) so the preview
  /// path and the save path share a single rasterizer implementation.
  ///
  /// Wrapped in `Timeline.startSync('export.process')` so DevTools can
  /// triage where time is spent (process vs. save plugin) when an
  /// export feels slow. The preview path adds its own
  /// `Timeline.startSync('export.preview')` region.
  Future<Uint8List> _processOne(Uint8List bytes, ExportRequest req) async {
    Timeline.startSync('export.process');
    try {
      return await processExportBytes(
        source: bytes,
        watermark: req.watermark,
        format: req.format,
        quality: req.quality,
      );
    } finally {
      Timeline.finishSync();
    }
  }

  /// Pick the right save adapter for the running platform.
  ///
  /// Order of checks mirrors `defaultTargetPlatform` / `kIsWeb`:
  /// web → mobile → desktop. The repository's typed failure (step 2
  /// of the three-layer defense) makes the dispatch errors visible
  /// in tests even when the datasource's own guard fires later.
  ///
  /// Wrapped in `Timeline.startSync('export.save')` so DevTools can
  /// distinguish "save plugin took N ms" from upstream watermark/encode
  /// time when triaging slow exports.
  ///
  /// **Single-file path only** — the grid path goes through
  /// [_batchAdapter], see [_persistGrid].
  Future<SaveResult> _persist(
    Uint8List bytes,
    ExportFormat format,
    String fileName,
  ) async {
    Timeline.startSync('export.save');
    try {
      // Tests can short-circuit the platform dispatch with a deterministic
      // adapter — exercises the stitch path without needing real
      // `gal` / `file_picker` / `package:web` plugin channels.
      final override = _persistOverride;
      if (override != null) {
        return await override(bytes, format, fileName);
      }
      if (WebBlobDownloadDataSource.isSupported) {
        return await _webDownload.save(
          bytes,
          fileName: fileName,
          mimeType: format.mimeType,
        );
      }
      if (GallerySaverDataSource.isSupported) {
        // gal appends the extension itself — strip the user-facing
        // `.png` / `.jpg` we generated for the desktop/web path.
        final mobileName = _stripExtension(fileName);
        return await _gallery.save(bytes, fileName: mobileName);
      }
      if (FileDialogSaveDataSource.isSupported) {
        return await _fileDialog.save(bytes, fileName: fileName);
      }
      return SaveFailure(
        '当前平台暂不支持保存图片（${kIsWeb ? "web" : defaultTargetPlatform}）',
      );
    } finally {
      Timeline.finishSync();
    }
  }

  static String _stripExtension(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0) return name;
    return name.substring(0, dot);
  }
}
