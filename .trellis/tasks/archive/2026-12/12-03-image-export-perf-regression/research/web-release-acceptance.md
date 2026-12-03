# Chrome release export acceptance

This comparison uses the same Dart-to-JavaScript release build settings for `1835d55` and `7a2ef4a`, Flutter 3.38.9, Chrome 158.0.8127.108 headless on macOS 15.7.4 arm64, and locally bundled CanvasKit. It is separate from the [Chrome DDC debug measurements](web-acceptance.md). The standalone probe uses the production preview controller, raster pipeline and save controller. It calls the production ZIP composer and Blob download datasource, counts the download click, and suppresses the actual file download. The empty Flutter host lets `instantiateImageCodec` render the first output to a decoded frame; this excludes UI painting and screen presentation.

The [release entrypoint](../../../../../../test/benchmarks/export_web_release_probe.dart) reuses the existing Web timing adapter. The [Node runner](../../../../../../test/benchmarks/support/run_web_release_probe.mjs) uses a new Chrome process and profile for each scenario. The screenshots are the same fixtures and hashes as in the debug document. The full grid uses the original 2102×1658 image; the short grid scales it to 1051×829. Short stitch uses two 640×360 crops. Each case prepares its source JPEGs at quality 90 before the measured phases and waits for a distinct event-loop turn, so fixture work is excluded from the first Ready time and the longest-task measurement. The probe validates file count, image signatures and total preview bytes, verifies each settings phase produces a new cache key and fresh bytes, and compares the payload length of cache-hit and cache-miss saves from identical initial settings.

PNG cases start with the watermark enabled and JPEG quality 85 retained in controller state. After the cold preview and cache-hit save, they turn the PNG watermark off, switch PNG→JPG at quality 85, change quality to 65, and switch JPG→PNG. JPG cases start without a watermark at quality 85, change JPG quality to 65, switch JPG→PNG, enable the watermark, and switch PNG→JPG at quality 65. An independent provider container, with no preview rendered, recreates the initial case for the cache miss. The warm stages include Flutter's 300 ms debounce. `first_image_frame` times decoding only the first output. Long Task API reports tasks of at least 50 ms; 0 means that no task exceeded the API's threshold, and the 25 ms timer gap is an additional scheduling measure.

### Results: `1835d55` → `7a2ef4a`

All 18 independent browser runs passed. Both PNG grid sizes use three runs per revision, with version order reversed for the middle pair; the other scenarios use one run per revision. Repeated figures below are medians. Durations are in milliseconds (except where marked otherwise).

| Case | First Ready | First codec frame | Save hit | Save miss | ZIP hit / miss | Payload (bytes, equal both revisions) |
| --- | ---: | ---: | ---: | ---: | --- | ---: |
| Full grid, PNG | 3840 → 1608 | 3.8 → 3.4 | 112 → 117 | 3431 → 1227 | 110 → 116 / 97 → 96 | 1871140 |
| Short grid, PNG | 1208 → 711 | 1.8 → 1.9 | 41 → 43 | 828 → 348 | 39 → 41 / 28 → 28 | 613452 |
| Full grid, JPG | 2489 → 1306 | 2.3 → 2.6 | 27 → 32 | 2105 → 954 | 26 → 30 / 24 → 26 | 348841 |
| Short stitch, PNG | 1139 → 584 | 5.2 → 6.4 | 1.4 → 2.0 | 765 → 237 | — | 473551 |
| Short stitch, JPG | 794 → 469 | 3.3 → 2.4 | 2.2 → 1.2 | 417 → 124 | — | 99177 |

Blob dispatch was 0.3–1.6 ms, including browser click interception. For the repeated full-grid PNG case the first Ready range was 3816–3957 → 1570–1814 ms and the save-miss range was 3397–3970 → 1211–1236 ms. Output sizes were equal across versions at every measured phase; the benchmark's checks do not establish cross-version byte equality.

The settings table gives total Ready time followed by the longest task in the same stage, both in milliseconds. The watermark column denotes disabling the initial PNG watermark or enabling it after switching from JPG to PNG in the JPG case.

| Case | Change watermark (total / task) | Change JPG quality (total / task) | PNG→JPG (total / task) | JPG→PNG (total / task) |
| --- | --- | --- | --- | --- |
| Full grid, PNG | 1460 → 1534 / 1153 → 542 | 1269 → 1280 / 963 → 476 | 1289 → 1376 / 982 → 534 | 1489 → 1444 / 1183 → 461 |
| Short grid, PNG | 589 → 632 / 284 → 129 | 561 → 611 / 255 → 133 | 577 → 630 / 271 → 137 | 584 → 628 / 278 → 128 |
| Full grid, JPG | 2726 → 1473 / 2420 → 457 | 1263 → 1280 / 957 → 534 | 2404 → 1301 / 2098 → 464 | 1473 → 1559 / 1167 → 537 |
| Short stitch, PNG | 595 → 525 / 289 → 222 | 509 → 443 / 203 → 140 | 504 → 451 / 197 → 145 | 581 → 532 / 275 → 226 |
| Short stitch, JPG | 869 → 554 / 563 → 247 | 503 → 443 / 197 → 136 | 747 → 443 / 446 → 137 | 597 → 543 / 291 → 236 |

The full-grid PNG watermark-off and PNG→JPG phases retain a warm throughput regression in release: their observed ranges are 1457–1482 → 1524–1559 ms and 1282–1318 → 1339–1979 ms. The latter includes one slow trial with a 534 ms longest task; the two other current trials were 1339 and 1376 ms. The full-grid JPG quality change and JPG→PNG settings phases from the repeated PNG case overlap baseline ranges. All four short-grid PNG settings were 43–53 ms slower by median, with no overlap in the three-sample ranges. In both revisions the 300 ms debounce is part of each figure. These results establish a warm regression for some settings rather than a uniform overall slowdown. Code inspection shows that the old warm preview kept intermediate grid PNGs, whereas a new cache key now runs base decode/crop and cell encoding again. Decode/crop, cell encoding, scheduling and GC were not isolated in this release comparison.

| Case | Longest first Ready task | Max timer gap to Ready | Longest save-miss task | Max timer gap during save miss |
| --- | ---: | ---: | ---: | ---: |
| Full grid, PNG | 3533 → 544 | 3534 → 677 | 3432 → 450 | 3431 → 450 |
| Short grid, PNG | 903 → 167 | 904 → 230 | 829 → 121 | 828 → 121 |
| Full grid, JPG | 2183 → 549 | 2184 → 601 | 2106 → 449 | 2105 → 449 |
| Short stitch, PNG | 833 → 278 | 834 → 278 | 766 → 238 | 766 → 237 |
| Short stitch, JPG | 488 → 163 | 489 → 163 | 417 → 125 | 417 → 124 |

In the full-grid PNG case, the single longest cache-hit save task remains the ZIP task (112 → 117 ms). The old browser pipeline spends seconds without yielding; the new browser pipeline still has individual tasks around 0.5 seconds on the full grid. A reduction in longest task does not necessarily reduce the sum of the work or how long the user waits for Ready. Results cover desktop Chrome headless; Safari, mobile browsers, actual UI painting, download completion and release Web stitching at 20×1080p were not included in this run.

### Memory interpretation

A Node process outside Chrome uses macOS `ps` to sample the sum of RSS of the dedicated browser process and all its descendants. The runner records Chrome's CDP process list for auditing and reports the post-fixture sample maximum, whole-run sample maximum, interval/gap, and stage sample counts. RSS is in KiB in logs and MiB in the tables. It includes resident browser, renderer and GPU process memory, counts shared pages once per process, and can miss transients between samples. This is an observed process RSS high-water, not an exact app-private peak. An in-page `performance.memory` sample is JS heap only and becomes less comparable when browser work is split across tasks; it is not used as process memory evidence.

| Case | Post-fixture Chrome RSS sample maxima (MiB) |
| --- | ---: |
| Full grid, PNG | 1065, 1205, 1149 → 1364, 1369, 1361 |
| Short grid, PNG | 1033, 1040, 1034 → 1108, 1011, 1120 |
| Full grid, JPG | 1176 → 1368 |
| Short stitch, PNG | 992 → 994 |
| Short stitch, JPG | 1020 → 1024 |

The repeatable full-grid PNG signal is a higher sampled RSS maximum during warm settings. The median rose from 1149 to 1364 MiB (+215 MiB, +19%). First Ready stage samples were 941, 1110, 1111 → 1093, 1092, 1090 MiB; all three current maxima occurred during PNG→JPG after disabling the watermark, and in two runs that high level persisted into later phases. The candidate also had a higher sample in the single full-grid JPG comparison. Short-grid RSS varies by run, and the short-stitch samples are close. Nominal sample interval was 100 ms; the maximum interval between observed samples ranged from 107 to 283 ms. Chrome's process RSS does not identify live raster buffers, garbage awaiting collection, engine memory, or shared pages. Treat the full-grid result as a browser memory increase requiring investigation, with stage attribution subject to CDP delivery timing and sampling granularity.

### Reproduce the builds and measurements

Run from the repository root under Bash. Install nothing if the configured Flutter cache, Chrome, and Node 22+ are already available. The revisions have the same `pubspec.yaml` and lockfile. The legacy constructor needs only the three-line entrypoint adjustment shown here. Each isolated revision still uses its own production rendering logic.

```bash
set -euo pipefail
probe_root=$(mktemp -d)
for rev in 1835d55 7a2ef4a; do
  dest="$probe_root/$rev"
  mkdir -p "$dest"
  git archive "$rev" | tar -xf - -C "$dest"
  mkdir -p "$dest/.dart_tool" "$dest/test/benchmarks/support"
  cp ".dart_tool/package_config.json" ".dart_tool/package_graph.json" "$dest/.dart_tool/"
  cp "test/benchmarks/export_web_release_probe.dart" "$dest/test/benchmarks/"
  cp "test/benchmarks/support/export_acceptance_web.dart" "$dest/test/benchmarks/support/"
  if [[ "$rev" == 1835d55 ]]; then
    python3 - "$dest/test/benchmarks/export_web_release_probe.dart" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
source = path.read_text()
bindings = ('/export_renderers.dart',
            'renderStitch: ref.read(renderStitchExportProvider)',
            'renderGrid: ref.read(gridExportRendererProvider)')
assert all(source.count(binding) == 1 for binding in bindings)
path.write_text(''.join(line for line in source.splitlines(keepends=True)
                        if not any(binding in line for binding in bindings)))
PY
  fi
  (
    cd "$dest"
    fvm flutter build web --release --no-pub --no-web-resources-cdn \
      --pwa-strategy=none --target "test/benchmarks/export_web_release_probe.dart"
  )
  fixtures="$dest/build/web/benchmarks/fixtures"
  mkdir -p "$fixtures"
  cp "docs/screenshots/桌面端_2_长图拼接_示例1.png" "$fixtures/accept-stitch.png"
  cp "docs/screenshots/桌面端_3_宫格切图_九宫格.png" "$fixtures/accept-grid.png"
done
run_case() {
  local rev="$1" kind="$2" size="$3" format="$4" iteration="$5"
  node "test/benchmarks/support/run_web_release_probe.mjs" \
    "$probe_root/$rev/build/web" "kind=$kind&size=$size&format=$format" \
    > "$probe_root/$rev-$kind-$size-$format-$iteration.log" 2>&1
}
for iteration in 1 2 3; do
  revisions=(1835d55 7a2ef4a)
  if [[ "$iteration" == 2 ]]; then revisions=(7a2ef4a 1835d55); fi
  for size in full short; do
    for rev in "${revisions[@]}"; do run_case "$rev" grid "$size" png "$iteration"; done
  done
done
for rev in 1835d55 7a2ef4a; do run_case "$rev" grid full jpg 1; done
for rev in 1835d55 7a2ef4a; do run_case "$rev" stitch short png 1; done
for rev in 1835d55 7a2ef4a; do run_case "$rev" stitch short jpg 1; done
```

The runner starts a local loopback server and uses `CHROME_EXECUTABLE` when provided. It works best when builds and benchmarks are run sequentially with no concurrent work. PNG/JPG input payloads and logs stay in the temporary directory. The runner removes each disposable Chrome profile after Chrome exits, outside the measured spans.

### Prepared grid reuse experiment

An isolated build of `7a2ef4a` retained one prepared source crop per mounted Web preview controller and kept the existing cell-by-cell scheduling. It reused that crop for different output formats, quality and watermark only when the source byte buffer and every crop/layout input matched. It retained no output canvases. The cache was capped at 16 MiB of pixel and palette buffers; animation, extra channels, cell replacements and larger crops followed the existing path. Source/layout edits, leaving grid mode, retry and disposal cleared the entry. Native rendering, the final-bytes cache and the uncached ZIP path were unchanged by the experiment. The experiment was built with the same command and entrypoint above; the original and candidate ran the same `kind=grid&size=full&format=png` scenario in fresh Chrome processes, reversing the run order of the middle pair.

All six full PNG runs passed. Each duration is median (minimum–maximum) in milliseconds across three runs per build. This is a new A/B on the current revision; its control should be used to estimate the experiment's effect.

| Stage | Total, `7a2ef4a` → reuse | Longest task, `7a2ef4a` → reuse |
| --- | ---: | ---: |
| First Ready | 1576.1 (1570.9–1581.2) → 1572.0 (1569.5–1577.4) | 532 (529–535) → 530 (525–536) |
| First codec frame | 3.7 (3.1–5.3) → 3.1 (3.0–3.9) | 0 → 0 |
| Save hit | 115.8 (115.3–121.1) → 117.5 (115.6–118.1) | 116 (115–121) → 117 (116–118) |
| Disable watermark | 1494.7 (1486.3–1495.7) → 984.4 (978.3–984.7) | 516 (515–520) → 120 (120–120) |
| PNG→JPG | 1358.3 (1353.4–1360.4) → 837.1 (828.5–838.5) | 530 (524–535) → 66 (62–67) |
| Set JPG quality to 65 | 1283.9 (1280.1–1287.6) → 828.0 (814.2–828.4) | 470 (461–472) → 59 (56–69) |
| JPG→PNG | 1439.7 (1433.1–1509.3) → 985.9 (981.4–990.9) | 463 (457–476) → 113 (112–113) |
| Save miss | 1234.6 (1209.2–1240.1) → 1214.4 (1205.7–1215.3) | 444 (443–445) → 450 (447–455) |

Warm settings took 454–521 ms less at the median (32–38% including debounce). The maximum gaps in the periodic timer for the four warm stages fell from 463–609 to 66–165 ms at the median. Cold Ready, cache-hit save and the cold ZIP path did not show a slowdown in this sample. All six runs passed the signature and count guards, and completed paths returned the same total preview sizes and 1871140-byte ZIPs. The probe does not compare the ZIP contents byte by byte.

| Sampled Chrome RSS (MiB) | `7a2ef4a` | Prepared crop |
| --- | ---: | ---: |
| First Ready stage | 1090, 1091, 1091 | 1087, 1088, 1092 |
| Disable watermark stage | 1227, 1226, 1225 | 1101, 1102, 1105 |
| PNG→JPG stage | 1361, 1361, 1359 | 1108, 1132, 1112 |
| Whole measured workflow | 1361, 1382, 1365 | 1217, 1172, 1223 |

Peak sampled RSS fell from 1365 to 1217 MiB at the median (−148 MiB, −11%); during PNG→JPG it fell by 249 MiB at the median. The candidate's highest sample moved to the uncached save stage in all three runs. This localizes the largest observed benefit to repeated preparation during preview, rather than first Ready or ZIP. It does not separate decoder allocations from cropping or GC, and `ps` sums all Chrome process RSS rather than app-private memory. Observed gaps between samples were at most 111 ms in these six runs. The original `1835d55` series sampled a median of 1149 MiB for the same scenario in a different batch. The separate comparisons cannot establish memory parity with that baseline.

The first full JPG candidate run hit a 1001 ms browser timer gap and took 8870 ms to finish PNG→JPG despite a 208 ms longest main-thread task. It then timed out after three minutes in `save_miss`, which uses the independent uncached path. The full JPG control completed. The incomplete pair is excluded from the table below and the anomaly's cause remains unproven.

One retry of `kind=grid&size=full&format=jpg` with the same build artifacts completed on both revisions, control first, each in a fresh Chrome profile. No comparable timer anomaly occurred. This table reports the single completed pair, in milliseconds (`7a2ef4a` → reuse):

| Stage | Total | Longest task | Maximum periodic timer gap |
| --- | ---: | ---: | ---: |
| First Ready | 1287.9 → 1311.1 | 526 → 550 | 577.9 → 601.3 |
| First codec frame | 2.0 → 2.4 | 0 → 0 | 2.0 → 2.6 |
| Save hit | 34.8 → 34.6 | 0 → 0 | 34.9 → 34.6 |
| Set JPG quality to 65 | 1271.4 → 776.2 | 521 → 65 | 566.0 → 109.9 |
| JPG→PNG | 1456.8 → 1033.6 | 456 → 118 | 456.5 → 125.1 |
| Enable watermark | 1427.9 → 1008.0 | 438 → 125 | 438.3 → 131.4 |
| PNG→JPG | 1264.5 → 835.2 | 454 → 71 | 454.2 → 77.4 |
| Save miss | 946.9 → 972.8 | 447 → 446 | 446.0 → 445.4 |

Both runs checked all nine output signatures, got matching preview lengths across revisions, and observed one 348841-byte ZIP per save. ZIP itself took 33.2 → 32.9 ms on a hit and 23.8 → 20.3 ms on a miss. The sampled Chrome process RSS maximum was 1374 → 1265 MiB, compared with 1100 → 1097 MiB in the first Ready stage and 1357 → 1166 MiB in the PNG→JPG stage. The maximum sampling gaps were 110 and 122 ms, respectively. The retry confirms the warm benefit is possible in a JPG-starting workflow but does not establish a repeatable distribution for JPG or explain the earlier timeout.

The repeated PNG results and the completed JPG retry support adopting the bounded preview crop. Both [Chrome functional tests](../../../../../../test/features/export/presentation/providers/grid_export_web_test.dart) passed. They compare all result cells with a fresh render after watermark, format and quality changes, a source or layout edit, controller disposal and remount, and cell replacement. The cold ZIP test compares entry order and content with the preview. Animation, extra channels and the size cap were checked in source; there is no separate browser memory measurement for those inputs. The first JPG timeout remains unexplained.

### Reproduce the prepared-crop comparison

Append this block to the Bash reproduction above. Run it from the repository root with the four `lib/` files containing the grid preview scope and its wiring. This builds the candidate from `7a2ef4a` plus those grid source changes, then compares full grids using separate Chrome processes.

```bash
candidate="$probe_root/prepared-grid"
mkdir -p "$candidate"
git archive 7a2ef4a | tar -xf - -C "$candidate"
for source_file in \
  "lib/app/grid_export_renderer.dart" \
  "lib/features/export/presentation/providers/export_renderers.dart" \
  "lib/features/export/presentation/providers/preview_controller.dart" \
  "lib/features/grid/data/renderers/grid_image_renderer.dart"; do
  cp "$source_file" "$candidate/$source_file"
done
mkdir -p "$candidate/.dart_tool" "$candidate/test/benchmarks/support"
cp ".dart_tool/package_config.json" ".dart_tool/package_graph.json" "$candidate/.dart_tool/"
cp "test/benchmarks/export_web_release_probe.dart" "$candidate/test/benchmarks/"
cp "test/benchmarks/support/export_acceptance_web.dart" "$candidate/test/benchmarks/support/"
(
  cd "$candidate"
  fvm flutter build web --release --no-pub --no-web-resources-cdn \
    --pwa-strategy=none --target "test/benchmarks/export_web_release_probe.dart"
)
mkdir -p "$candidate/build/web/benchmarks"
cp -R "$probe_root/7a2ef4a/build/web/benchmarks/fixtures" "$candidate/build/web/benchmarks/"
for iteration in 1 2 3; do
  revisions=(7a2ef4a prepared-grid)
  if [[ "$iteration" == 2 ]]; then revisions=(prepared-grid 7a2ef4a); fi
  for rev in "${revisions[@]}"; do run_case "$rev" grid full png "prepared-$iteration"; done
done
for rev in 7a2ef4a prepared-grid; do run_case "$rev" grid full jpg prepared-1; done
```

### Direct comparison with the original baseline

The `1835d55` and prepared-crop release builds were also run in the same batch. Both builds used the same fixture (the SHA-256 in [the debug record](web-acceptance.md)), host, Chrome binary, and probe behavior. Each of the three scenarios used three pairs of new browser processes, reversing build order for pair two. All 18 runs passed the stage, format and size checks, including all three JPG candidate runs; the earlier JPG timeout did not recur. This is the direct comparison for judging the current pipeline against the original baseline.

Times are medians in milliseconds. Settings times include debounce; RSS is in MiB, shown as median (range).

| Case | First Ready | Longest task before Ready | Save hit | Save miss | Sampled peak RSS |
| --- | ---: | ---: | ---: | ---: | ---: |
| Full grid, PNG | 3793 → 1569 | 3487 → 535 | 114.7 → 114.8 | 3390 → 1207 | 1209 (1198–1227) → 1223 (1220–1248) |
| Short grid, PNG | 1192 → 692 | 886 → 164 | 40.6 → 43.6 | 816 → 348 | 1045 (1043–1048) → 1039 (1038–1045) |
| Full grid, JPG | 2476 → 1308 | 2169 → 544 | 30.6 → 32.2 | 2101 → 992 | 1100 (1080–1153) → 1195 (1116–1247) |

| Case | Change watermark | Change JPG quality | PNG→JPG | JPG→PNG |
| --- | ---: | ---: | ---: | ---: |
| Full grid, PNG | 1443 → 970 | 1259 → 812 | 1275 → 828 | 1414 → 963 |
| Short grid, PNG | 581 → 507 | 560 → 502 | 564 → 506 | 576 → 512 |
| Full grid, JPG | 2651 → 1032 | 1290 → 759 | 2479 → 824 | 1460 → 1034 |

Settings medians fell 32–36% for full PNG, 10–13% for short PNG, and 29–67% for full JPG. All four short-grid settings ran without a task reaching the 50 ms reporting threshold in the candidate, versus baseline longest-task medians of 255–276 ms. The full PNG RSS median rose 14 MiB (1.2%) and the ranges overlapped; in both versions the largest stage samples were during uncached save. Short PNG fell 6 MiB. Full JPG still sampled 95 MiB (8.6%) higher at the median, in a different stage across the three candidate runs: PNG→JPG, JPG quality, and uncached save. The ranges overlap. These samples show a remaining full-JPG memory difference without identifying the responsible allocation. The test still excludes browser download completion, UI painting, and mobile browsers.

To repeat this batch, build `1835d55` and `prepared-grid` as above, then call `run_case` for `grid full png`, `grid short png` and `grid full jpg`. For each case run both versions in each of three iterations, using `1835d55` first for iterations 1 and 3 and `prepared-grid` first for iteration 2. Use distinct log labels such as `direct-1` to keep the earlier comparisons.

### Renderer memory diagnostic and row-copy experiment

A further batch compared the original baseline, the current Web preview crop path at `cf39d93`, and an isolated crop prototype. The prototype used `Image.fromResized` and `ImageDataUint8.data.setRange` to copy the base crop and cell rows for unpaletted RGB8/RGBA8. Other pixels used the existing crop. Each full-sized JPG and PNG case ran three times per build, with rotating build order; all 18 runs ran to completion and the output counts, signatures and payload sizes matched. The diagnostic sampled the same dedicated process tree every 100 ms and split `ps` RSS at each sample into browser, GPU, renderer and other roles by process arguments. The longest observed gap was 658 ms, so short peaks could still be missed.

Times are medians in milliseconds. RSS values are in MiB; each role column below is the median of that role's sum **at the total RSS peak sample** of each run.

| Start format | First Ready: original → current → row copy | Cold save: original → current → row copy | Total RSS: original → current → row copy | Renderer RSS: original → current → row copy |
| --- | ---: | ---: | ---: | ---: |
| JPG | 2487 → 1305 → 1122 | 2149 → 1053 → 956 | 1129 (994–1168) → 1104 (1063–1310) → 1266 (1183–1296) | 785 → 764 → 925 |
| PNG | 3851 → 1643 → 1399 | 3467 → 1215 → 1124 | 1134 (1116–1222) → 1169 (1111–1175) → 1251 (1233–1256) | 790 → 825 → 906 |

Although row copy sped up the crop and export, its total and renderer RSS samples at the peak rose in both workloads. The browser and GPU role medians were nearly constant. The prototype was not adopted. In the previously shipped pipeline, the original-versus-current full JPG median moved from +95 MiB in the preceding batch to −25 MiB here, with no stable peak stage. That is evidence of variation, not proof of memory parity. The process-role split narrows the prototype difference to the renderer, but cannot attribute it to live image buffers, heap reservation or collection. A more precise renderer memory profile is still needed to explain the observed JPG variation.

The [renderer physical footprint follow-up](web-renderer-memory.md) samples the current release build in six new full JPG pairs, isolates the largest stage difference, and records a separate garbage collection diagnostic.
