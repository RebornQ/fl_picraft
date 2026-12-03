import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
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
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:web/web.dart' as web;

import 'support/export_acceptance_web.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.shrink());
  final params = Uri.base.queryParameters;
  try {
    final kind = ExportSourceKind.values.byName(params['kind'] ?? 'grid');
    final initial = ExportFormat.values.byName(params['format'] ?? 'png');
    final short = (params['size'] ?? 'full') == 'short';
    final watermark = initial == ExportFormat.png;
    final source = await AcceptancePlatform.loadFixture(
      'benchmarks/fixtures/accept-${kind.name}.png',
    );
    final image = img.decodeImage(source);
    if (image == null) {
      throw StateError('Cannot decode the ${kind.name} fixture.');
    }
    final inputs = _inputs(image, kind, short);
    // Long Tasks reports whole browser tasks. Separate fixture preparation
    // from the first measured span, even when both run on the main thread.
    await Future<void>.delayed(Duration.zero);
    final platform = AcceptancePlatform();
    _log({
      'event': 'ready',
      'kind': kind.name,
      'format': initial.name,
      'size': params['size'],
      'input_pixels': [
        for (final i in inputs) [i.width, i.height],
      ],
    });
    try {
      await _measure(platform, inputs, kind, initial, watermark);
    } finally {
      platform.dispose();
    }
    _log({'event': 'done'});
  } catch (error, stack) {
    _log({'event': 'error', 'error': '$error', 'stack': '$stack'});
  }
}

Future<void> _measure(
  AcceptancePlatform platform,
  List<ImportedImage> inputs,
  ExportSourceKind kind,
  ExportFormat initial,
  bool watermark,
) async {
  final expected = kind == ExportSourceKind.grid ? 9 : 1;
  final active = _container(platform, inputs, kind, initial, watermark);
  late final int hitSize;
  try {
    var ready = Completer<PreviewReady>();
    ProviderSubscription<PreviewState>? subscription;
    try {
      final preview = await _phase(platform, 'cold_ready', () async {
        subscription = active.listen(previewControllerProvider, (_, state) {
          if (ready.isCompleted) return;
          if (state is PreviewReady) ready.complete(state);
          if (state is PreviewError) {
            ready.completeError(StateError(state.message));
          }
        }, fireImmediately: true);
        return ready.future;
      });
      _validatePreview(preview, expected, initial);
      await _phase(platform, 'first_image_frame', () async {
        final codec = await ui.instantiateImageCodec(preview.bytes.first);
        try {
          (await codec.getNextFrame()).image.dispose();
        } finally {
          codec.dispose();
        }
      });
      final cache = active.read(processedBytesCacheProvider);
      if (cache.length != 1) throw StateError('Expected a warm preview cache.');
      hitSize = await _save(platform, active, 'save_hit', expected);
      final export = active.read(exportControllerProvider.notifier);
      final mark = active.read(watermarkConfigProvider.notifier);
      var previous = preview;
      Future<void> change(
        String phase,
        ExportFormat format,
        void Function() update,
      ) async {
        final before = cache.keysInOrder.toSet();
        ready = Completer<PreviewReady>();
        final result = await _phase(platform, phase, () {
          update();
          return ready.future;
        });
        _validatePreview(result, expected, format);
        if (identical(previous.bytes, result.bytes) ||
            before.contains(cache.keysInOrder.last)) {
          throw StateError('Expected new preview bytes for $phase.');
        }
        previous = result;
      }

      if (initial == ExportFormat.png) {
        await change('watermark_off', initial, () => mark.setEnabled(false));
        await change(
          'png_to_jpg',
          ExportFormat.jpg,
          () => export.setFormat(ExportFormat.jpg),
        );
        await change(
          'jpg_quality_65',
          ExportFormat.jpg,
          () => export.setQuality(65),
        );
        await change('jpg_to_png', initial, () => export.setFormat(initial));
      } else {
        await change('jpg_quality_65', initial, () => export.setQuality(65));
        await change(
          'jpg_to_png',
          ExportFormat.png,
          () => export.setFormat(ExportFormat.png),
        );
        await change(
          'watermark_on',
          ExportFormat.png,
          () => mark.setEnabled(true),
        );
        await change('png_to_jpg', initial, () => export.setFormat(initial));
      }
    } finally {
      subscription?.close();
    }
  } finally {
    active.dispose();
  }

  final cold = _container(platform, inputs, kind, initial, watermark);
  try {
    if (cold.read(processedBytesCacheProvider).length != 0) {
      throw StateError('Expected an empty cache for the save miss.');
    }
    if (await _save(platform, cold, 'save_miss', expected) != hitSize) {
      throw StateError('Cache-hit and cache-miss payload lengths differ.');
    }
  } finally {
    cold.dispose();
  }
}

ProviderContainer _container(
  AcceptancePlatform platform,
  List<ImportedImage> inputs,
  ExportSourceKind kind,
  ExportFormat format,
  bool watermark,
) {
  final container = ProviderContainer(
    overrides: [
      importedImagesProvider(
        kind == ExportSourceKind.grid
            ? ImageImportSessionKind.grid
            : ImageImportSessionKind.stitch,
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
  container.read(exportControllerProvider.notifier)
    ..setFormat(format)
    ..setQuality(85);
  container.read(watermarkConfigProvider.notifier).setEnabled(watermark);
  return container;
}

Future<int> _save(
  AcceptancePlatform platform,
  ProviderContainer scope,
  String phase,
  int count,
) async {
  final result = await _phase(
    platform,
    phase,
    scope.read(exportControllerProvider.notifier).save,
  );
  if (result is! SaveSuccess ||
      result.count != count ||
      platform.outputSizes.length != 1) {
    throw StateError(
      'Expected one download for $count images in $phase; got $result.',
    );
  }
  return platform.outputSizes.single;
}

void _validatePreview(PreviewReady preview, int count, ExportFormat format) {
  if (preview.bytes.length != count ||
      preview.totalSizeBytes !=
          preview.bytes.fold(0, (size, bytes) => size + bytes.length)) {
    throw StateError(
      'Expected $count preview files and a matching size total.',
    );
  }
  final signature = format == ExportFormat.png
      ? const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
      : const [0xff, 0xd8, 0xff];
  for (final bytes in preview.bytes) {
    if (bytes.length < signature.length ||
        [
          for (var i = 0; i < signature.length; i++) bytes[i] == signature[i],
        ].contains(false)) {
      throw StateError('Expected ${format.name} preview data.');
    }
  }
}

Future<T> _phase<T>(
  AcceptancePlatform platform,
  String phase,
  Future<T> Function() operation,
) async {
  _log({'event': 'phase_start', 'phase': phase});
  platform.beginPhase();
  final clock = Stopwatch()..start();
  final result = await operation().timeout(const Duration(minutes: 3));
  clock.stop();
  _log({
    'event': 'phase',
    'phase': phase,
    'total_us': clock.elapsedMicroseconds,
    ...await platform.endPhase(),
    if (result is PreviewReady) 'preview_bytes': result.totalSizeBytes,
  });
  return result;
}

void _log(Map<String, Object?> fields) =>
    web.console.log('[export-web-release] ${jsonEncode(fields)}'.toJS);

List<ImportedImage> _inputs(
  img.Image image,
  ExportSourceKind kind,
  bool short,
) {
  if (kind == ExportSourceKind.grid) {
    return [
      _asImport(short ? img.copyResize(image, width: 1051) : image, 'grid.jpg'),
    ];
  }
  final (width, height, count) = short ? (640, 360, 2) : (1920, 1080, 20);
  final cropWidth = width + count;
  final scaled = image.width * height < image.height * cropWidth
      ? img.copyResize(image, width: cropWidth)
      : img.copyResize(image, height: height);
  final left = (scaled.width - cropWidth) ~/ 2;
  final top = (scaled.height - height) ~/ 2;
  return [
    for (var i = 0; i < count; i++)
      _asImport(
        img.copyCrop(scaled, x: left + i, y: top, width: width, height: height),
        'stitch-$i.jpg',
      ),
  ];
}

ImportedImage _asImport(img.Image image, String filename) => ImportedImage(
  sourcePath: filename,
  bytes: img.encodeJpg(image, quality: 90),
  width: image.width,
  height: image.height,
  mimeType: 'image/jpeg',
  importedAt: DateTime.utc(2026),
);
