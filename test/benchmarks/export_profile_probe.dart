import 'dart:async';
import 'dart:io';

import 'package:extended_image/extended_image.dart';
import 'package:fl_picraft/features/export/domain/entities/export_format.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/export_dispatch.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_controller.dart';
import 'package:fl_picraft/features/export/presentation/providers/preview_state.dart';
import 'package:fl_picraft/features/export/presentation/providers/watermark_config_provider.dart';
import 'package:fl_picraft/features/export/presentation/widgets/preview_card.dart';
import 'package:fl_picraft/features/export/presentation/widgets/preview_thumbnail.dart';
import 'package:fl_picraft/features/image_import/domain/entities/image_import_session_kind.dart';
import 'package:fl_picraft/features/image_import/domain/entities/imported_image.dart';
import 'package:fl_picraft/features/image_import/presentation/providers/image_import_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Uint8List, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final key = GlobalKey<_HostState>();
  runApp(
    MaterialApp(
      home: Scaffold(body: _Host(key: key)),
    ),
  );
  try {
    await WidgetsBinding.instance.endOfFrame;
    final stitchSource = await _load('picraft-profile-stitch.png');
    const width = 1920, height = 1080, count = 20;
    final scaled =
        stitchSource.width * height < stitchSource.height * (width + count)
        ? img.copyResize(stitchSource, width: width + count)
        : img.copyResize(stitchSource, height: height);
    final left = (scaled.width - width - count) ~/ 2;
    final top = (scaled.height - height) ~/ 2;
    final stitch = [
      for (var i = 0; i < count; i++)
        _asImport(
          img.copyCrop(
            scaled,
            x: left + i,
            y: top,
            width: width,
            height: height,
          ),
          'stitch-$i.jpg',
        ),
    ];
    final grid = [
      _asImport(await _load('picraft-profile-grid.png'), 'grid.jpg'),
    ];
    final host = key.currentState!;
    final onlyKind = Platform.environment['PICRAFT_PROFILE_KIND'];
    for (final kind in ExportSourceKind.values) {
      if (onlyKind != null && onlyKind != kind.name) continue;
      for (final format in ExportFormat.values) {
        for (final watermark in [false, true]) {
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
          container.read(currentExportSourceKindProvider.notifier).state = kind;
          final export = container.read(exportControllerProvider.notifier)
            ..setFormat(format);
          final mark = container.read(watermarkConfigProvider.notifier)
            ..setEnabled(watermark);
          var next = Completer<PreviewReady>();
          final clock = Stopwatch()..start();
          final subscription = container.listen(previewControllerProvider, (
            _,
            state,
          ) {
            if (next.isCompleted) return;
            if (state is PreviewReady) next.complete(state);
            if (state is PreviewError) {
              next.completeError(StateError(state.message));
            }
          }, fireImmediately: true);
          host.show(container);
          final ready = await next.future.timeout(const Duration(minutes: 2));
          final readyMs = clock.elapsedMilliseconds;
          final rssAtReady = ProcessInfo.currentRss;
          var displayMs = -1;
          // A decoded image in the actual preview card's post-frame tree is
          // observable here. This does not time physical monitor presentation.
          while (clock.elapsedMilliseconds < readyMs + 5000) {
            await WidgetsBinding.instance.endOfFrame.timeout(
              const Duration(seconds: 6),
            );
            if (_hasThumbnail(host.context, ready.bytes.first)) {
              displayMs = clock.elapsedMilliseconds;
              break;
            }
          }
          final rssAtDisplay = ProcessInfo.currentRss;
          next = Completer<PreviewReady>();
          clock.reset();
          switch (format) {
            case ExportFormat.png:
              mark.setEnabled(!watermark);
            case ExportFormat.jpg:
              export.setQuality(65);
          }
          final updated = await next.future.timeout(const Duration(minutes: 2));
          stdout.writeln(
            '[export-profile] ${kind.name} ${format.name} watermark=$watermark ready_ms=$readyMs '
            'first_decoded_frame_ms=$displayMs updated_ms=${clock.elapsedMilliseconds} ready_bytes=${ready.totalSizeBytes} '
            'updated_bytes=${updated.totalSizeBytes} ready_rss=$rssAtReady display_rss=$rssAtDisplay peak_rss=${ProcessInfo.maxRss}',
          );
          host.show(null);
          await WidgetsBinding.instance.endOfFrame;
          subscription.close();
          container.dispose();
          PaintingBinding.instance.imageCache.clear();
          PaintingBinding.instance.imageCache.clearLiveImages();
        }
      }
    }
    await stdout.flush();
    exit(0);
  } catch (e, stack) {
    stderr.writeln('$e\n$stack');
    await stderr.flush();
    exit(1);
  }
}

bool _hasThumbnail(BuildContext root, Uint8List bytes) {
  var found = false;
  void visit(Element element, bool matches) {
    if (found) return;
    final widget = element.widget;
    if (widget is PreviewThumbnail) matches = identical(widget.bytes, bytes);
    if (matches && widget is ExtendedRawImage && widget.image != null) {
      found = true;
      return;
    }
    element.visitChildren((child) => visit(child, matches));
  }

  root.visitChildElements((child) => visit(child, false));
  return found;
}

Future<img.Image> _load(String name) async {
  final asset = await rootBundle.load('assets/icon/$name');
  final bytes = asset.buffer.asUint8List(
    asset.offsetInBytes,
    asset.lengthInBytes,
  );
  final image = img.decodeImage(bytes);
  if (image == null) throw StateError('Cannot decode $name.');
  return image;
}

ImportedImage _asImport(img.Image image, String name) => ImportedImage(
  sourcePath: name,
  bytes: img.encodeJpg(image, quality: 90),
  width: image.width,
  height: image.height,
  mimeType: 'image/jpeg',
  importedAt: DateTime.utc(2026),
);

class _Host extends StatefulWidget {
  const _Host({super.key});
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  ProviderContainer? _container;
  void show(ProviderContainer? container) =>
      setState(() => _container = container);

  @override
  Widget build(BuildContext context) {
    final container = _container;
    return container == null
        ? const SizedBox.shrink()
        : UncontrolledProviderScope(
            container: container,
            child: const PreviewCard(),
          );
  }
}
