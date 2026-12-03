# Directory Structure

> How Flutter code is organized in this project.

---

## Overview

This project follows **Clean Architecture + Feature-First** pattern with Riverpod for state management and Material Design 3 for UI.

Each feature is self-contained with `data/`, `domain/`, `presentation/` layers. Cross-feature dependencies go through `domain/` interfaces.

---

## Directory Layout

```
lib/
  app/                  # App-level config (routes, theme, DI)
    app.dart            # Root widget with providers
    router.dart         # GoRouter configuration
    theme/              # App theme, color schemes
  core/                 # Shared utilities, constants, extensions
    network/            # Dio client, interceptors (future)
    storage/            # Local persistence (shared_preferences, hive, etc.)
    theme/              # MD3 theme, design tokens from DESIGN.md
    error/              # Failure types, error handling
    utils/              # Common helpers, extensions
    widgets/            # Shared widgets (buttons, inputs, cards)
  features/
    <feature>/
      data/             # Repositories impl, data sources, models (DTOs)
        datasources/    # Local/remote data sources
        models/         # Data models (JSON serializable)
        repositories/   # Repository implementations
      domain/           # Entities, repository interfaces, use cases
        entities/       # Business entities
        repositories/   # Repository interfaces (abstract)
        usecases/       # Use case classes (optional, for complex logic)
      presentation/     # Screens, widgets, Riverpod providers
        providers/      # Riverpod providers (StateNotifier, StateProvider)
        screens/        # Full-screen widgets
        widgets/        # Feature-specific widgets
  main.dart             # Entry point
```

---

## Module Organization

### Feature Module Structure

Each feature under `lib/features/` follows the same pattern:

```
features/
  auth/                  # Example: authentication feature
    data/
      datasources/
        auth_local_ds.dart    # Local storage (tokens, user prefs)
        auth_remote_ds.dart   # API calls (if needed in future)
      models/
        user_model.dart       # DTO for API responses
      repositories/
        auth_repository_impl.dart
    domain/
      entities/
        user.dart             # Business entity
      repositories/
        auth_repository.dart  # Interface
      usecases/
        login_usecase.dart    # (Optional)
    presentation/
      providers/
        auth_provider.dart    # Riverpod StateNotifier
        auth_state.dart       # State class
      screens/
        login_screen.dart
        register_screen.dart
      widgets/
        auth_form.dart
```

### Cross-feature Dependencies

- Features should **never** import from another feature's `data/` or `presentation/` layers
- Cross-feature communication goes through `domain/` interfaces
- Use Riverpod providers for shared state between features

---

## Data-Layer Patterns

These two patterns govern how the `data/datasources/` and
`data/repositories/` layers stay clean of third-party / platform leakage.
Triggered every time you wrap a Flutter / Dart plugin (image_picker,
super_clipboard, file_picker, http clients, native channels…).

### Pattern: Data-source DTO isolation

**Problem**: Plugin SDKs return their own concrete types — `XFile` from
`image_picker`, `ClipboardDataReader` from `super_clipboard`,
`PerformDropEvent` from `super_drag_and_drop`. If a `*_datasource.dart`
exposes those types in its public API, the repository (and any future
caller) ends up importing the plugin just to name the parameter — the
abstraction leak that `cross-layer-thinking-guide.md` calls "Mistake 3:
Leaky Abstractions".

**Solution**: Define a small, library-agnostic DTO in
`domain/entities/` (e.g. `RawImageBytes`). Each datasource accepts /
returns the DTO and keeps the plugin types confined to its own file.
Repository methods compose datasources via the DTO.

**Wrong**:
```dart
// data/repositories/image_import_repository_impl.dart
import 'package:image_picker/image_picker.dart';   // ← plugin leaks into repo
import 'package:super_clipboard/super_clipboard.dart';

Future<List<ImportedImage>> normalize(List<XFile> files) { ... }
Future<List<ImportedImage>> normalize(ClipboardDataReader reader) { ... }
```

**Correct**:
```dart
// domain/entities/raw_image_bytes.dart      ← zero plugin imports
class RawImageBytes {
  const RawImageBytes({
    required this.bytes,
    this.sourcePath,
    this.suggestedName,
    this.declaredMimeType,
  });
  final Uint8List bytes;
  final String? sourcePath;
  final String? suggestedName;
  final String? declaredMimeType;
}

// data/datasources/gallery_picker_datasource.dart
import 'package:image_picker/image_picker.dart';
Future<List<RawImageBytes>> pick({int limit = 20}) async {
  final files = await ImagePicker().pickMultiImage(limit: limit);
  return [for (final f in files) RawImageBytes(bytes: await f.readAsBytes(), ...)];
}

// data/repositories/image_import_repository_impl.dart
// ↑ has zero plugin imports; only knows RawImageBytes
Future<ImportResult> importRawBytes(List<RawImageBytes> raw) { ... }
```

**Why it works**: The repository is testable with plain `RawImageBytes`
fixtures — no need to mock `XFile` or `ClipboardDataReader`. Adding a
fifth import source (e.g. cloud) means writing one new datasource that
emits `RawImageBytes`; the repository signature does not change.

### Pattern: Platform-aware datasource dispatch

**Problem**: A single Flutter app must run on six platforms but most
plugins only cover a subset. `image_picker` doesn't expose multi-select
on desktop; `file_picker` doesn't expose camera capture on mobile. If
the dispatch lives in the presentation layer (e.g. an `if (kIsWeb)`
inside a widget's `onTap`), every consumer reimplements the same
platform check — and the plugin import leaks into the widget tree.

**Solution**: Hide the platform branching inside the datasource. The
public method is a single signature; the body switches on
`defaultTargetPlatform` / `kIsWeb` and delegates to the appropriate
plugin. Presentation widgets call one method and never know which plugin
runs.

**Correct**:
```dart
// data/datasources/gallery_picker_datasource.dart
class GalleryPickerDataSource {
  Future<List<RawImageBytes>> pickMulti({required int limit}) {
    if (_isDesktop) return _pickViaFilePicker(limit);     // file_picker
    return _pickViaImagePicker(limit);                    // image_picker (mobile/web)
  }

  bool get _isDesktop =>
      !kIsWeb && {TargetPlatform.macOS, TargetPlatform.windows,
                  TargetPlatform.linux}.contains(defaultTargetPlatform);
}
```

For datasources where an entire source is **unavailable** on a platform
(e.g. camera on desktop), apply **three-layer defense**:
1. Static `isSupported` getter on the datasource — UI reads this to
   hide the entry-point button.
2. Repository short-circuits with a typed failure (e.g.
   `UnsupportedSource('camera')`) before calling the datasource — so
   misbehaving callers fail loudly with a domain-shape error, not a
   stack trace.
3. Datasource itself throws `UnsupportedError` — last-line guarantee
   that we never invoke the wrong plugin on the wrong platform.

```dart
class CameraCaptureDataSource {
  static bool get isSupported =>
      !kIsWeb && {TargetPlatform.android, TargetPlatform.iOS}
          .contains(defaultTargetPlatform);

  Future<RawImageBytes?> capture() {
    if (!isSupported) {
      throw UnsupportedError('Camera capture unavailable on this platform.');
    }
    // ...
  }
}
```

**Why three layers**: UI defense alone breaks if a future feature
forgets the check. Repository defense alone leaks plugin types into the
error path. Datasource defense alone surfaces an opaque crash to the
user. All three together let UI hide the button, give the repository a
typed failure for snackbar UX, and still crash loudly during dev if a
new caller is added that doesn't check `isSupported`.

### Pattern: Isolate-safe rasterizer in `data/`

**Problem**: Image composition steps in the export pipeline (watermark
overlay, format encode, thumbnail downscale) are CPU-heavy and must run
off the main isolate via `compute()` to keep the UI responsive. But
`dart:ui` text/canvas APIs (`TextPainter`, `Canvas.drawParagraph`,
`PictureRecorder`) only function on the main isolate — calling them from
`compute()` either throws or returns blank output.

**Solution**: Keep any `data/` function that is callable from `compute()`
**free of `dart:ui` imports**. Use pure-Dart libraries (the `image`
package's `Image` + `drawString` + `encodePng`/`encodeJpg`) so the same
function runs on either isolate.

| Layer | Allowed image APIs | Forbidden when isolate-callable |
|-------|--------------------|----------------------------------|
| `domain/` | None (pure logic only — geometry, config) | Everything `dart:ui`-shaped |
| `data/` (isolate-callable) | `package:image` (pure Dart), raw `Uint8List` | `dart:ui` `TextPainter`, `Canvas`, `PictureRecorder`, `MediaQuery`-derived sizes |
| `presentation/` | Anything (`CustomPainter`, `RepaintBoundary`, `dart:ui`) | — (main isolate by definition) |

**Wrong**:
```dart
// data/watermark_renderer.dart — looks fine, blows up under compute()
import 'dart:ui' as ui;

Future<Uint8List> applyWatermark(Uint8List src, WatermarkConfig cfg) async {
  final image = await decodeImageFromList(src);          // dart:ui
  final recorder = ui.PictureRecorder();                 // dart:ui
  final canvas = ui.Canvas(recorder);
  final tp = TextPainter(text: TextSpan(text: cfg.text))..layout();
  tp.paint(canvas, computeAnchor(cfg.anchor, ...));      // throws in isolate
  // ...
}

// caller
final bytes = await compute(applyWatermark, request);    // hangs / errors
```

**Correct**:
```dart
// data/watermark_renderer.dart — pure Dart, isolate-safe
import 'package:image/image.dart' as img;

Future<Uint8List> applyWatermark(Uint8List src, WatermarkConfig cfg) async {
  if (!cfg.hasVisibleWatermark) return src;              // short-circuit
  final decoded = img.decodeImage(src);                  // pure Dart
  if (decoded == null) return src;

  final font = _pickFont(cfg.fontSize);                  // bitmap font
  final (x, y) = computeAnchor(
    cfg.anchor,
    canvas: (decoded.width, decoded.height),
    text: img.measureString(font, cfg.text),
  );
  img.drawString(decoded, cfg.text, font: font, x: x, y: y,
                 color: img.ColorRgba8(255, 255, 255, (cfg.opacity * 255).round()));
  return Uint8List.fromList(
    _preservesFormat(src) == ImageFormat.png ? img.encodePng(decoded) : img.encodeJpg(decoded),
  );
}

// caller
final bytes = await compute(_applyWatermarkEntry, request);  // works
```

**Trade-off — bitmap font glyph coverage**: The `image` package ships
`arial14` / `arial24` / `arial48` which are **ASCII-only**. Non-ASCII
(CJK, emoji) characters silently fall through to blank space. Three
mitigations, in order of cost:

1. **Document the limitation** at the public-API doc comment (current
   approach for watermark — see `lib/features/export/data/watermark_renderer.dart`).
2. **Pre-compile a custom bitmap font** with Unicode coverage via
   `image`'s `BitmapFont.fromZip` and ship it as an asset.
3. **Split the path**: keep an isolate-safe pure-Dart implementation
   for ASCII and route Unicode inputs through a main-isolate `dart:ui`
   renderer (slower, but full coverage). Only worth it when Unicode
   watermarks are a product requirement, not a nice-to-have.

**Validation**: For any new `data/` rasterizer,
1. `grep -n "package:flutter\|dart:ui" lib/features/<f>/data/` returns
   no hits in files marked `// isolate-callable`.
2. Add a test that calls the function via `await compute(fn, input)` —
   not just `await fn(input)`. Many `dart:ui` failures only surface on
   the isolate path.

### Contract for encoding a composed raster once

**Scope.** Use the raster pipeline when a file is produced from editor inputs.
For long stitch, `lib/app/stitch_export_renderer.dart` is the composition
entry point. It calls the renderer and output operations inside one `compute`
job on native platforms. Web `compute` executes on the current event loop.

**Signatures.**

```dart
img.Image composeStitch(StitchRenderRequest request);
bool drawWatermark(img.Image canvas, WatermarkConfig config);
Uint8List encodeExportImage(
  img.Image canvas,
  ExportFormat format, {
  int quality = kDefaultExportQuality,
});
```

The encoder's optional `quality` defaults to `kDefaultExportQuality`.
`drawWatermark` mutates the canvas when the watermark can be drawn and returns
whether the settings and canvas width allow drawing.

**Data contract.** The job receives original bytes, layout options, watermark,
format and quality. Keep the mutable raster inside the job. Its output is the
selected format's final bytes. The long-stitch preview and the uncached
`StitchRenderExportSource` repository path both use `renderStitchExportProvider`.
When the result cache matches the inputs, pass its bytes to `persistOnly`.
A cached preview can be restored while a superseded render is still running.
Only queue behind that render when the current inputs require a new result.
Existing encoded input entry points delegate to the same pixel operations.

**Error behavior.** Empty or undecodable stitch inputs fail the job. The
preview reports `PreviewError` and the save path reports `SaveFailure` through
the existing error translation. Propagate compute failures without scheduling
a second render on the UI isolate.

**Cases.** A visible watermark draws onto the composed raster before encoding.
A disabled or blank watermark skips drawing, so rounded PNG corners retain
alpha. JPG flattens alpha to white and clamps the selected quality during final
encoding. A non-palette RGB8 layer has implicit alpha 255 and may be copied
directly into the stitch canvas. The JPG encoder may skip the white composite
only for 8-bit RGB(A) with every alpha sample opaque and no palette, EXIF,
ICC profile, or extra frames. Other inputs keep the white composite, which
also preserves the previous metadata handling. An intermediate PNG round
trip on this path consumes both CPU time and a full decode buffer.

**Test assertions.** Exercise the real job via the preview provider and cold
save, assert equal final bytes for equivalent inputs, and verify that a cache
hit does not call the renderer. Decode PNG and JPG fixtures to check corner
alpha or white backing and watermark pixels. The tagged
`test/benchmarks/export_preview_benchmark_test.dart` harness exercises the
production preview with cold inputs and a setting change.

**Composition example.** The final encode belongs after all pixel operations.

```dart
// Re-encodes a complete intermediate image before applying output options.
final intermediate = await stitchRenderer.render(request);
final result = await processExportBytes(
  source: intermediate, watermark: watermark, format: format, quality: quality,
);

// Inside the raster job, apply all options before the only encode.
final canvas = composeStitch(request);
drawWatermark(canvas, watermark);
final result = encodeExportImage(canvas, format, quality: quality);
```

### Contract for composing and saving an editor grid

**Scope.** The editor sends a `GridRenderRequest` snapshot to the export
pipeline. `lib/app/grid_export_renderer.dart` connects the grid pixel renderer
with the shared export watermark and encoder. `GridImageRenderer.render`
remains a direct PNG API for callers that need it, and `GridExportSource`
continues to accept already encoded cells.

**Signatures.** `GridExportJob` carries the source, watermark, format and quality
from one export. `RenderGridExport` and `GridExportSession` define the boundary:

```dart
// RenderGridExport
Future<List<Uint8List>> renderPreview(GridExportJob job);
Future<GridExportSession> open(GridExportJob job);
// GridExportSession
Future<Uint8List> renderCell(int index);
Future<void> close();
```

**Data contract.** Native preview runs one `compute` job; Web preview uses a
local session. On a result cache hit, save uses `persistOnly`. On a miss the
repository opens one session lazily inside `BatchPersistAdapter.next(i)` and
closes it in `finally`. A native save session owns one worker for the batch;
Web sessions keep the raster on the current event loop. Both prepare one base
crop, compose one mutable cell at a time in
row-major order, draw the watermark, and encode the selected format once. A
session only receives sequential pulls. Saves receive only final bytes;
preview keeps all final bytes, and desktop/mobile pull, write and discard each
cell. The Web session yields a browser event-loop turn after preparing the
base and after each final cell, including before the Web adapter builds one
ZIP. Yield with a timer; a chain of completed futures alone can run entirely
in microtasks and still block browser events. Preview keeps its generation
guard because user settings can change between cells.

The preview controller obtains one `GridPreviewBinding` with
`render(GridExportJob)` and `clear()`. `GridPreviewScope` reuses one
prepared crop when the original byte object, grid type, spacing, corner
radius, offset and scale match, and there are no replacements. Its 16 MiB
cap covers retained pixel and palette buffers; image metadata, existing
import bytes and in-flight allocations are outside the cap. Animated images,
extra channels, replacements and crops above the cap use a fresh preparation
for the job. Clear the scope on grid edits, retry, a switch away from the grid,
and controller disposal. Native preview uses a short-lived `compute` job:
on a miss it returns final bytes and, when eligible, the crop; on a hit it
sends a copy of the retained crop to the job and gets only final bytes back.
Web uses the retained crop directly. Compose and encode each output cell
separately so watermark changes cannot mutate the crop. The repository never
uses the preview scope.

**Validation and errors.**

| Condition | Result |
| --- | --- |
| Desktop directory choice is cancelled | No pull, no worker, no decode |
| Base decode or worker startup fails | Preview reports an error, or the first save pull throws to the adapter |
| A save pull or write fails | The adapter handles the failure, retains previously written native files and reports their count when applicable; Web creates no partial download |
| The adapter returns early or completes | The repository closes the session, including on error |
| A Web preview's grid source changes while it renders | Invalidate the retained crop and stop the old batch before its next cell; the preview's generation guard discards any old result |
| A native preview finishes after its scope was cleared | Its crop cannot repopulate the scope; the preview's generation guard discards any old result |

**Cases.** A winning preview's final bytes can be saved without re-rendering.
An uncached nine-cell export performs one base decode and nine final encodes;
replacement cells have their own input decode. Geometry that consumes all cell
space keeps the requested cell count through transparent placeholders. The old
PNG round trip converted HDR cells (except `uint16`) and unpaletted,
multichannel cells below eight bits to `uint8`. Preserve that conversion in
memory before watermark blending so floating-point inputs retain their previous
appearance. Ordinary RGB and RGBA cells need no conversion.

**Test assertions.** Use the production preview and cold save paths to assert
cell order, legacy parity on representative inputs, cache reuse, PNG alpha
and JPG backing. Compare visibly watermarked output from floating-point TIFF
with the old PNG path to catch removal of the conversion. Exercise the native
worker and use real adapters with fake
persistence to check directory cancellation, partial saves and cleanup. Run
`test/features/export/presentation/providers/grid_export_web_test.dart` on
Chrome to exercise the real ZIP composer and compare entries with preview.
Run `test/features/export/presentation/providers/grid_preview_cache_test.dart`
on both VM and Chrome. Change format and watermark, switch source, retry or
reopen the preview, and compare each final cell with a fresh render.

**Composition example.** Keep pixel work together and let the save adapter pull:

```dart
// Wrong: encodes every cell as PNG before the adapter can even cancel.
final cells = await gridImageRenderer.render(request);
// Correct: first adapter pull opens the worker; the adapter controls pacing.
final active = session ??= await renderer.open(job);
return await active.renderCell(index);
```

### Pattern: Batch persistence adapter per platform (3-file conditional import for web composer)

> Captured from `05-21-batch-export-all`.

**Problem**: Features that persist **multiple** outputs in one user
action (grid export, batch share, multi-file save) need different UX
shapes per platform — desktop wants one directory pick + many writes,
mobile wants the gallery loop, web wants a single ZIP download.
Embedding the dispatch in a repository loop (`if (kIsWeb) { ... } else
if (mobile) { ... } else { ... }`) is the same anti-pattern as a
presentation-layer `if (kIsWeb)` — it duplicates platform knowledge
across consumers and ties memory shape to platform branching.

**Solution**: define an **interface** in the feature's `data/datasources/`
with a pull-based contract (the adapter calls `next(i)` to request
each cell), then one **implementation per platform**. The repository
calls a single `defaultBatchPersistAdapter()` factory and hands every
adapter the same closure — the closure stays platform-agnostic.

**File layout** (concrete: `lib/features/export/data/datasources/`):

```
batch_persist_adapter.dart            # interface + dispatch factory
desktop_directory_persist_adapter.dart  # macOS / Windows / Linux impl
mobile_gallery_persist_adapter.dart   # iOS / Android impl
web_zip_persist_adapter.dart          # Web impl (wraps composer + downloader)
web_zip_composer.dart                 # public entry; conditional import
web_zip_composer_stub.dart            # non-web build (throws)
web_zip_composer_web.dart             # web build; imports package:archive
```

**Why split the composer into 3 files**: `package:archive` is a pure-
Dart ZIP packager, but we only need it on web. Bringing it into the
desktop / mobile bundles is wasted bytes. The conditional import
topology in `web_zip_composer.dart` (`import 'web_zip_composer_stub.dart'
if (dart.library.js_interop) 'web_zip_composer_web.dart';`) keeps
`archive` confined to the web compile graph. Mirrors the existing
`web_blob_download_*.dart` topology — see
`dependencies-and-platforms.md` → "Export: Batch persistence is a
`BatchPersistAdapter` per platform".

**Interface contract** (pull-based, so each adapter decides memory shape):

```dart
abstract class BatchPersistAdapter {
  Future<SaveResult> persistMany({
    required int total,                                // upper bound
    required Future<Uint8List?> Function(int index) next,  // pull callback
    required ExportFormat format,                      // suggestedName extension
    required DateTime at,                              // batch-wide timestamp
  });
}
```

The repository builds the `next` closure once and hands it to whichever
adapter the factory returns — no platform conditionals leak into the
repo. Each adapter's per-cell partial-save accounting (cancel / mid-
loop failure) lives **inside** the adapter, so the repo's loop body
disappears entirely.

**Where this lives** (current implementation):

- Interface + factory: `lib/features/export/data/datasources/batch_persist_adapter.dart`
- Per-platform impls: `desktop_directory_persist_adapter.dart`,
  `mobile_gallery_persist_adapter.dart`, `web_zip_persist_adapter.dart`
- Web composer (conditional import): `web_zip_composer.dart` +
  `_stub.dart` + `_web.dart` (only `_web.dart` imports
  `package:archive/archive.dart`)
- Repository delegation: `data/repositories/export_repository_impl.dart`
  → `_persistGrid` for editor and encoded input, and `persistOnly` for cached batches

**Required tests** (one file per adapter + one for the interface):

```
test/features/export/data/datasources/
  batch_persist_adapter_test.dart            # pull-based contract
  desktop_directory_persist_adapter_test.dart
  mobile_gallery_persist_adapter_test.dart
  web_zip_persist_adapter_test.dart          # reverse-decode the ZIP
  fake_batch_persist_adapter.dart            # shared test fixture
```

Repository delegation tests (in
`test/features/export/data/export_repository_impl_test.dart`) inject
`FakeBatchPersistAdapter` so the repo's hand-off is verifiable
without real plugin channels.

---

## Domain-Layer Patterns

These patterns keep `domain/` framework-free — no Flutter imports, no
`dart:ui`, no `package:image`. Domain stays pure Dart so business logic
remains testable in isolation and reusable across any UI shell (CLI tool,
isolate code, headless tests).

### Pattern: Framework-free domain entities and enums

**Problem**: It is tempting to attach UI helpers directly to a
`domain/entities/` enum or class — e.g. `GridType.icon` returning a
Material `IconData`, or a `Status` enum exposing a Flutter `Color`. The
enum gets read in the widget tree, so it feels natural to "co-locate" the
icon mapping next to the value. But once
`lib/features/<f>/domain/entities/<entity>.dart` imports
`package:flutter/material.dart`:

- `domain/` is no longer testable as pure Dart — every test pulls Flutter
- The layer boundary collapses: presentation code can be written against
  the entity's UI helpers, hiding that those helpers are actually UI
  concerns that belong elsewhere
- The entity can no longer be reused by a non-Flutter consumer (CLI tool,
  isolate worker, server-side composer)

**Solution**: Keep `domain/` 100% framework-free. Map domain values to UI
artifacts via an **extension defined in `presentation/`**, never on the
entity itself.

| Layer | Allowed imports on entities/enums | Forbidden |
|-------|------------------------------------|-----------|
| `domain/entities/` | `dart:core`, other `domain/` files | `package:flutter/*`, `dart:ui`, `package:image/*`, any plugin |
| `presentation/widgets/` (UI helpers) | Flutter, `domain/` entities | — |

**Wrong**:
```dart
// lib/features/grid/domain/entities/grid_type.dart
import 'package:flutter/material.dart';  // ← UI leaks into domain

enum GridType { x1_2, x2_1, /* ... */ }

extension GridTypeInfo on GridType {
  int get rows => switch (this) { GridType.x1_2 => 1, /* ... */ };
  int get cols => switch (this) { GridType.x1_2 => 2, /* ... */ };
  IconData get icon => switch (this) {                  // ← Flutter type in domain
    GridType.x1_2 => Icons.view_agenda_outlined,
    /* ... */
  };
}
```

**Correct**:
```dart
// lib/features/<f>/domain/entities/grid_type.dart  — pure Dart
enum GridType { x1_2, x2_1, /* ... */ }

extension GridTypeInfo on GridType {
  int get rows => switch (this) { GridType.x1_2 => 1, /* ... */ };
  int get cols => switch (this) { GridType.x1_2 => 2, /* ... */ };
  String get displayLabel => '$rows × $cols';
}

// lib/features/<f>/presentation/widgets/<entity>_icons.dart
// UI mapping lives in presentation, not on the enum
import 'package:flutter/material.dart';
import '../../domain/entities/grid_type.dart';

extension GridTypeIcon on GridType {
  IconData get icon => switch (this) {
    GridType.x1_2 => Icons.view_agenda_outlined,
    /* ... */
  };
}
```

**Validation**: For any `domain/entities/` (or `domain/usecases/`) file,

1. `grep -rn "package:flutter\|dart:ui\|package:image" lib/features/<f>/domain/`
   returns no hits.
2. The file compiles and tests run under a non-Flutter context (only
   `dart:core` plus other `domain/` imports resolved).

---

## Naming Conventions

### Files

| Type | Convention | Example |
|------|------------|---------|
| Screens | `*_screen.dart` | `login_screen.dart` |
| Widgets | `*_widget.dart` or descriptive name | `user_avatar.dart` |
| Providers | `*_provider.dart` | `auth_provider.dart` |
| State classes | `*_state.dart` | `auth_state.dart` |
| Entities | `*.dart` (singular noun) | `user.dart` |
| Models (DTOs) | `*_model.dart` | `user_model.dart` |
| Repositories | `*_repository.dart` (interface), `*_repository_impl.dart` (impl) | `auth_repository.dart` |
| Data sources | `*_ds.dart` or `*_datasource.dart` | `auth_local_ds.dart` |
| Use cases | `*_usecase.dart` | `login_usecase.dart` |

### Dart Naming (per official style)

- **Classes**: `UpperCamelCase` → `UserRepository`, `LoginScreen`
- **Variables/Functions**: `lowerCamelCase` → `currentUser`, `fetchUserData()`
- **Constants**: `lowerCamelCase` → `maxRetryCount`, `defaultTimeout`
- **Private members**: Prefix with `_` → `_userRepository`, `_handleLogin()`

---

## Examples

### Adding a New Feature

1. Create feature directory: `lib/features/settings/`
2. Create layer directories: `data/`, `domain/`, `presentation/`
3. Start from domain layer (entities, repository interfaces)
4. Implement data layer (models, data sources, repository impl)
5. Build presentation layer (providers, screens, widgets)

### Shared Widgets Location

- **Feature-specific** → `lib/features/<feature>/presentation/widgets/`
- **Shared across features** → `lib/core/widgets/`
