import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:fl_picraft/app/grid_export_renderer.dart';
import 'package:fl_picraft/features/export/data/datasources/desktop_directory_persist_adapter.dart';
import 'package:fl_picraft/features/export/data/datasources/gallery_saver_datasource.dart';
import 'package:fl_picraft/features/export/data/datasources/mobile_gallery_persist_adapter.dart';
import 'package:fl_picraft/features/export/data/preview_renderer.dart';
import 'package:fl_picraft/features/export/data/repositories/export_repository_impl.dart';
import 'package:fl_picraft/features/export/domain/entities/export_format.dart';
import 'package:fl_picraft/features/export/domain/entities/export_request.dart';
import 'package:fl_picraft/features/export/domain/entities/export_source.dart';
import 'package:fl_picraft/features/export/domain/entities/save_result.dart';
import 'package:fl_picraft/features/export/domain/entities/watermark_config.dart';
import 'package:fl_picraft/features/export/domain/usecases/render_grid_export.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_dispatch.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_state.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_renderers.dart';
import 'package:fl_picraft/features/export/presentation/providers/processed_bytes_cache.dart';
import 'package:fl_picraft/features/export/presentation/providers/watermark_config_provider.dart';
import 'package:fl_picraft/features/grid/data/renderers/grid_image_renderer.dart';
import 'package:fl_picraft/features/grid/domain/entities/grid_type.dart';
import 'package:fl_picraft/features/grid/domain/usecases/compute_source_crop.dart';
import 'package:fl_picraft/features/grid/domain/usecases/grid_render_request.dart';
import 'package:fl_picraft/features/grid/presentation/providers/grid_editor_provider.dart';
import 'package:fl_picraft/features/image_import/domain/entities/image_import_session_kind.dart';
import 'package:fl_picraft/features/image_import/domain/entities/imported_image.dart';
import 'package:fl_picraft/features/image_import/presentation/providers/image_import_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final format in ExportFormat.values) {
    for (final watermarked in [false, true]) {
      test(
        'grid preview and saves match legacy $format / watermark $watermarked',
        () async {
          final events = <String>[];
          final renderer = _RecordingRenderer(events);
          final persisted = <Uint8List>[];
          final container = ProviderContainer(
            overrides: [
              importedImagesProvider(
                ImageImportSessionKind.grid,
              ).overrideWithValue([_imported(_gradient(), 'base.png')]),
              gridImageRendererProvider.overrideWith((_) {
                throw StateError(
                  'Editor export should not encode an intermediate PNG.',
                );
              }),
              gridExportRendererProvider.overrideWithValue(renderer),
              exportRepositoryProvider.overrideWith(
                (ref) => ExportRepositoryImpl(
                  renderGrid: ref.read(gridExportRendererProvider),
                  batchAdapter: DesktopDirectoryPersistAdapter(
                    directoryPicker: ({dialogTitle}) async {
                      events.add('pick');
                      return '/out';
                    },
                    fileWriter: (path, bytes) async {
                      final index = persisted.length;
                      expect(
                        path,
                        endsWith('_${index + 1}.${format.extension}'),
                      );
                      events.add('write $index');
                      persisted.add(bytes);
                    },
                  ),
                ),
              ),
            ],
          );
          addTearDown(container.dispose);
          container.read(currentExportSourceKindProvider.notifier).state =
              ExportSourceKind.grid;
          final replacement = img.Image(
            width: 100,
            height: 110,
            numChannels: 4,
          );
          img.fill(replacement, color: img.ColorRgba8(240, 20, 180, 255));
          container.read(gridEditorControllerProvider.notifier)
            ..setSpacing(3)
            ..setCornerRadius(12)
            ..setSourceScale(1.2)
            ..setSourceOffset(const SourceOffset(0.58, 0.48))
            ..setCellImage(4, _imported(replacement, 'replacement.png'));
          final exporter = container.read(exportControllerProvider.notifier)
            ..setFormat(format)
            ..setQuality(77);
          container.read(watermarkConfigProvider.notifier)
            ..setEnabled(watermarked)
            ..setText('Pi');

          final intermediate = await const GridImageRenderer().render(
            GridRenderRequest.fromState(
              container.read(gridEditorControllerProvider),
            ),
          );
          final expected = [
            for (final source in intermediate)
              await processExportBytes(
                source: source,
                watermark: container.read(watermarkConfigProvider),
                format: format,
                quality: 77,
              ),
          ];
          final preview = await _waitForPreview(container);
          expect(preview.bytes, expected);
          expect(preview.bytes, hasLength(9));
          expect(
            preview.totalSizeBytes,
            preview.bytes.fold<int>(0, (sum, b) => sum + b.length),
          );
          expect(events, ['preview']);

          final cells = preview.bytes.map((b) => img.decodeImage(b)!).toList();
          img.Pixel center(int index) {
            final cell = cells[index];
            return cell.getPixel(cell.width ~/ 2, cell.height ~/ 2);
          }

          expect(center(0).r, lessThan(center(1).r));
          expect(center(0).g, lessThan(center(3).g));
          expect(center(4).r, greaterThan(220));
          expect(center(4).b, greaterThan(160));
          final corner = cells.first.getPixel(0, 0);
          if (format == ExportFormat.png) {
            expect(corner.a, 0);
          } else {
            expect(corner.r, greaterThan(220));
          }
          if (watermarked) {
            final withoutWatermark = await processExportBytes(
              source: intermediate.first,
              watermark: WatermarkConfig.initial(),
              format: format,
              quality: 77,
            );
            expect(preview.bytes.first, isNot(equals(withoutWatermark)));
          }

          expect(
            await exporter.save(),
            isA<SaveSuccess>().having((r) => r.count, 'count', 9),
          );
          expect(events, [
            'preview',
            'pick',
            for (var i = 0; i < 9; i++) 'write $i',
          ]);
          for (var i = 0; i < persisted.length; i++) {
            expect(persisted[i], same(preview.bytes[i]));
          }

          events.clear();
          persisted.clear();
          container.read(processedBytesCacheProvider.notifier).invalidate();
          expect(await exporter.save(), isA<SaveSuccess>());
          expect(persisted, preview.bytes);
          expect(events, [
            'pick',
            'open',
            for (var i = 0; i < 9; i++) ...['render $i', 'write $i'],
            'close',
          ]);
        },
      );
    }
  }

  test('desktop cancellation does not start a render session', () async {
    final events = <String>[];
    final repo = ExportRepositoryImpl(
      renderGrid: _RecordingRenderer(events),
      batchAdapter: DesktopDirectoryPersistAdapter(
        directoryPicker: ({dialogTitle}) async {
          events.add('pick');
          return null;
        },
        fileWriter: (_, _) async => fail('Never writes without a folder'),
      ),
    );
    final result = await repo.exportAndSave(_request(Uint8List(0)));
    expect(result, isA<SaveCancelled>());
    expect(events, ['pick']);
  });

  for (final failDuringRender in [true, false]) {
    test(
      'desktop preserves saved count and closes on ${failDuringRender ? 'render' : 'write'} failure',
      () async {
        final events = <String>[];
        final saved = <Uint8List>[];
        final repo = ExportRepositoryImpl(
          renderGrid: _RecordingRenderer(
            events,
            failAt: failDuringRender ? 1 : null,
          ),
          batchAdapter: DesktopDirectoryPersistAdapter(
            directoryPicker: ({dialogTitle}) async => '/out',
            fileWriter: (_, bytes) async {
              events.add('write ${saved.length}');
              if (saved.isNotEmpty) throw StateError('disk full');
              saved.add(bytes);
            },
          ),
        );
        final result = await repo.exportAndSave(
          _request(img.encodePng(_gradient())),
        );
        expect(
          result,
          isA<SaveFailure>().having(
            (r) => r.message,
            'message',
            contains('已保存 1 / 9 张后失败'),
          ),
        );
        expect(saved, hasLength(1));
        expect(events, [
          'open',
          'render 0',
          'write 0',
          'render 1',
          if (!failDuringRender) 'write 1',
          'close',
        ]);
      },
    );
  }

  test(
    'mobile pulls sequentially and closes on a partial gallery cancellation',
    () async {
      final events = <String>[];
      final gallery = _CancellingGallery(events);
      final repo = ExportRepositoryImpl(
        renderGrid: _RecordingRenderer(events),
        batchAdapter: MobileGalleryPersistAdapter(gallery: gallery),
      );
      final result = await repo.exportAndSave(
        _request(img.encodePng(_gradient())),
      );
      expect(result, isA<SaveSuccess>().having((r) => r.count, 'count', 1));
      expect(events, [
        'open',
        'render 0',
        'gallery 0',
        'render 1',
        'gallery 1',
        'close',
      ]);
    },
  );

  test(
    'native preparation failure is reported without waiting for a cell',
    () async {
      final request = _request(Uint8List(0));
      await expectLater(
        const GridExportRenderer().open(
          GridExportJob(
            source: (request.source as GridRenderExportSource).request,
            format: request.format,
            quality: request.quality,
            watermark: request.watermark,
          ),
        ),
        throwsA(isA<RemoteError>()),
      );
    },
  );

  for (final format in ExportFormat.values) {
    test('watermarked float TIFF keeps legacy $format pixels', () async {
      final source = _floatTiffFixture();
      expect(img.decodeTiff(source)!.format, img.Format.float32);
      final grid = (_request(source).source as GridRenderExportSource).request;
      final watermark = WatermarkConfig.initial().copyWith(
        enabled: true,
        text: 'Pi',
      );
      final legacyCell = (await const GridImageRenderer().render(grid))[4];
      final expected = await processExportBytes(
        source: legacyCell,
        watermark: watermark,
        format: format,
        quality: 85,
      );
      final cells = await const GridExportRenderer().renderPreview(
        GridExportJob(
          source: grid,
          watermark: watermark,
          format: format,
          quality: 85,
        ),
      );
      expect(cells[4], expected);
    });
  }

  test(
    'a degenerate layout still yields nine transparent placeholders',
    () async {
      final raster = img.Image(width: 3, height: 3);
      final cells = await const GridExportRenderer().renderPreview(
        GridExportJob(
          source: GridRenderRequest(
            sourceBytes: img.encodePng(raster),
            gridType: GridType.g3x3,
            spacing: 20,
            cornerRadius: 12,
          ),
          format: ExportFormat.png,
          quality: 85,
          watermark: WatermarkConfig.initial().copyWith(enabled: true),
        ),
      );
      expect(cells, hasLength(9));
      for (final bytes in cells) {
        final cell = img.decodePng(bytes)!;
        expect((cell.width, cell.height, cell.getPixel(0, 0).a), (1, 1, 0));
      }
    },
  );
}

Future<PreviewReady> _waitForPreview(ProviderContainer container) async {
  final result = Completer<PreviewReady>();
  final subscription = container.listen(previewControllerProvider, (_, next) {
    if (result.isCompleted) return;
    switch (next) {
      case PreviewReady():
        result.complete(next);
      case PreviewError(:final message):
        result.completeError(StateError(message));
      case PreviewLoading() || PreviewEmpty():
        break;
    }
  }, fireImmediately: true);
  addTearDown(subscription.close);
  return result.future.timeout(const Duration(seconds: 10));
}

ExportRequest _request(Uint8List source) => ExportRequest(
  source: GridRenderExportSource(
    GridRenderRequest(
      sourceBytes: source,
      gridType: GridType.g3x3,
      spacing: 0,
      cornerRadius: 12,
    ),
  ),
  format: ExportFormat.png,
  quality: 85,
  watermark: WatermarkConfig.initial(),
);

// One uncompressed RGB strip with IEEE float32 samples. The image package's
// TIFF encoder reduces this raster to uint8, so write the small TIFF directly.
Uint8List _floatTiffFixture() {
  const width = 300;
  const height = 300;
  const entryCount = 11;
  const bitsOffset = 8 + 2 + entryCount * 12 + 4;
  const formatOffset = bitsOffset + 6;
  const pixelsOffset = formatOffset + 6;
  const pixelLength = width * height * 3 * 4;
  const order = Endian.little;
  final data = ByteData(pixelsOffset + pixelLength)
    ..setUint16(0, 0x4949, order) // Little-endian TIFF header.
    ..setUint16(2, 42, order)
    ..setUint32(4, 8, order)
    ..setUint16(8, entryCount, order);
  var offset = 10;
  for (final (tag, type, count, value) in const [
    (256, 4, 1, width), // ImageWidth
    (257, 4, 1, height), // ImageLength
    (258, 3, 3, bitsOffset), // BitsPerSample
    (259, 3, 1, 1), // Compression: none
    (262, 3, 1, 2), // PhotometricInterpretation: RGB
    (273, 4, 1, pixelsOffset), // StripOffsets
    (277, 3, 1, 3), // SamplesPerPixel
    (278, 4, 1, height), // RowsPerStrip
    (279, 4, 1, pixelLength), // StripByteCounts
    (284, 3, 1, 1), // PlanarConfiguration: chunky
    (339, 3, 3, formatOffset), // SampleFormat: IEEE floating point
  ]) {
    data
      ..setUint16(offset, tag, order)
      ..setUint16(offset + 2, type, order)
      ..setUint32(offset + 4, count, order)
      ..setUint32(offset + 8, value, order);
    offset += 12;
  }
  for (var channel = 0; channel < 3; channel++) {
    data
      ..setUint16(bitsOffset + channel * 2, 32, order)
      ..setUint16(formatOffset + channel * 2, 3, order);
  }
  offset = pixelsOffset;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      data
        ..setFloat32(offset, x / 147, order)
        ..setFloat32(offset + 4, y / 153, order)
        ..setFloat32(offset + 8, 0.499, order);
      offset += 12;
    }
  }
  return data.buffer.asUint8List();
}

img.Image _gradient() {
  final canvas = img.Image(width: 432, height: 324, numChannels: 4);
  for (final pixel in canvas) {
    pixel.setRgba(pixel.x ~/ 2, pixel.y ~/ 2, 80, 255);
  }
  return canvas;
}

ImportedImage _imported(img.Image image, String path) => ImportedImage(
  sourcePath: path,
  bytes: img.encodePng(image),
  width: image.width,
  height: image.height,
  mimeType: 'image/png',
  importedAt: DateTime.utc(2026, 5, 20),
);

class _RecordingRenderer implements RenderGridExport {
  _RecordingRenderer(this.events, {this.failAt});

  final List<String> events;
  final int? failAt;
  final _delegate = const GridExportRenderer();

  @override
  Future<List<Uint8List>> renderPreview(GridExportJob job) {
    events.add('preview');
    return _delegate.renderPreview(job);
  }

  @override
  Future<GridExportSession> open(GridExportJob job) async {
    events.add('open');
    return _RecordingSession(await _delegate.open(job), events, failAt);
  }
}

class _RecordingSession implements GridExportSession {
  _RecordingSession(this._delegate, this.events, this.failAt);

  final GridExportSession _delegate;
  final List<String> events;
  final int? failAt;

  @override
  Future<Uint8List> renderCell(int index) {
    events.add('render $index');
    // Exercise the real worker error channel on the nominated pull.
    return _delegate.renderCell(index == failAt ? 99 : index);
  }

  @override
  Future<void> close() async {
    await _delegate.close();
    events.add('close');
  }
}

class _CancellingGallery extends GallerySaverDataSource {
  _CancellingGallery(this.events);

  final List<String> events;
  int _pulls = 0;

  @override
  Future<SaveResult> save(
    Uint8List bytes, {
    required String fileName,
    String? album,
  }) async {
    expect(fileName, endsWith('_${_pulls + 1}'));
    expect(img.decodePng(bytes), isNotNull);
    events.add('gallery $_pulls');
    return _pulls++ == 0
        ? const SaveSuccess(location: 'Photos')
        : const SaveCancelled();
  }
}
