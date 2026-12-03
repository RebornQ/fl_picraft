@TestOn('browser')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:fl_picraft/features/export/data/datasources/web_zip_persist_adapter.dart';
import 'package:fl_picraft/features/export/data/repositories/export_repository_impl.dart';
import 'package:fl_picraft/features/export/domain/entities/export_format.dart';
import 'package:fl_picraft/features/export/domain/entities/save_result.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_dispatch.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_renderers.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_state.dart';
import 'package:fl_picraft/features/export/presentation/providers/watermark_config_provider.dart';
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
}

ImportedImage _fixture() {
  final source = img.Image(width: 288, height: 288);
  for (final pixel in source) {
    pixel
      ..r = (pixel.x * 3) % 256
      ..g = (pixel.y * 5) % 256
      ..b = 80;
  }
  return ImportedImage(
    sourcePath: 'web-grid.png',
    bytes: img.encodePng(source),
    width: source.width,
    height: source.height,
    mimeType: 'image/png',
    importedAt: DateTime.utc(2026),
  );
}
