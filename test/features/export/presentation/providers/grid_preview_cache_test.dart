import 'dart:async';

import 'package:fl_picraft/features/export/domain/entities/export_format.dart';
import 'package:fl_picraft/features/export/domain/usecases/render_grid_export.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_dispatch.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_renderers.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_state.dart';
import 'package:fl_picraft/features/export/presentation/providers/watermark_config_provider.dart';
import 'package:fl_picraft/features/grid/domain/entities/grid_type.dart';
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

  test(
    'grid preview matches a fresh render through settings and invalidation',
    () async {
      final source = StateProvider((ref) => _fixture());
      final container = ProviderContainer(
        overrides: [
          importedImagesProvider(
            ImageImportSessionKind.grid,
          ).overrideWith((ref) => [ref.watch(source)]),
        ],
      );
      addTearDown(container.dispose);
      container.read(currentExportSourceKindProvider.notifier).state =
          ExportSourceKind.grid;
      final editor = container.read(gridEditorControllerProvider.notifier);
      editor.setCornerRadius(8);
      final export = container.read(exportControllerProvider.notifier)
        ..setFormat(ExportFormat.png);
      final mark = container.read(watermarkConfigProvider.notifier)
        ..setEnabled(false)
        ..setText('Pi');

      var next = Completer<PreviewReady>();
      ProviderSubscription<PreviewState> listen() =>
          container.listen(previewControllerProvider, (_, state) {
            if (next.isCompleted) return;
            switch (state) {
              case PreviewReady():
                next.complete(state);
              case PreviewError(:final message):
                next.completeError(StateError(message));
              case PreviewLoading() || PreviewEmpty():
                break;
            }
          }, fireImmediately: true);

      var subscription = listen();
      addTearDown(() => subscription.close());
      var current = await next.future.timeout(const Duration(seconds: 10));

      Future<void> verify(PreviewReady preview, String reason) async {
        final settings = container.read(exportControllerProvider);
        final expected = await container
            .read(gridExportRendererProvider)
            .renderPreview(
              GridExportJob(
                source: GridRenderRequest.fromState(
                  container.read(gridEditorControllerProvider),
                ),
                watermark: container.read(watermarkConfigProvider),
                format: settings.format,
                quality: settings.quality,
              ),
            );
        expect(preview.bytes, expected, reason: reason);
        if (settings.format == ExportFormat.png) {
          for (final cell in preview.bytes) {
            final image = img.decodePng(cell)!;
            expect(image.getPixel(0, 0).a, 0, reason: reason);
            expect(image.getPixel(20, 20).a, 255, reason: reason);
          }
        }
      }

      Future<void> expectFreshPreview(
        String reason,
        void Function() update, {
        bool sameBytes = false,
      }) async {
        next = Completer<PreviewReady>();
        update();
        final fresh = await next.future.timeout(const Duration(seconds: 10));
        await verify(fresh, reason);
        expect(
          fresh.bytes,
          sameBytes ? equals(current.bytes) : isNot(equals(current.bytes)),
          reason: reason,
        );
        current = fresh;
      }

      await verify(current, 'cold rounded PNG');

      await expectFreshPreview(
        'watermark on warm crop',
        () => mark.setEnabled(true),
      );
      await expectFreshPreview(
        'JPG format on warm crop',
        () => export.setFormat(ExportFormat.jpg),
      );
      await expectFreshPreview(
        'JPG quality on warm crop',
        () => export.setQuality(73),
      );
      await expectFreshPreview(
        'PNG on warm crop preserves alpha',
        () => export.setFormat(ExportFormat.png),
      );
      await expectFreshPreview(
        'retry leaves final bytes unchanged',
        () => container.read(previewControllerProvider.notifier).refresh(),
        sameBytes: true,
      );
      await expectFreshPreview('different base image', () {
        container.read(source.notifier).state = _fixture(blue: 160);
      });
      await expectFreshPreview('new layout and crop', () {
        editor
          ..setGridType(GridType.g2x3)
          ..setSourceScale(1.25);
      });
      subscription.close();
      await container.pump();
      expect(container.exists(previewControllerProvider), isFalse);
      mark.setEnabled(false);
      await expectFreshPreview('fresh preview scope after leaving', () {
        subscription = listen();
      });
      await expectFreshPreview('per-cell replacement', () {
        editor.setCellImage(0, _fixture(blue: 240));
      });
      await expectFreshPreview('settings with an active replacement', () {
        mark.setEnabled(true);
      });
    },
  );
}

ImportedImage _fixture({int blue = 80}) {
  final source = img.Image(width: 288, height: 288, numChannels: 4);
  for (final pixel in source) {
    pixel
      ..r = (pixel.x * 3) % 256
      ..g = (pixel.y * 5) % 256
      ..b = blue
      ..a = 255;
  }
  return ImportedImage(
    sourcePath: 'preview-grid-$blue.png',
    bytes: img.encodePng(source),
    width: source.width,
    height: source.height,
    mimeType: 'image/png',
    importedAt: DateTime.utc(2026),
  );
}
