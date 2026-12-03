@TestOn('browser')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:fl_picraft/features/export/data/datasources/web_zip_persist_adapter.dart';
import 'package:fl_picraft/features/export/data/repositories/export_repository_impl.dart';
import 'package:fl_picraft/features/export/domain/entities/export_format.dart';
import 'package:fl_picraft/features/export/domain/entities/save_result.dart';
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
    'cold grid save creates one Web ZIP with the final preview bytes',
    () async {
      final downloads = <({String name, Uint8List bytes})>[];
      final container = ProviderContainer(
        overrides: [
          importedImagesProvider(
            ImageImportSessionKind.grid,
          ).overrideWithValue([_fixture()]),
          exportRepositoryProvider.overrideWith((ref) {
            return ExportRepositoryImpl(
              renderGrid: ref.read(gridExportRendererProvider),
              batchAdapter: WebZipPersistAdapter(
                downloader: (bytes, name, mimeType) async {
                  expect(mimeType, 'application/zip');
                  downloads.add((name: name, bytes: bytes));
                  return const SaveSuccess(location: 'Downloads');
                },
              ),
            );
          }),
        ],
      );
      addTearDown(container.dispose);
      container.read(currentExportSourceKindProvider.notifier).state =
          ExportSourceKind.grid;
      container.read(gridEditorControllerProvider.notifier)
        ..setSpacing(0)
        ..setCornerRadius(7);
      final exporter = container.read(exportControllerProvider.notifier)
        ..setFormat(ExportFormat.jpg)
        ..setQuality(73);
      container.read(watermarkConfigProvider.notifier)
        ..setText('Web')
        ..setEnabled(true);

      // Save before starting preview so the ZIP adapter must pull from the
      // actual browser renderer, one cell at a time.
      expect(
        await exporter.save(),
        isA<SaveSuccess>().having((result) => result.count, 'count', 9),
      );
      final download = downloads.single;
      expect(download.name, endsWith('.zip'));
      final folder = download.name.substring(0, download.name.length - 4);
      final archive = ZipDecoder().decodeBytes(download.bytes);
      expect(archive.files.map((file) => file.name), [
        for (var i = 1; i <= 9; i++) '$folder/${folder}_$i.jpg',
      ]);

      final ready = Completer<PreviewReady>();
      final subscription = container.listen(previewControllerProvider, (
        _,
        next,
      ) {
        if (ready.isCompleted) return;
        switch (next) {
          case PreviewReady():
            ready.complete(next);
          case PreviewError(:final message):
            ready.completeError(StateError(message));
          case PreviewLoading() || PreviewEmpty():
            break;
        }
      }, fireImmediately: true);
      addTearDown(subscription.close);
      final preview = await ready.future.timeout(const Duration(seconds: 10));
      expect(preview.bytes, hasLength(9));
      for (var i = 0; i < preview.bytes.length; i++) {
        final bytes = archive.files[i].content;
        expect(bytes, preview.bytes[i], reason: 'ZIP cell ${i + 1}');
        expect(img.decodeJpg(bytes), isNotNull);
      }
    },
  );

  test(
    'Web grid refreshes match a fresh render after settings and edits',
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
      final export = container.read(exportControllerProvider.notifier)
        ..setFormat(ExportFormat.png);
      final mark = container.read(watermarkConfigProvider.notifier)
        ..setEnabled(false)
        ..setText('Web');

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

      Future<void> expectFreshPreview(
        String reason,
        void Function() update,
      ) async {
        next = Completer<PreviewReady>();
        update();
        final fresh = await next.future.timeout(const Duration(seconds: 10));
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
        expect(fresh.bytes, expected, reason: reason);
        expect(fresh.bytes, isNot(equals(current.bytes)), reason: reason);
        current = fresh;
      }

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
      export.setQuality(64);
      await expectFreshPreview('fresh preview scope after leaving', () {
        subscription = listen();
      });
      await expectFreshPreview('per-cell replacement', () {
        editor.setCellImage(0, _fixture(blue: 240));
      });
      await expectFreshPreview('settings with an active replacement', () {
        mark.setEnabled(false);
      });
    },
  );
}

ImportedImage _fixture({int blue = 80}) {
  final source = img.Image(width: 288, height: 288);
  for (final pixel in source) {
    pixel
      ..r = (pixel.x * 3) % 256
      ..g = (pixel.y * 5) % 256
      ..b = blue;
  }
  return ImportedImage(
    sourcePath: 'web-grid-$blue.png',
    bytes: img.encodePng(source),
    width: source.width,
    height: source.height,
    mimeType: 'image/png',
    importedAt: DateTime.utc(2026),
  );
}
