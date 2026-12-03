# Grid export preview benchmark

Paired headless Flutter VM runs on macOS 15.7.4 arm64, each with one measurement per configuration. The before run used `0784c2e` before the grid changes; the after run used the grid migration on that same revision. Both ran the production preview harness and stopped at `PreviewReady`, including the 300 ms debounce and isolate setup. Neither run measures display decoding, writes, ZIP generation, peak memory, or browser response.

The local PNG fixture's SHA-256 is `d3a2e59d674d18375439f2ad67f7cd01321120bbaaac058707051de1638bfa70`. The harness makes a 2102×1658 JPG at quality 90 and uses the default centered 3×3 layout. Set the fixture path explicitly; the harness otherwise uses a repository icon. Compare the same settings before and after:

```sh
PICRAFT_GRID_BENCH_FIXTURE="docs/screenshots/桌面端_3_宫格切图_九宫格.png" \
fvm flutter test --no-pub --run-skipped --tags benchmark --plain-name grid \
  --reporter expanded "test/benchmarks/export_preview_benchmark_test.dart"
```

| Format | Starting watermark | First preview before (ms) | First preview after (ms) | Setting change before (ms) | Setting change after (ms) |
| --- | --- | ---: | ---: | ---: | ---: |
| PNG | Off | 1,186 | 738 | 1,021 | 756 |
| PNG | On | 1,323 | 735 | 628 | 793 |
| JPG | Off | 1,195 | 935 | 788 | 928 |
| JPG | On | 1,534 | 912 | 1,149 | 868 |

First preview ran 22–44% faster across the paired settings. PNG toggles the watermark; JPG changes quality from 85 to 65. Two setting changes were slower: disabling the PNG watermark (+165 ms) and adjusting unwatermarked JPG quality (+140 ms). With a final result cache miss, the optimized route prepares the source again; the old route could reuse intermediate PNG cells. These single samples do not establish a reproducible warm-preview regression. The follow-up task should repeat both cases and record variability and memory before deciding whether to retain a raster.

All eight total output byte lengths matched. Tests separately verify final bytes and pixels, including desktop save paths and Chrome ZIP content; these timings alone establish neither output parity nor mobile/Web performance.
