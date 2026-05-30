import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/image_import_session_kind.dart';
import '../../domain/repositories/image_import_repository.dart'
    show kMaxImportSessionImages;
import '../providers/image_import_provider.dart';

/// Wraps a [child] in a `desktop_drop` [DropTarget] that funnels dropped
/// image files into the [imageImportControllerProvider] keyed by
/// [sessionKind].
///
/// This widget exists because `desktop_drop`'s [DropTarget] must live in
/// the widget tree — there's no way to express "drag-drop input" purely
/// from a data source. By owning the wiring here we still keep the actual
/// byte-extraction logic in `data/datasources/drag_drop_datasource.dart`;
/// the widget only knows the data source's `containsAcceptableImage` /
/// `extractDroppedImages` API.
///
/// Callers MUST decide explicitly which import session a drop belongs to
/// via [sessionKind] — the field is required (no default) so a caller
/// forgetting to pick a mode is a compile-time error rather than a silent
/// cross-mode leak.
///
/// ## Why the [DropTarget] is gated on [TickerMode]
///
/// `desktop_drop` delivers drops through a single broadcast listener and
/// dispatches `onDragDone` to *every* mounted [DropTarget] whose render
/// box contains the drop point — it is not a hit-test winner-takes-all
/// model. The long-stitch and grid editors both live inside the
/// `StatefulShellRoute.indexedStack`, so on desktop both screens (and
/// thus both [ImageDropZone]s) stay mounted simultaneously. Without
/// scoping, one Finder drop would import into *both* sessions.
///
/// go_router wraps each inactive branch in
/// `Offstage(offstage: true) + TickerMode(enabled: false)`, so
/// `TickerMode.of(context)` is `true` only for the branch the user is
/// actually looking at. Feeding that into [DropTarget.enable] makes the
/// offstage editor's target remove its listener entirely — the active
/// editor is the sole recipient of the drop. This also disables the
/// target when a dialog / modal route covers the editor, which is the
/// desirable behavior per `desktop_drop`'s own guidance.
///
/// On platforms without desktop drag-drop (mobile), [DropTarget] simply
/// never receives events, so the widget is harmless to wrap
/// unconditionally.
class ImageDropZone extends ConsumerWidget {
  const ImageDropZone({
    super.key,
    required this.child,
    required this.sessionKind,
    this.onDragOver,
    this.onDragLeave,
  });

  /// The content to wrap. Often a `Stack` containing the editor's
  /// canvas and an overlay highlight that listens to [onDragOver].
  final Widget child;

  /// Which import session this drop zone feeds. Each editor screen
  /// passes its own kind (`.stitch` / `.grid` / …) so drops never
  /// leak between modes.
  final ImageImportSessionKind sessionKind;

  /// Optional hover-state callback. Fires `true` while a drag is over the
  /// region, `false` when it leaves or completes. The OS-level copy
  /// cursor is provided natively by `desktop_drop`; this callback is for
  /// driving an in-app highlight overlay.
  final ValueChanged<bool>? onDragOver;

  /// Convenience alias for `onDragOver(false)` so callers can express
  /// "the dragee left without dropping" semantically.
  final VoidCallback? onDragLeave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dataSource = ref.watch(dragDropDataSourceProvider);

    return DropTarget(
      // See the class doc: only the on-screen branch's target is live so
      // an IndexedStack-preserved sibling editor never co-imports a drop.
      enable: TickerMode.of(context),
      onDragEntered: (_) => onDragOver?.call(true),
      onDragExited: (_) {
        onDragOver?.call(false);
        onDragLeave?.call();
      },
      onDragDone: (details) async {
        onDragOver?.call(false);
        // `desktop_drop` accepts any file at the native layer; ignore
        // drops that carry no supported image (non-image feedback is
        // intentionally out of scope per the PRD).
        if (!dataSource.containsAcceptableImage(details.files)) return;
        // Gate session-full BEFORE attempting extraction so we don't
        // waste cycles decoding bytes the controller would just refuse.
        // The controller's `_appendCapped` is the authoritative cap, but
        // surfacing the rejection here lets us show an immediate
        // snackbar (the controller's `lastWarning` is not currently
        // wired to any listener) and skip the no-op import round-trip.
        final isFull = ref.read(imageImportSessionFullProvider(sessionKind));
        if (isFull) {
          final messenger = ScaffoldMessenger.maybeOf(context);
          messenger?.showSnackBar(
            SnackBar(content: Text('已达上限 $kMaxImportSessionImages 张')),
          );
          return;
        }
        final raw = await dataSource.extractDroppedImages(details.files);
        if (raw.isEmpty) return;
        await ref
            .read(imageImportControllerProvider(sessionKind).notifier)
            .addFromDrop(raw);
      },
      child: child,
    );
  }
}
