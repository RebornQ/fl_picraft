@Tags(['benchmark'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:fl_picraft/features/export/data/repositories/export_repository_impl.dart';
import 'package:fl_picraft/features/export/domain/entities/export_format.dart';
import 'package:fl_picraft/features/export/domain/entities/save_result.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_dispatch.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_renderers.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_state.dart';
import 'package:fl_picraft/features/export/presentation/providers/processed_bytes_cache.dart';
import 'package:fl_picraft/features/export/presentation/providers/watermark_config_provider.dart';
import 'package:fl_picraft/features/image_import/domain/entities/image_import_session_kind.dart';
import 'package:fl_picraft/features/image_import/domain/entities/imported_image.dart';
import 'package:fl_picraft/features/image_import/presentation/providers/image_import_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'support/export_acceptance_io.dart'
    if (dart.library.js_interop) 'support/export_acceptance_web.dart';

const _stitchAsset = String.fromEnvironment(
  'PICRAFT_STITCH_ACCEPTANCE_FIXTURE',
);
const _gridAsset = String.fromEnvironment('PICRAFT_GRID_ACCEPTANCE_FIXTURE');
const _stitchWidth = int.fromEnvironment(
  'PICRAFT_STITCH_BENCH_WIDTH',
  defaultValue: 1920,
);
const _stitchHeight = int.fromEnvironment(
  'PICRAFT_STITCH_BENCH_HEIGHT',
  defaultValue: 1080,
);
const _stitchCount = int.fromEnvironment(
  'PICRAFT_STITCH_BENCH_COUNT',
  defaultValue: 20,
);
const _gridMaxWidth = int.fromEnvironment('PICRAFT_GRID_BENCH_MAX_WIDTH');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final kind in ExportSourceKind.values) {
    group(kind.name, () {
      late List<ImportedImage> inputs;
      setUpAll(() async {
        final asset = kind == ExportSourceKind.stitch
            ? _stitchAsset
            : _gridAsset;
        final decoded = asset.isEmpty
            ? _syntheticFixture()
            : img.decodeImage(await AcceptancePlatform.loadFixture(asset));
        if (decoded == null) {
          throw StateError('Cannot decode benchmark asset $asset');
        }
        inputs = kind == ExportSourceKind.stitch
            ? _stitchFixtures(decoded)
            : [
                _asImport(
                  _gridMaxWidth > 0 && decoded.width > _gridMaxWidth
                      ? img.copyResize(decoded, width: _gridMaxWidth)
                      : decoded,
                  'grid.jpg',
                ),
              ];
      });

      for (final format in ExportFormat.values) {
        for (final watermark in [false, true]) {
          test(
            '${format.name} watermark=$watermark',
            () async {
              final platform = AcceptancePlatform();
              addTearDown(platform.dispose);
              final label = '${kind.name} ${format.name} watermark=$watermark';
              final container = _newContainer(
                inputs,
                kind,
                format,
                watermark,
                platform,
              );
              addTearDown(container.dispose);

              var ready = Completer<PreviewReady>();
              ProviderSubscription<PreviewState>? subscription;
              addTearDown(() => subscription?.close());
              final preview = await _phase(
                label,
                'cold_ready',
                platform,
                () async {
                  subscription = container.listen<PreviewState>(
                    previewControllerProvider,
                    (_, state) {
                      if (ready.isCompleted) return;
                      if (state is PreviewReady) ready.complete(state);
                      if (state is PreviewError) {
                        ready.completeError(StateError(state.message));
                      }
                    },
                  );
                  return ready.future;
                },
              );

              final count = kind == ExportSourceKind.stitch ? 1 : 9;
              expect(preview.bytes, hasLength(count));
              expect(
                preview.totalSizeBytes,
                preview.bytes.fold<int>(0, (sum, cell) => sum + cell.length),
              );

              await _phase(label, 'first_image_frame', platform, () async {
                final codec = await ui.instantiateImageCodec(
                  preview.bytes.first,
                );
                try {
                  final frame = await codec.getNextFrame();
                  frame.image.dispose();
                } finally {
                  codec.dispose();
                }
              });

              expect(container.read(processedBytesCacheProvider).length, 1);
              final hitSizes = await _save(
                label,
                'save_hit',
                container,
                platform,
                count,
              );
              if (!kIsWeb || kind == ExportSourceKind.stitch) {
                expect(hitSizes, preview.bytes.map((cell) => cell.length));
              }

              ready = Completer<PreviewReady>();
              final changed = await _phase(
                label,
                'setting_ready',
                platform,
                () async {
                  switch (format) {
                    case ExportFormat.png:
                      container
                          .read(watermarkConfigProvider.notifier)
                          .setEnabled(!watermark);
                    case ExportFormat.jpg:
                      container
                          .read(exportControllerProvider.notifier)
                          .setQuality(65);
                  }
                  return ready.future;
                },
              );
              expect(changed.bytes, hasLength(count));
              expect(identical(changed.bytes, preview.bytes), isFalse);
              subscription!.close();
              subscription = null;

              // A fresh scope makes the cache miss independent of preview retention.
              final cold = _newContainer(
                inputs,
                kind,
                format,
                watermark,
                platform,
              );
              addTearDown(cold.dispose);
              expect(cold.read(processedBytesCacheProvider).length, 0);
              expect(
                await _save(label, 'save_miss', cold, platform, count),
                hitSizes,
              );
            },
            timeout: const Timeout(Duration(minutes: 5)),
          );
        }
      }
    });
  }
}

ProviderContainer _newContainer(
  List<ImportedImage> inputs,
  ExportSourceKind kind,
  ExportFormat format,
  bool watermark,
  AcceptancePlatform platform,
) {
  final container = ProviderContainer(
    overrides: [
      importedImagesProvider(
        kind == ExportSourceKind.stitch
            ? ImageImportSessionKind.stitch
            : ImageImportSessionKind.grid,
      ).overrideWithValue(inputs),
      exportRepositoryProvider.overrideWith(
        (ref) => ExportRepositoryImpl(
          renderStitch: ref.read(renderStitchExportProvider),
          renderGrid: ref.read(gridExportRendererProvider),
          persistOverride: platform.persistSingle,
          batchAdapter: platform.batchAdapter,
        ),
      ),
    ],
  );
  container.read(currentExportSourceKindProvider.notifier).state = kind;
  container.read(exportControllerProvider.notifier).setFormat(format);
  container.read(watermarkConfigProvider.notifier).setEnabled(watermark);
  return container;
}

Future<List<int>> _save(
  String label,
  String phase,
  ProviderContainer container,
  AcceptancePlatform platform,
  int count,
) async {
  final result = await _phase(
    label,
    phase,
    platform,
    () => container.read(exportControllerProvider.notifier).save(),
  );
  expect(result, isA<SaveSuccess>().having((ok) => ok.count, 'count', count));
  expect(platform.outputSizes, hasLength(kIsWeb ? 1 : count));
  return List.of(platform.outputSizes);
}

Future<T> _phase<T>(
  String label,
  String phase,
  AcceptancePlatform platform,
  Future<T> Function() run,
) async {
  platform.beginPhase();
  final clock = Stopwatch()..start();
  try {
    return await run();
  } finally {
    clock.stop();
    final metrics = await platform.endPhase();
    // ignore: avoid_print
    print(
      '[export-acceptance] ${jsonEncode({'case': label, 'phase': phase, 'total_us': clock.elapsedMicroseconds, ...metrics})}',
    );
  }
}

ImportedImage _asImport(img.Image image, String name) => ImportedImage(
  sourcePath: name,
  bytes: img.encodeJpg(image, quality: 90),
  width: image.width,
  height: image.height,
  mimeType: 'image/jpeg',
  importedAt: DateTime.utc(2026),
);

img.Image _syntheticFixture() {
  final image = img.Image(width: 432, height: 288);
  for (final pixel in image) {
    pixel
      ..r = (pixel.x * 3) % 256
      ..g = (pixel.y * 5) % 256
      ..b = (pixel.x + pixel.y) % 256;
  }
  return image;
}

// Same screenshot-to-input transform as the paired VM preview benchmark.
List<ImportedImage> _stitchFixtures(img.Image source) {
  const cropWidth = _stitchWidth + _stitchCount;
  final scaled = source.width * _stitchHeight < source.height * cropWidth
      ? img.copyResize(source, width: cropWidth)
      : img.copyResize(source, height: _stitchHeight);
  final left = (scaled.width - cropWidth) ~/ 2;
  final top = (scaled.height - _stitchHeight) ~/ 2;
  return [
    for (var i = 0; i < _stitchCount; i++)
      _asImport(
        img.copyCrop(
          scaled,
          x: left + i,
          y: top,
          width: _stitchWidth,
          height: _stitchHeight,
        ),
        'stitch-$i.jpg',
      ),
  ];
}
