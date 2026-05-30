import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:fl_picraft/features/image_import/data/datasources/drag_drop_datasource.dart';
import 'package:flutter_test/flutter_test.dart';

/// Unit tests for the `desktop_drop`-backed [DragDropDataSource].
///
/// `desktop_drop` accepts *any* file at the native layer and only hands
/// us the file list on drop-done, so the image-vs-not filtering that
/// `super_drag_and_drop`'s format declaration used to enforce natively
/// now lives in this data source. These tests pin that filtering +
/// byte-extraction contract.
///
/// All items are built via [DropItemFile.fromData] / [DropItemDirectory.
/// fromData] so `readAsBytes()` returns in-memory bytes and
/// `extraAppleBookmark` is null — no platform channel or file IO is
/// touched, keeping the tests hermetic.
void main() {
  const dataSource = DragDropDataSource();

  DropItemFile fileItem(String path, {Uint8List? bytes}) =>
      DropItemFile.fromData(bytes ?? Uint8List.fromList([1, 2, 3]), path: path);

  group('containsAcceptableImage', () {
    test('true when at least one supported image file is present', () {
      expect(
        dataSource.containsAcceptableImage([
          fileItem('/d/notes.txt'),
          fileItem('/d/photo.png'),
        ]),
        isTrue,
      );
    });

    test('false when no file carries a supported image extension', () {
      expect(
        dataSource.containsAcceptableImage([
          fileItem('/d/notes.txt'),
          fileItem('/d/archive.zip'),
        ]),
        isFalse,
      );
    });

    test('false for an empty drop', () {
      expect(dataSource.containsAcceptableImage(const []), isFalse);
    });

    test('extension match is case-insensitive', () {
      expect(
        dataSource.containsAcceptableImage([fileItem('/d/IMG_0001.JPEG')]),
        isTrue,
      );
    });

    test('a directory is never acceptable, even named like an image', () {
      final dir = DropItemDirectory.fromData(
        Uint8List(0),
        const <DropItem>[],
        path: '/d/album.png',
      );
      expect(dataSource.containsAcceptableImage([dir]), isFalse);
    });
  });

  group('extractDroppedImages', () {
    test('reads bytes for image files and skips non-images', () async {
      final png = Uint8List.fromList([10, 20, 30, 40]);
      final result = await dataSource.extractDroppedImages([
        fileItem('/d/notes.txt'),
        fileItem('/d/photo.png', bytes: png),
      ]);
      expect(result, hasLength(1));
      expect(result.single.bytes, png);
      expect(result.single.sourcePath, '/d/photo.png');
      expect(result.single.suggestedName, 'photo.png');
      expect(result.single.declaredMimeType, 'image/png');
    });

    test('skips directories', () async {
      final dir = DropItemDirectory.fromData(
        Uint8List(0),
        const <DropItem>[],
        path: '/d/folder',
      );
      expect(await dataSource.extractDroppedImages([dir]), isEmpty);
    });

    test('preserves order and infers mime per extension', () async {
      final result = await dataSource.extractDroppedImages([
        fileItem('/d/a.jpg'),
        fileItem('/d/b.webp'),
        fileItem('/d/c.tiff'),
      ]);
      expect(result.map((r) => r.declaredMimeType).toList(), [
        'image/jpeg',
        'image/webp',
        'image/tiff',
      ]);
      expect(result.map((r) => r.suggestedName).toList(), [
        'a.jpg',
        'b.webp',
        'c.tiff',
      ]);
    });

    test('empty drop yields no results', () async {
      expect(await dataSource.extractDroppedImages(const []), isEmpty);
    });
  });
}
