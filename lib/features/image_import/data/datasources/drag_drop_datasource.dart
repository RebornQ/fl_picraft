import 'package:desktop_drop/desktop_drop.dart';

import '../../domain/entities/raw_image_bytes.dart';

/// Image file extensions accepted from a desktop drag-drop session.
///
/// `desktop_drop` hands us OS file paths and accepts *any* file type at
/// the native layer, so the image-vs-not filtering that
/// `super_drag_and_drop`'s format declaration used to do natively now
/// lives here. Extensions are lower-cased and compared without the dot.
const Set<String> _kAcceptedImageExtensions = {
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'bmp',
  'tif',
  'tiff',
  'heic',
  'heif',
};

/// Data source helper for `desktop_drop`.
///
/// Doesn't host its own widget — `desktop_drop` requires the [DropTarget]
/// to live in the widget tree. The presentation layer ([ImageDropZone])
/// wires the [DropTarget] callbacks and delegates the actual
/// reading-bytes-from-[DropItem] work here so library imports stay
/// concentrated in `data/datasources/`.
class DragDropDataSource {
  const DragDropDataSource();

  /// Whether a completed drop carries at least one file whose extension
  /// looks like a supported image.
  ///
  /// `desktop_drop` only surfaces the file list on drop-done (its hover
  /// events carry just a pointer location), so this replaces the old
  /// `evaluateDropOver` intent: the widget calls it on `onDragDone` to
  /// short-circuit non-image drops before touching the controller.
  bool containsAcceptableImage(List<DropItem> files) {
    return files.any(_isAcceptableImageFile);
  }

  /// Extract image bytes from a completed drop. Directories, non-image
  /// items, and items that fail to read are skipped silently — the
  /// repository is responsible for surfacing the partial-success case.
  Future<List<RawImageBytes>> extractDroppedImages(List<DropItem> files) async {
    final results = <RawImageBytes>[];
    for (final item in files) {
      if (!_isAcceptableImageFile(item)) continue;
      final raw = await _readItem(item);
      if (raw != null) results.add(raw);
    }
    return results;
  }

  Future<RawImageBytes?> _readItem(DropItem item) async {
    final bookmark = item.extraAppleBookmark;
    final hasBookmark = bookmark != null && bookmark.isNotEmpty;
    // macOS sandbox: files dropped from Finder live outside the app
    // container and require security-scoped access keyed by the bookmark
    // bytes `desktop_drop` hands us. The grant must wrap the byte read,
    // then be released. On Windows / Linux (and macOS promise files
    // written inside the container) the bookmark is null/empty and these
    // calls never reach the platform channel — they are no-ops.
    //
    // The grant is started INSIDE the try so a stale / corrupt bookmark
    // that makes the platform call throw a PlatformException degrades to
    // "skip this one file" (return null), exactly like a failed read —
    // rather than escaping `extractDroppedImages` as an unhandled async
    // error that aborts the whole drop. `stop` still always runs in the
    // `finally`.
    try {
      if (hasBookmark) {
        await DesktopDrop.instance.startAccessingSecurityScopedResource(
          bookmark: bookmark,
        );
      }
      final bytes = await item.readAsBytes();
      return RawImageBytes(
        bytes: bytes,
        sourcePath: item.path.isEmpty ? null : item.path,
        suggestedName: _basename(item),
        declaredMimeType: _mimeForExtension(_extensionOf(item)),
      );
    } catch (_) {
      return null;
    } finally {
      if (hasBookmark) {
        await DesktopDrop.instance.stopAccessingSecurityScopedResource(
          bookmark: bookmark,
        );
      }
    }
  }

  bool _isAcceptableImageFile(DropItem item) {
    // Directories never carry a single image payload. Recursive folder
    // import is explicitly out of scope (see parent PRD "Out of Scope").
    if (item is DropItemDirectory) return false;
    final ext = _extensionOf(item);
    return ext != null && _kAcceptedImageExtensions.contains(ext);
  }

  String? _basename(DropItem item) {
    if (item.name.isNotEmpty) return item.name;
    final path = item.path;
    if (path.isEmpty) return null;
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  /// Lower-cased extension (without the leading dot) of [item]'s name —
  /// falling back to its path — or `null` when there is none.
  String? _extensionOf(DropItem item) {
    final source = item.name.isNotEmpty ? item.name : item.path;
    final dot = source.lastIndexOf('.');
    if (dot < 0 || dot == source.length - 1) return null;
    return source.substring(dot + 1).toLowerCase();
  }

  String? _mimeForExtension(String? ext) {
    switch (ext) {
      case 'png':
        return 'image/png';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'gif':
        return 'image/gif';
      case 'webp':
        return 'image/webp';
      case 'bmp':
        return 'image/bmp';
      case 'tif':
      case 'tiff':
        return 'image/tiff';
      case 'heic':
        return 'image/heic';
      case 'heif':
        return 'image/heif';
      default:
        return null;
    }
  }
}
