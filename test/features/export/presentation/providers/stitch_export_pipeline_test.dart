import 'dart:async';
import 'dart:typed_data';

import 'package:fl_picraft/app/stitch_export_renderer.dart';
import 'package:fl_picraft/features/export/data/preview_renderer.dart';
import 'package:fl_picraft/features/export/data/repositories/export_repository_impl.dart';
import 'package:fl_picraft/features/export/domain/entities/export_format.dart';
import 'package:fl_picraft/features/export/domain/entities/save_result.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_state.dart';
import 'package:fl_picraft/features/export/presentation/providers/process_bytes_fn.dart';
import 'package:fl_picraft/features/export/presentation/providers/processed_bytes_cache.dart';
import 'package:fl_picraft/features/export/presentation/providers/watermark_config_provider.dart';
import 'package:fl_picraft/features/image_import/domain/entities/image_import_session_kind.dart';
import 'package:fl_picraft/features/image_import/domain/entities/imported_image.dart';
import 'package:fl_picraft/features/image_import/presentation/providers/image_import_provider.dart';
import 'package:fl_picraft/features/long_stitch/presentation/providers/stitch_editor_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (format, text) in [
    (ExportFormat.png, null),
    (ExportFormat.png, '   '),
    (ExportFormat.jpg, 'PiCraft'),
  ]) {
    test(
      'stitch preview and cached or cold save agree for $format / "$text"',
      () async {
        final persisted = <Uint8List>[];
        var renderCount = 0;
        final container = ProviderContainer(
          overrides: [
            importedImagesProvider(
              ImageImportSessionKind.stitch,
            ).overrideWithValue([_fixture(40), _fixture(80)]),
            renderStitchExportProvider.overrideWithValue((
              source, {
              required watermark,
              required format,
              required quality,
            }) {
              renderCount++;
              return renderStitchExport(
                source,
                watermark: watermark,
                format: format,
                quality: quality,
              );
            }),
            processBytesFnProvider.overrideWith((ref) {
              throw StateError(
                'Stitch should not render from intermediate bytes.',
              );
            }),
            exportRepositoryProvider.overrideWith((ref) {
              return ExportRepositoryImpl(
                renderStitch: ref.read(renderStitchExportProvider),
                persistOverride: (bytes, savedFormat, fileName) async {
                  expect(savedFormat, format);
                  persisted.add(bytes);
                  return const SaveSuccess(location: 'captured');
                },
              );
            }),
          ],
        );
        addTearDown(container.dispose);

        final editor = container.read(stitchEditorControllerProvider.notifier);
        editor.setCornerRadius(12);
        editor.setSpacing(3);
        final exporter = container.read(exportControllerProvider.notifier);
        exporter.setFormat(format);
        if (format == ExportFormat.jpg) exporter.setQuality(77);
        if (text != null) {
          container.read(watermarkConfigProvider.notifier)
            ..setEnabled(true)
            ..setText(text);
        }

        // The legacy direct-render wrapper captures the previous
        // intermediate-PNG behavior for the same editor settings.
        final expected = await processExportBytes(
          source: await editor.render(),
          watermark: container.read(watermarkConfigProvider),
          format: format,
          quality: container.read(exportControllerProvider).quality,
        );
        final previewReady = Completer<PreviewReady>();
        final subscription = container.listen(previewControllerProvider, (
          _,
          next,
        ) {
          if (previewReady.isCompleted) return;
          switch (next) {
            case PreviewReady():
              previewReady.complete(next);
            case PreviewError(:final message):
              previewReady.completeError(StateError(message));
            case PreviewLoading() || PreviewEmpty():
              break;
          }
        }, fireImmediately: true);
        addTearDown(subscription.close);

        final preview = await previewReady.future.timeout(
          const Duration(seconds: 10),
        );
        final bytes = preview.bytes.single;
        expect(bytes, expected);
        expect(preview.totalSizeBytes, bytes.length);
        expect(renderCount, 1);

        final decoded = img.decodeImage(bytes)!;
        expect(decoded.width, 120);
        expect(decoded.height, 163);
        if (format == ExportFormat.png) {
          expect(decoded.getPixel(0, 0).a, 0);
        } else {
          expect(decoded.getPixel(0, 0).r, greaterThan(220));
        }

        expect(await exporter.save(), isA<SaveSuccess>());
        expect(persisted.single, same(bytes));
        expect(renderCount, 1);

        container.read(processedBytesCacheProvider.notifier).invalidate();
        expect(await exporter.save(), isA<SaveSuccess>());
        expect(persisted.last, bytes);
        expect(renderCount, 2);
      },
    );
  }
}

ImportedImage _fixture(int red) {
  final image = img.Image(width: 120, height: 80, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(red, 60, 70, 255));
  return ImportedImage(
    sourcePath: 'stitch-$red.png',
    bytes: img.encodePng(image),
    width: image.width,
    height: image.height,
    mimeType: 'image/png',
    importedAt: DateTime.utc(2026, 5, 20),
  );
}
