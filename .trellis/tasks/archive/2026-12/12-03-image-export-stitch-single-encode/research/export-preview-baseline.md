# Export preview benchmark

## Method

Recorded on macOS 15.7.4 arm64, Flutter 3.38.9 and Dart 3.10.8, in a native headless `flutter test` run. The pre-change application was at `1835d55`. The only new executable file at baseline was the benchmark itself. Each row records one run, which includes isolate creation and the 300 ms debounce, and ends when the production `PreviewController` emits `PreviewReady`. It excludes image display decoding, file writes, fixture preparation and peak memory. Numbers are for a same-host comparison, not a mobile or Web performance target.

The benchmark cropped 20 slightly offset 1920×1080 JPEGs (quality 90) from the long-stitch screenshot and used a 2102×1658 JPEG (quality 90) derived from the grid screenshot for a centered 3×3 grid. The fixture data is local. It can be supplied by environment variables without adding binaries to the repository. SHA-256 values for the original PNGs are `6bd2ff1cf2b05cd1ea815b5f99fa3fbf047b74d387c032e3aff8438fa91d1f8a` (stitch) and `d3a2e59d674d18375439f2ad67f7cd01321120bbaaac058707051de1638bfa70` (grid).

```sh
PICRAFT_STITCH_BENCH_FIXTURE="docs/screenshots/桌面端_2_长图拼接_示例1.png" \
PICRAFT_GRID_BENCH_FIXTURE="docs/screenshots/桌面端_3_宫格切图_九宫格.png" \
fvm flutter test --no-pub --run-skipped --tags benchmark --reporter expanded \
  "test/benchmarks/export_preview_benchmark_test.dart"
```

## Before

The setting change keeps the preview controller and editor inputs alive. PNG changes watermark visibility, and JPG changes quality from 85 to 65.

| Source | Format | Starting watermark | First preview (ms) | Setting change (ms) | First output bytes | Updated output bytes |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| Stitch | PNG | Off | 13,355 | 10,938 | 25,030,434 | 25,032,615 |
| Stitch | PNG | On | 18,261 | 5,561 | 25,032,615 | 25,030,434 |
| Stitch | JPG | Off | 14,239 | 6,302 | 14,404,397 | 3,159,395 |
| Stitch | JPG | On | 19,841 | 11,926 | 14,408,000 | 3,159,924 |
| Grid | PNG | Off | 1,048 | 1,038 | 1,821,738 | 1,835,065 |
| Grid | PNG | On | 1,433 | 649 | 1,835,065 | 1,821,738 |
| Grid | JPG | Off | 1,257 | 786 | 1,309,874 | 257,089 |
| Grid | JPG | On | 1,697 | 1,259 | 1,332,409 | 261,016 |

## After the stitch change

The same fixture hashes and command were used. The grid columns are a repeat measurement of the existing grid raster route, which migrates in the next child task.

| Source | Format | Starting watermark | First preview (ms) | Setting change (ms) |
| --- | --- | --- | ---: | ---: |
| Stitch | PNG | Off | 7,986 | 7,908 |
| Stitch | PNG | On | 7,914 | 7,872 |
| Stitch | JPG | Off | 8,854 | 8,550 |
| Stitch | JPG | On | 8,923 | 8,582 |
| Grid | PNG | Off | 985 | 978 |
| Grid | PNG | On | 1,328 | 628 |
| Grid | JPG | Off | 1,163 | 768 |
| Grid | JPG | On | 1,533 | 1,119 |

First stitch previews improved by 38–57% in this run. All 16 output byte lengths matched between runs. File length alone cannot establish output parity, so the functional tests compare decoded pixels and the bytes passed to persistence.

Turning off the PNG watermark was 2,311 ms slower. Changing JPG quality with the watermark off was 2,248 ms slower. The previous controller reused an unwatermarked intermediate PNG when the editor input did not change. The new controller recomposes from the inputs for a new export setting after a result-cache miss. The other two setting changes were faster. Use these measurements as the starting point for the verification child’s warm-preview and memory work. Any reusable unwatermarked raster needs a measured byte budget and the export-page lifecycle. A 1920×21600 RGBA raster alone is about 158 MiB.
