import 'package:fl_picraft/features/export/data/image_encoder.dart';
import 'package:fl_picraft/features/export/domain/entities/export_format.dart';
import 'package:fl_picraft/features/long_stitch/data/renderers/stitch_image_renderer.dart';
import 'package:fl_picraft/features/long_stitch/domain/entities/stitch_mode.dart';
import 'package:fl_picraft/features/long_stitch/domain/usecases/stitch_render_request.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('opaque RGB and transparent layers keep the same stitch pixels', () {
    final rgb = _gradient(3, height: 8);
    final alpha = _gradient(4, height: 16)
      ..setPixelRgba(0, 0, 64, 128, 182, 144);
    final expected = img.Image(width: 32, height: 24, numChannels: 4);
    img.fill(expected, color: img.ColorRgba8(255, 255, 255, 255));
    img.compositeImage(expected, rgb, dstY: 0);
    img.compositeImage(expected, alpha, dstY: 8);

    final stitched = composeStitch(
      StitchRenderRequest(
        imageBytes: [img.encodePng(rgb), img.encodePng(alpha)],
        mode: StitchMode.vertical,
        spacing: 0,
        borderWidth: 0,
        borderColorArgb: 0,
        cornerRadius: 0,
        format: StitchExportFormat.png,
        jpegQuality: 85,
        subtitleOnlyMode: false,
        subtitleBandHeight: 1,
      ),
    );
    expect(stitched.getBytes(), expected.getBytes());
  });

  test(
    'direct JPG matches the previous white flattening and metadata rules',
    () {
      for (final source in [
        _gradient(3),
        _gradient(4),
        _gradient(4)..setPixelRgba(31, 15, 183, 17, 39, 128),
        _gradient(3)..exif.imageIfd.orientation = 6,
      ]) {
        final flat = img.Image(width: source.width, height: source.height);
        img.fill(flat, color: img.ColorRgb8(255, 255, 255));
        img.compositeImage(flat, source);
        expect(
          encodeExportImage(source, ExportFormat.jpg, quality: 65),
          img.encodeJpg(flat, quality: 65),
        );
      }
    },
  );
}

img.Image _gradient(int channels, {int height = 16}) {
  final source = img.Image(width: 32, height: height, numChannels: channels);
  for (final pixel in source) {
    pixel
      ..r = (pixel.x * 8 + pixel.y) & 0xff
      ..g = 255 - (pixel.x * 8 + pixel.y) % 256
      ..b = (pixel.x * 3 + pixel.y * 11) & 0xff
      ..a = 255;
  }
  return source;
}
