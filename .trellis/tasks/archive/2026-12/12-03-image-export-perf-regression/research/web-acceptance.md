# Chrome export acceptance

See [Chrome release acceptance](web-release-acceptance.md) for the release builds, format switching and separate process RSS sampling. The comparisons in this document use DDC debug builds.

The opt-in benchmark at `test/benchmarks/export_acceptance_benchmark_test.dart` exercises the production preview and save controllers and the production renderers on both Flutter VM and Chrome. On the VM, the desktop batch adapter uses a fixed directory in place of the picker, and the single-image adapter writes directly to that directory. Both paths perform actual flushed writes with the production file writer. Chrome uses the production ZIP composer and Blob download datasource; the test observes exactly one programmatic download click, then prevents the browser from writing a download. ZIP time and Blob dispatch time are measured separately.

`cold_ready` ends at `PreviewReady` and includes the 300 ms debounce. `first_image_frame` measures the Flutter codec's first decoded frame from the first output, with fixture preparation, widget paint and compositor excluded. `setting_ready` measures disabling the PNG watermark or changing unwatermarked JPG quality from its default of 100 to 65. `save_hit` keeps the preview cache; `save_miss` uses a fresh provider scope with no preview while the preceding preview scope still exists. Each save checks the output count, and cache hit/miss agree in payload length. See `test/features/export/presentation/providers/grid_export_web_test.dart` for independent ZIP entry content and order assertions. Multi-frame GIF/APNG, native picker UI, mobile gallery and browser download completion are outside this benchmark.

Chrome's Long Task API reports main-thread tasks at least 50 ms long. The separate maximum gap in a 25 ms timer provides a coarse event-loop check. Heap is the largest sampled Chromium `performance.memory.usedJSHeapSize` within a stage. It excludes WebAssembly/GPU/native allocations and cannot observe transients inside a blocked task; GC and preceding cases affect the samples. Native RSS includes all isolates in the test process. Its process high-water is cumulative, so use a fresh process per case for strict comparisons.

## Paired Chrome debug run

macOS 15.7.4 arm64, Flutter 3.38.9, headless Chrome 158.0.8127.108, DDC debug. One run per case in each revision, `395bab6` first; both revisions passed four cases. The grid input scales to 1051×829, and the stitch uses two distinct 640×360 crops. Every input is re-encoded to JPG quality 90 during setup, outside the measured spans. The original screenshots have these SHA-256 digests:

- Stitch: `6bd2ff1cf2b05cd1ea815b5f99fa3fbf047b74d387c032e3aff8438fa91d1f8a`
- Grid: `d3a2e59d674d18375439f2ad67f7cd01321120bbaaac058707051de1638bfa70`

Each pair is `1835d55` (before the single-encode work) → `395bab6` (after). Long task durations are individual browser tasks intersecting the named span.

| Case | First Ready (s) | First codec frame (ms) | Settings Ready (s) | Save hit (ms) | Save miss (s) |
| --- | ---: | ---: | ---: | ---: | ---: |
| Stitch / PNG with watermark | 9.012 → 3.551 | 7.6 → 7.0 | 3.086 → 3.375 | 2.8 → 2.9 | 8.762 → 3.173 |
| Stitch / JPG | 4.722 → 1.963 | 3.7 → 3.9 | 1.701 → 1.994 | 1.2 → 1.1 | 4.667 → 1.724 |
| Grid / PNG with watermark | 9.191 → 4.272 | 1.1 → 1.2 | 2.981 → 4.039 | 459.7 → 496.7 | 9.280 → 4.108 |
| Grid / JPG | 5.775 → 3.158 | 1.0 → 1.0 | 2.160 → 3.030 | 424.3 → 411.7 | 5.831 → 3.168 |

| Case | Longest cold task (s) | Longest settings task (s) | Longest save miss task (s) | ZIP hit / miss (ms) | Blob dispatch hit / miss (ms) | Payload (bytes, same both revisions) |
| --- | ---: | ---: | ---: | --- | --- | ---: |
| Stitch / PNG with watermark | 8.706 → 3.247 | 2.780 → 3.069 | 8.763 → 3.174 | — | 1.3 → 1.3 / 0.6 → 0.4 | 473551 |
| Stitch / JPG | 4.417 → 1.661 | 1.395 → 1.693 | 4.667 → 1.725 | — | 0.5 → 0.4 / 0.5 → 0.5 | 265569 |
| Grid / PNG with watermark | 8.886 → 3.967 | 2.678 → 3.737 | 9.281 → 4.109 | 457.8 → 494.6 / 454.3 → 464.0 | 0.7 → 0.6 / 0.4 → 0.4 | 613452 |
| Grid / JPG | 5.471 → 2.853 | 1.854 → 2.726 | 5.831 → 3.168 | 423.0 → 410.0 / 399.1 → 403.9 | 0.4 → 0.6 / 0.4 → 0.5 | 462499 |

First Ready improved by 45–61%, and all four save misses improved. Settings changes took longer in all four samples, including roughly 1.06 s more for disabling the grid PNG watermark. The browser still spends seconds in individual tasks. The 25 ms timer's largest gap within each processing span closely matches its longest task. On grid cache hits the ZIP composer accounts for nearly the entire 0.41–0.50 s save; the Blob call typically takes less than 1 ms. Identical payload byte counts only establish equal sizes; they do not establish identical bytes between revisions.

Chromium's sampled JS heap readings do not establish a peak-memory comparison; for example, the grid PNG settings sample was 177 MB before and 442 MB after, whereas the stitch JPG settings sample was 290 MB before and 288 MB after. Re-test in fresh browser processes and collect a memory trace to diagnose any production memory regression. A separate, unpaired `395bab6` probe with five 1920×1080 inputs and a watermarked PNG took 60.774 s to `PreviewReady` (60.470 s longest task, 70.1 ms first codec frame, 3.3 ms cache-hit save). This and the paired run describe Chrome debug performance only; neither covers release builds, actual paint, other browsers or mobile devices.

## Repeat the run

Run on the same machine, without other builds or benchmarks, in each copied revision. The two revisions had identical `pubspec.yaml` and `pubspec.lock`; the following preparation reuses already resolved SDK/cache data. Without fixture defines the harness uses a deterministic synthetic raster for smoke tests. For real inputs, copy screenshots to the temporary revisions under `test/benchmarks/fixtures/`. The Flutter Chrome test server serves `test/` at its HTTP root, so no separate server or fixture committed to Git is required.

```sh
bench_root=$(mktemp -d)
for rev in 1835d55 395bab6; do
  dest="$bench_root/$rev"
  mkdir -p "$dest"
  git archive "$rev" | tar -xf - -C "$dest"
  mkdir -p "$dest/.dart_tool" "$dest/test/benchmarks/fixtures" "$dest/test/benchmarks/support"
  cp .dart_tool/package_config.json .dart_tool/package_graph.json "$dest/.dart_tool/"
  cp "docs/screenshots/桌面端_2_长图拼接_示例1.png" "$dest/test/benchmarks/fixtures/accept-stitch.png"
  cp "docs/screenshots/桌面端_3_宫格切图_九宫格.png" "$dest/test/benchmarks/fixtures/accept-grid.png"
  cp test/benchmarks/export_acceptance_benchmark_test.dart "$dest/test/benchmarks/"
  cp test/benchmarks/support/export_acceptance_{io,web}.dart "$dest/test/benchmarks/support/"
done
python3 - "$bench_root/1835d55/test/benchmarks/export_acceptance_benchmark_test.dart" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text()
modern_bindings = (
    '/export_renderers.dart',
    'renderStitch: ref.read(renderStitchExportProvider)',
    'renderGrid: ref.read(gridExportRendererProvider)',
)
assert all(source.count(binding) == 1 for binding in modern_bindings)
path.write_text(''.join(line for line in source.splitlines(keepends=True)
                        if not any(binding in line for binding in modern_bindings)))
PY
for rev in 395bab6 1835d55; do
  (
    set -o pipefail
    cd "$bench_root/$rev"
    fvm flutter test --no-pub --platform chrome --run-skipped --tags benchmark \
      --name '^(grid|stitch) (png watermark=true|jpg watermark=false)$' \
      --reporter expanded \
      --dart-define=PICRAFT_STITCH_ACCEPTANCE_FIXTURE=benchmarks/fixtures/accept-stitch.png \
      --dart-define=PICRAFT_STITCH_BENCH_COUNT=2 \
      --dart-define=PICRAFT_STITCH_BENCH_WIDTH=640 \
      --dart-define=PICRAFT_STITCH_BENCH_HEIGHT=360 \
      --dart-define=PICRAFT_GRID_ACCEPTANCE_FIXTURE=benchmarks/fixtures/accept-grid.png \
      --dart-define=PICRAFT_GRID_BENCH_MAX_WIDTH=1051 \
      test/benchmarks/export_acceptance_benchmark_test.dart | tee "$bench_root/$rev-chrome-small.log"
  )
done
```

The three removed lines only bridge the pre-migration repository constructor; each revision still uses its own production pipeline. Omit `--platform chrome` to collect VM RSS and file-write durations. Omit the `--name` filter to run all eight combinations. By default the stitch dimensions are 20 × 1920×1080, and the grid uses the original asset width.

## Final source check

Repeat the same four cases with the opaque-pixel fast paths and the Web grid scheduling change together. This run passed all four cases with equal payload lengths. Times are seconds: original `1835d55` → final source.

| Case | First Ready | Settings Ready | Save miss | Longest cold task | Longest settings task |
| --- | ---: | ---: | ---: | ---: | ---: |
| Stitch / PNG with watermark | 9.012 → 3.473 | 3.086 → 3.243 | 8.762 → 2.914 | 8.706 → 3.168 | 2.780 → 2.937 |
| Stitch / JPG | 4.722 → 1.802 | 1.700 → 1.812 | 4.667 → 1.468 | 4.417 → 1.500 | 1.395 → 1.507 |
| Grid / PNG with watermark | 9.191 → 3.943 | 2.981 → 3.898 | 9.280 → 4.181 | 8.886 → 1.477 | 2.678 → 1.472 |
| Grid / JPG | 5.775 → 3.523 | 2.160 → 3.182 | 5.831 → 3.439 | 5.471 → 1.720 | 1.854 → 1.546 |

The final grid still takes about one extra second to finish changing the measured settings in DDC, but its longest settings task is shorter. Gap attribution to base preparation is an inference from the isolated split, not a separate base-decode trace. The measurements cover PNG watermark and JPG quality; PNG↔JPG switch timing, production Web builds and peak Web memory remain unverified.

## Grid scheduling probe

The isolated probe starts from `395bab6` and changes only `lib/app/grid_export_renderer.dart`. Chrome preview and cold save use the same local session. It schedules a zero-duration timer after preparing the base image and after encoding each cell. Awaiting a timer gives the browser an event-loop turn; following a chain of completed futures alone can keep the queue of microtasks busy. The probe retains the same base image, settings, cell order and final encoding. Native preview and save still use their original isolates.

Preparation, each individual cell and ZIP compression are still synchronous work. The timer after the last cell keeps ZIP creation from sharing its task with that encode. A cached grid save skips rendering and still does the same synchronous ZIP compression. A stitch has one output and does not pass through the cell loop; this probe does not address its composition, watermark or final encode.

Prepare a copy of `$bench_root/395bab6` at `$bench_root/395bab6-grid-yield`, with the scheduling change above. Run the two grid cases in both copies, without a concurrent build or benchmark:

```sh
for variant in 395bab6 395bab6-grid-yield; do
  (
    set -o pipefail
    cd "$bench_root/$variant"
    fvm flutter test --no-pub --platform chrome --run-skipped --tags benchmark \
      --name '^grid (png watermark=true|jpg watermark=false)$' --reporter expanded \
      --dart-define=PICRAFT_GRID_ACCEPTANCE_FIXTURE=benchmarks/fixtures/accept-grid.png \
      --dart-define=PICRAFT_GRID_BENCH_MAX_WIDTH=1051 \
      test/benchmarks/export_acceptance_benchmark_test.dart | tee "$bench_root/$variant-chrome-grid.log"
  )
done
```

Both grid-only runs passed two cases on the same Chrome DDC debug setup, with the control first. Each pair is `395bab6` → grid yield.

| Case / stage | Total (s) | Longest task (s) | Maximum timer gap (s) |
| --- | ---: | ---: | ---: |
| PNG with watermark / first Ready | 4.032 → 4.075 | 3.728 → 1.417 | 3.732 → 1.916 |
| PNG with watermark / settings Ready | 3.835 → 3.888 | 3.529 → 1.450 | 3.529 → 1.739 |
| PNG with watermark / save miss | 3.953 → 4.051 | 3.954 → 1.421 | 3.953 → 1.421 |
| JPG / first Ready | 3.131 → 3.118 | 2.825 → 1.436 | 2.826 → 1.588 |
| JPG / settings Ready | 3.008 → 3.035 | 2.705 → 1.447 | 2.706 → 1.587 |
| JPG / save miss | 3.175 → 3.196 | 3.175 → 1.406 | 3.175 → 1.406 |

The three processing stages changed from one contiguous long task apiece to ten tasks on preview/settings and eleven on cache-miss save, including ZIP. The longest measured task dropped by 47–64% with total duration changing by −13 to +98 ms. Both revisions returned nine cells, with the same ZIP payload sizes (613452 bytes PNG, 462499 bytes JPG). Cached ZIP time stayed at 0.41–0.47 s and Blob dispatch stayed below 1 ms. Codec first-frame time was 1.4–3.4 ms in the probe; painting is still outside the measurement.

The remaining approximately 1.4 s task is consistent with base preparation, which runs before the first timer and does not depend on output format or watermark. The benchmark does not attribute individual browser tasks to named renderer stages. The JPG cache-miss JS heap sample rose from 286 to 402 MB; the yield gives the sampler opportunities that the control's contiguous task does not. This does not establish a peak-memory or release-build result. The probe provides evidence for shorter browser stalls, with no evidence that it resolves the settings throughput regression against `1835d55`.
