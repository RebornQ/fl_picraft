@TestOn('vm')
@Tags(['benchmark'])
library;

import 'dart:async';
import 'dart:io';

import 'package:fl_picraft/features/export/domain/entities/export_format.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_dispatch.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_state.dart';
import 'package:fl_picraft/features/export/presentation/providers/watermark_config_provider.dart';
import 'package:fl_picraft/features/grid/presentation/providers/grid_editor_provider.dart';
import 'package:fl_picraft/features/image_import/domain/entities/image_import_session_kind.dart';
import 'package:fl_picraft/features/image_import/domain/entities/imported_image.dart';
import 'package:fl_picraft/features/image_import/presentation/providers/image_import_provider.dart';
import 'package:fl_picraft/features/long_stitch/presentation/providers/stitch_editor_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

// Supply screenshots or photos to reproduce a representative workload.
// The checked-in icon keeps the harness runnable without local fixtures.
const _defaultFixture = 'icons/src/icon-stitch-1024.png';
const _stitchWidth = 1920;
const _stitchHeight = 1080;
const _stitchCount = 20;
const _measureFormatSwitch = bool.fromEnvironment(
  'PICRAFT_PREVIEW_BENCH_FORMAT_SWITCH',
);

img.Image _readFixture(String variable) {
  final path = Platform.environment[variable] ?? _defaultFixture;
  final decoded = img.decodeImage(File(path).readAsBytesSync());
  if (decoded == null) throw StateError('Cannot decode benchmark input $path');
  return decoded;
}

ImportedImage _asImport(img.Image image, String name) => ImportedImage(
  sourcePath: name,
  bytes: img.encodeJpg(image, quality: 90),
  width: image.width,
  height: image.height,
  mimeType: 'image/jpeg',
  importedAt: DateTime.utc(2026),
);

List<ImportedImage> _stitchFixtures() {
  final source = _readFixture('PICRAFT_STITCH_BENCH_FIXTURE');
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<ImportedImage> stitch;
  late List<ImportedImage> grid;

  setUpAll(() {
    stitch = _stitchFixtures();
    grid = [_asImport(_readFixture('PICRAFT_GRID_BENCH_FIXTURE'), 'grid.jpg')];
  });

  for (final kind in ExportSourceKind.values) {
    for (final format in ExportFormat.values) {
      for (final watermark in [false, true]) {
        test(
          '${kind.name} ${format.name} watermark=$watermark',
          () async {
            final container = ProviderContainer(
              overrides: [
                importedImagesProvider(
                  ImageImportSessionKind.stitch,
                ).overrideWithValue(stitch),
                importedImagesProvider(
                  ImageImportSessionKind.grid,
                ).overrideWithValue(grid),
              ],
            );
            addTearDown(container.dispose);
            container.read(currentExportSourceKindProvider.notifier).state =
                kind;
            final export = container.read(exportControllerProvider.notifier);
            final watermarkController = container.read(
              watermarkConfigProvider.notifier,
            );
            export.setFormat(format);
            watermarkController.setEnabled(watermark);
            switch (kind) {
              case ExportSourceKind.stitch:
                expect(
                  container.read(stitchEditorControllerProvider).hasImages,
                  isTrue,
                );
              case ExportSourceKind.grid:
                expect(
                  container.read(gridEditorControllerProvider).hasSource,
                  isTrue,
                );
            }

            // Keep the actual preview provider alive across the options change
            // so the second measurement retains its per-page state.
            var next = Completer<PreviewReady>();
            final clock = Stopwatch()..start();
            final subscription = container.listen<PreviewState>(
              previewControllerProvider,
              (_, state) {
                if (next.isCompleted) return;
                if (state is PreviewReady) next.complete(state);
                if (state is PreviewError) {
                  next.completeError(StateError(state.message));
                }
              },
            );
            addTearDown(subscription.close);
            final cold = await next.future;
            final coldMs = clock.elapsedMilliseconds;

            next = Completer<PreviewReady>();
            clock.reset();
            final updatedFormat = switch (format) {
              ExportFormat.png => ExportFormat.jpg,
              ExportFormat.jpg => ExportFormat.png,
            };
            final String setting;
            if (_measureFormatSwitch) {
              setting = 'format_to_${updatedFormat.name}';
              export.setFormat(updatedFormat);
            } else {
              switch (format) {
                case ExportFormat.png:
                  setting = 'watermark';
                  watermarkController.setEnabled(!watermark);
                case ExportFormat.jpg:
                  setting = 'quality';
                  export.setQuality(65);
              }
            }
            final updated = await next.future;
            clock.stop();

            final expectedCount = kind == ExportSourceKind.stitch ? 1 : 9;
            expect(cold.bytes, hasLength(expectedCount));
            expect(updated.bytes, hasLength(expectedCount));
            if (_measureFormatSwitch) {
              // Check the real format outside the timed span, without decoding.
              final decoder = switch (updatedFormat) {
                ExportFormat.png => img.PngDecoder(),
                ExportFormat.jpg => img.JpegDecoder(),
              };
              expect(updated.bytes.every(decoder.isValidFile), isTrue);
            }
            // ignore: avoid_print
            print(
              '[export-preview] ${kind.name} ${format.name} '
              'watermark=$watermark cold_ms=$coldMs '
              '${setting}_ms=${clock.elapsedMilliseconds} '
              'cold_bytes=${cold.totalSizeBytes} '
              'updated_bytes=${updated.totalSizeBytes}',
            );
          },
          timeout: const Timeout(Duration(minutes: 4)),
        );
      }
    }
  }
}
