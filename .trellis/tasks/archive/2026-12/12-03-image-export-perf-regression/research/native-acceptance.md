# Native export performance verification

## Method

The comparison starts from `1835d55` (before either export migration) and `395bab6` (both migrations). Each runs the same production-controller benchmark copied from `test/benchmarks/export_preview_benchmark_test.dart`, with identical dependency locks and Flutter 3.38.9 / Dart 3.10.8. Extract the revisions with `git archive` into separate directories and install or copy their identical resolved dependencies. The harness uses the original images below, not the fallback icon.

| Source | Fixture identity | Workload |
| --- | --- | --- |
| Long stitch | SHA-256 `6bd2ff1cf2b05cd1ea815b5f99fa3fbf047b74d387c032e3aff8438fa91d1f8a` | 20 offset crops from the screenshot, each 1920×1080 JPEG at quality 90 |
| Grid | SHA-256 `d3a2e59d674d18375439f2ad67f7cd01321120bbaaac058707051de1638bfa70` | 2102×1658 JPEG at quality 90, default centered 3×3 layout |

```sh
PICRAFT_STITCH_BENCH_FIXTURE="/absolute/path/to/桌面端_2_长图拼接_示例1.png" \
PICRAFT_GRID_BENCH_FIXTURE="/absolute/path/to/桌面端_3_宫格切图_九宫格.png" \
/usr/bin/time -l fvm flutter test --no-pub --run-skipped --tags benchmark \
  --reporter expanded test/benchmarks/export_preview_benchmark_test.dart
```

Run sequentially on the same macOS arm64 host, alternating revision order across three pairs. Each trial loads a fresh container and measures first `PreviewReady`, then a new result after toggling the PNG watermark or changing JPG quality from 85 to 65. Both measurements include the 300 ms debounce; neither includes widget image decode/paint nor disk writes. `time -l` measures the Flutter test invocation and is not the isolated app's peak RSS. Test-process timings are useful for relative comparison; compare Profile and Chrome measurements separately.

## Three paired VM benchmark trials

Medians in milliseconds; parentheses give each three-run range.

| Case | First preview before | First preview after | First change | Setting refresh before | Setting refresh after | Setting change |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Stitch PNG, watermark off | 14,946 (14,758–16,600) | 8,863 (8,848–9,073) | -41% | 12,901 (12,043–12,933) | 9,060 (8,755–9,646) | -3,841 ms |
| Stitch PNG, watermark on | 20,408 (20,006–27,037) | 8,610 (8,287–8,745) | -58% | 6,406 (5,979–8,443) | 8,618 (8,270–8,960) | +2,212 ms |
| Stitch JPG, watermark off | 15,494 (15,492–19,430) | 9,491 (9,437–10,283) | -39% | 6,849 (6,711–7,245) | 9,056 (9,025–9,557) | +2,207 ms |
| Stitch JPG, watermark on | 21,636 (20,978–23,079) | 11,341 (9,624–16,348) | -48% | 13,592 (12,491–14,308) | 9,556 (9,059–16,280) | -4,036 ms |
| Grid PNG, watermark off | 1,001 (993–1,048) | 746 (710–793) | -25% | 1,005 (993–1,042) | 735 (729–817) | -270 ms |
| Grid PNG, watermark on | 1,366 (1,349–1,429) | 760 (743–763) | -44% | 622 (613–659) | 748 (726–753) | +126 ms |
| Grid JPG, watermark off | 1,204 (1,193–1,235) | 912 (899–935) | -24% | 794 (760–795) | 865 (850–889) | +71 ms |
| Grid JPG, watermark on | 1,612 (1,548–1,649) | 927 (916–958) | -42% | 1,114 (1,105–1,174) | 882 (866–897) | -232 ms |

All total output byte lengths matched across the trials. Byte length is only a check on this benchmark; output parity is covered by functional assertions. The largest RSS reported by `time -l` for the test invocation was 1,138 (1,102–1,186) MiB before versus 825 (782–899) MiB after (median and range).

The warm stitch regressions reproduce: disabling an enabled PNG watermark adds 2,212 ms at the median, and changing JPG quality with the watermark disabled adds 2,207 ms. The old preview reused an already stitched PNG on a settings-only change; the migrated route rebuilds the canvas from the imports whenever it misses the final-byte cache. The corresponding grid settings are 126 ms and 71 ms slower at the median. A reusable 1920×21600 RGBA8 canvas alone costs roughly 158 MiB, so first evaluate a CPU reduction without retaining a new full-size cache.

## Opaque pixel fast paths

Stitch composition can copy non-palette RGB8 layers directly into its RGBA8 canvas. For final JPG, opaque RGB8 and RGBA8 canvases can skip white compositing, provided there is no palette, EXIF, ICC profile, or animation. Translucent and other inputs keep the original fallback. The regression test compares the stitch pixels and final JPG bytes with the previous blending path, including a translucent last pixel and EXIF metadata.

With the same fixtures and VM command, add `--name '^stitch (png watermark=true|jpg watermark=false)$'` to isolate the two regressions. One prototype run returned these times (ms):

| Case | First Ready: baseline → migrated → fast path | Setting Ready: baseline → migrated → fast path |
| --- | ---: | ---: |
| Stitch PNG, disable watermark | 20,408 → 8,610 → 5,706 | 6,406 → 8,618 → 5,431 |
| Stitch JPG, decrease quality | 15,494 → 9,491 → 4,732 | 6,849 → 9,056 → 4,305 |

The baseline and migrated values are the three-run medians above; the fast path values are from one run. Output byte lengths remained equal. No full-size canvas cache was added.

## macOS Profile probe

Use the same real fixtures in an isolated checkout for baseline and candidate. The Profile target mounts the production `PreviewCard` with a fresh Riverpod container per case. `ready_ms` includes debounce; `first_decoded_frame_ms` ends after a Flutter frame contains the decoded first thumbnail. This is an engine-side observation, not a physical monitor or GPU timing. The reported `peak_rss` is the cumulative high-water of each real app process, not a memory measurement isolated to a single case or Dart heap.

Copy `test/benchmarks/export_profile_probe.dart` to each temporary checkout, plus the two source fixtures as bundled assets. Do not add the fixture files to this repository. Prepare offline dependencies and the standard macOS toolchain, then run the following in each checkout without another load test:

```sh
cp "$stitch_fixture" "assets/icon/picraft-profile-stitch.png"
cp "$grid_fixture" "assets/icon/picraft-profile-grid.png"
fvm flutter build macos --profile --no-pub -t "test/benchmarks/export_profile_probe.dart"
"./build/macos/Build/Products/Profile/Fl PiCraft.app/Contents/MacOS/Fl PiCraft"
```

Optional `PICRAFT_PROFILE_KIND=stitch` or `PICRAFT_PROFILE_KIND=grid` runs only that source in a fresh app process.

One paired run on macOS 15.7.4 arm64, baseline `1835d55` → `395bab6` plus the opaque-pixel fast paths. The Web-only scheduling change does not enter the macOS path. All times are milliseconds.

| Case | First Ready | First decoded Flutter frame | Setting Ready |
| --- | ---: | ---: | ---: |
| Stitch PNG, watermark off | 20,020 → 6,437 | 20,484 → 6,873 | 13,821 → 6,347 |
| Stitch PNG, watermark on | 28,772 → 6,403 | 31,133 → 6,833 | 7,088 → 6,350 |
| Stitch JPG, watermark off | 28,032 → 8,476 | 28,384 → 8,834 | 16,118 → 7,874 |
| Stitch JPG, watermark on | 34,618 → 8,510 | 34,984 → 8,849 | 21,177 → 8,014 |
| Grid PNG, watermark off | 1,099 → 783 | 1,116 → 800 | 1,052 → 791 |
| Grid PNG, watermark on | 1,490 → 814 | 1,516 → 833 | 656 → 783 |
| Grid JPG, watermark off | 1,782 → 1,442 | 1,800 → 1,466 | 1,279 → 1,375 |
| Grid JPG, watermark on | 2,160 → 1,508 | 2,183 → 1,533 | 1,654 → 1,411 |

All first and updated output byte lengths matched. App-process peak RSS was 1,170.0 → 929.6 MiB (−20.5%). The two original stitch settings regressions were not observed with the optimized build. The corresponding grid refreshes took 127 ms and 96 ms longer in Profile, consistent with the repeated VM runs. These are single-run Profile timings for the given Mac and fixtures; they do not establish variance or mobile thresholds.

## Desktop file persistence

Repeat the [Chrome harness setup](web-acceptance.md#repeat-the-run), with the baseline and the final source. Omit `--platform chrome` and `--name`, use `PICRAFT_STITCH_BENCH_COUNT=5`, `PICRAFT_STITCH_BENCH_WIDTH=800`, and `PICRAFT_STITCH_BENCH_HEIGHT=450` as Dart defines, and omit `PICRAFT_GRID_BENCH_MAX_WIDTH` for the original 2102×1658 grid. Both single VM runs on the same Mac passed all eight cases. The directory picker was replaced by a temporary directory; actual file writes use the production writer. There was no mobile gallery plugin or physical picker in this run.

Times in milliseconds, baseline → final source. The write column sums only persistence calls within the corresponding total. The payload lengths matched on hits, misses, and across revisions.

| Case | Hit total | Miss total | Hit writes | Miss writes | Payload bytes |
| --- | ---: | ---: | ---: | ---: | ---: |
| Stitch PNG, watermark off | 3.2 → 3.8 | 638.0 → 247.9 | 1.2 → 1.7 | 1.0 → 1.5 | 1,627,100 |
| Stitch PNG, watermark on | 1.7 → 1.6 | 923.0 → 253.7 | 1.4 → 1.4 | 1.4 → 2.4 | 1,629,053 |
| Stitch JPG, watermark off | 0.9 → 2.0 | 699.8 → 235.1 | 0.7 → 1.8 | 3.9 → 2.3 | 1,074,357 |
| Stitch JPG, watermark on | 1.0 → 2.0 | 1,029.9 → 275.1 | 0.8 → 1.7 | 1.0 → 1.4 | 1,076,981 |
| Grid PNG, watermark off | 4.5 → 4.7 | 665.0 → 382.4 | 3.6 → 3.6 | 5.1 → 4.1 | 1,821,738 |
| Grid PNG, watermark on | 3.5 → 5.1 | 1,009.0 → 394.9 | 3.1 → 4.7 | 5.9 → 3.9 | 1,835,065 |
| Grid JPG, watermark off | 5.1 → 3.6 | 845.9 → 570.2 | 4.7 → 3.1 | 6.3 → 4.8 | 1,309,874 |
| Grid JPG, watermark on | 6.0 → 5.0 | 1,211.5 → 573.2 | 5.4 → 4.4 | 6.1 → 5.1 | 1,332,409 |

Save-miss improvement was 61–73% for stitch and 33–61% for grid. Writes were 0.7–6.3 ms, so the elapsed difference predominantly comes from processing. Repeated launches would be needed to compare sub-millisecond write variations. High-water RSS of the benchmark process fell from 375 to 325 MiB for this smaller workload; the macOS Profile figures above come from a separate production widget run.

## PNG and JPG format changes

For a format-only change, use the same VM benchmark command and original fixtures from [Method](#method), and add `--dart-define=PICRAFT_PREVIEW_BENCH_FORMAT_SWITCH=true`. The second measurement switches from the initial format to the other format with the watermark and default JPG quality unchanged. It includes debounce but excludes the final format validation; the benchmark checks every output file signature outside the measured span.

One paired VM run, `1835d55` → `7a2ef4a`. Both sides passed all eight cases, with matching cold and updated byte lengths. Times in milliseconds:

| Case | Format switch | Delta |
| --- | ---: | ---: |
| Stitch PNG → JPG, watermark off | 6,696 → 5,257 | −1,439 |
| Stitch PNG → JPG, watermark on | 12,185 → 5,246 | −6,939 |
| Stitch JPG → PNG, watermark off | 5,736 → 6,348 | +612 |
| Stitch JPG → PNG, watermark on | 11,237 → 5,584 | −5,653 |
| Grid PNG → JPG, watermark off | 1,535 → 921 | −614 |
| Grid PNG → JPG, watermark on | 1,131 → 907 | −224 |
| Grid JPG → PNG, watermark off | 609 → 702 | +93 |
| Grid JPG → PNG, watermark on | 944 → 709 | −235 |

The unwatermarked JPG→PNG results are slower in this one run. The old path could reuse its intermediate PNG while the current path rebuilds from the source on a new final-format cache key. This pair alone does not establish variance or prove no regression.

### Focused three-pair retest

Use the same fixtures, dependencies, VM runner and isolated snapshots for `1835d55` and the current source (including the Web crop change, which is disabled on native). For the format command add `--name '^(stitch|grid) jpg watermark=false$'` to the example above and the format-switch define. For the grid settings command omit the format-switch define and use `--name '^grid (png watermark=true|jpg watermark=false)$'`. In each iteration run each command in both snapshots, alternating version order for the second pair. All 24 selected case executions passed; each case had the same cold and updated output byte lengths across all runs, and format-switch cases checked the new PNG signatures.

Times are medians (minimum–maximum) in milliseconds; changes include the 300 ms debounce.

| Case | First Ready: `1835d55` → current | Settings: `1835d55` → current | Settings delta |
| --- | ---: | ---: | ---: |
| Stitch JPG→PNG, watermark off | 14989 (14938–15886) → 5269 (5046–5599) | 5999 (5791–6898) → 6082 (5745–6259) | +83 |
| Grid JPG→PNG, watermark off | 1239 (1156–1517) → 937 (937–1129) | 604 (598–614) → 778 (714–780) | +174 |
| Grid PNG, disable watermark | 1463 (1458–1509) → 866 (827–879) | 632 (629–646) → 717 (709–752) | +85 |
| Grid JPG, lower quality | 1233 (1212–1240) → 965 (962–1017) | 797 (796–820) → 894 (873–1050) | +97 |

The long-stitch format ranges overlap and this batch did not reproduce a stable difference of the initial 612 ms magnitude. The three grid settings ranges do not overlap: the candidate remains 85–174 ms slower at the median, while first Ready is faster in all three grid cases. The baseline can reuse editor-rendered PNG cells on a settings-only change; the native replacement avoids intermediate encoding but prepares the grid again when the final-bytes key changes. This comparison measures the total and does not isolate decoding, cell work, or isolate overhead. Retaining a prepared raster on native has not been evaluated here.

### Native preview crop reuse

The next candidate retains the same bounded crop used by Web preview, without keeping an isolate alive. An eligible cold job returns the prepared crop along with the final bytes; a new `compute` job gets a copy of that crop when only output settings change. The existing save path stays independent. See the [grid composition contract](../../../../../spec/frontend/directory-structure.md#contract-for-composing-and-saving-an-editor-grid) for the key, size cap and invalidation rules.

In three pairs against `cf39d93`, using the same grid fixture and the filters above restricted to grid, all output byte totals matched. Times include debounce and are medians (range) in milliseconds:

| Case | First Ready: control → crop reuse | Settings: control → crop reuse |
| --- | ---: | ---: |
| Disable PNG watermark | 812 → 811 | 714 (709–731) → 560 (559–566) |
| Lower JPG quality | 946 → 935 | 865 (852–869) → 727 (718–728) |
| JPG→PNG, watermark off | 979 → 988 | 716 (713–729) → 578 (568–581) |

A separate three-pair measurement skipped stitch fixture setup and read native `ProcessInfo.currentRss` and `ProcessInfo.maxRss` in `flutter_tester` after Cold Ready and each settings result. After the PNG then JPG settings scenarios, cumulative peak RSS was 312.5 (310.4–345.5) → 315.7 (312.3–319.3) MiB; current RSS after the JPG result was 251.7 → 261.2 MiB. The retained RGB crop for this fixture is about 7.9 MiB. This measures the complete test process with its garbage collection, not app-private memory or a mobile peak. The large high-water variability of `/usr/bin/time -l` for the Flutter command is not used to estimate crop cost.

The integrated version also ran three pairs directly against `1835d55`, using `--name '^grid jpg watermark=false$'` for the format-switch run and the existing grid settings filter for the other two cases. All 18 case executions passed, with matching preview byte totals and PNG signatures in the format-switch case. Medians (ranges) are in milliseconds:

| Case | First Ready: original → integrated | Settings: original → integrated |
| --- | ---: | ---: |
| Disable PNG watermark | 1532 (1500–1568) → 847 (840–880) | 643 (633–656) → 574 (561–577) |
| Lower JPG quality | 1298 (1257–1314) → 963 (950–1006) | 802 (802–802) → 740 (739–789) |
| JPG→PNG, watermark off | 1308 (1303–1704) → 1138 (1010–1197) | 652 (649–659) → 588 (586–592) |

All three settings were 62–69 ms faster at the median than the original baseline, with no overlap in those settings ranges. This closes the measured native grid settings regression on the macOS VM fixture. A mobile hardware check is still needed.
