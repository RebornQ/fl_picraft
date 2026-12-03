import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../domain/entities/export_format.dart';
import '../domain/entities/export_quality.dart';

/// Re-encode [bytes] in the user-selected [format] with the
/// requested [quality] (JPG only).
///
/// * PNG path: decode → `encodePng` → lossless. Decoding the result
///   back must produce a pixel-identical image — see the round-trip
///   acceptance test in
///   `test/features/export/data/image_encoder_test.dart`.
/// * JPG path: decode → composite onto an opaque white canvas (JPG
///   has no alpha channel) → `encodeJpg(quality: ...)`. The quality
///   value is clamped to [kMinExportQuality]–[kMaxExportQuality]
///   before encoding so callers don't have to.
///
/// Pure-Dart and isolate-safe: only imports `package:image` (no
/// `dart:ui`). Callers may invoke this through `compute()` for heavy
/// images without trigger of `TextPainter` / `Canvas` restrictions
/// — see `.trellis/spec/frontend/directory-structure.md` →
/// "Pattern: Isolate-safe rasterizer in `data/`".
///
/// Returns the source bytes untouched when the input can't be
/// decoded (corrupt or unsupported file). The pipeline can still
/// persist *something* rather than crash; the caller surfaces a
/// snackbar based on the platform save result.
Uint8List encodeForExport(
  Uint8List bytes,
  ExportFormat format, {
  int quality = kDefaultExportQuality,
}) {
  // `img.decodeImage` invokes per-format `isValidFile` probes which
  // can throw on too-short / corrupt buffers (e.g. PSD's header read
  // crashes on 5 bytes). Treat any decode-time exception as
  // "unrecognized" and pass the bytes through.
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return bytes;
  }
  if (decoded == null) return bytes;
  return encodeExportImage(decoded, format, quality: quality);
}

/// Encodes an already composed canvas in the final export format.
Uint8List encodeExportImage(
  img.Image canvas,
  ExportFormat format, {
  int quality = kDefaultExportQuality,
}) {
  switch (format) {
    case ExportFormat.png:
      return img.encodePng(canvas);
    case ExportFormat.jpg:
      final clampedQuality = clampExportQuality(quality);
      if (_canEncodeOpaqueJpgDirectly(canvas)) {
        return img.encodeJpg(canvas, quality: clampedQuality);
      }
      final flat = img.Image(
        width: canvas.width,
        height: canvas.height,
        numChannels: 3,
      );
      img.fill(flat, color: img.ColorRgb8(255, 255, 255));
      img.compositeImage(flat, canvas);
      return img.encodeJpg(flat, quality: clampedQuality);
  }
}

bool _canEncodeOpaqueJpgDirectly(img.Image image) {
  final pixels = image.data;
  // An intermediate white canvas drops metadata and extra frames. Keep
  // that behavior and the existing blend for other pixel formats.
  if (pixels is! img.ImageDataUint8 ||
      image.hasPalette ||
      image.hasExif ||
      image.iccProfile != null ||
      image.hasAnimation) {
    return false;
  }
  if (pixels.numChannels == 3) return true;
  if (pixels.numChannels != 4) return false;
  final bytes = pixels.data;
  for (var i = 3; i < bytes.length; i += 4) {
    if (bytes[i] != 255) return false;
  }
  return true;
}
