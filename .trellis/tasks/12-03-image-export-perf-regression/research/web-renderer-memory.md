# Full-size JPG renderer memory follow-up

Compared `1835d55` with a fresh build from `246db3e` using the [release probe](web-release-acceptance.md), Flutter 3.38.9 and headless Chrome 158.0.8127.108 on macOS 15.7.4 arm64. Both used the same 2102×1658 fixture and `kind=grid&size=full&format=jpg`. The SHA-256 of `accept-grid.png` was `d3a2e59d674d18375439f2ad67f7cd01321120bbaaac058707051de1638bfa70` in both builds. A fresh browser profile was used for every run; baseline and current order alternated between pairs.

### Six unforced pairs

A separate macOS sampler walked the dedicated Chrome process tree with `proc_listchildpids`. It read `ri_resident_size` and `ri_phys_footprint` using `proc_pid_rusage(RUSAGE_INFO_V0)` and classified the renderer processes by their `--type=renderer` argument. All post-fixture samples saw the same six renderers and reported no failed readings. The nominal interval was 35 ms; the longest observed gap was 58.3 ms. Stage boundaries used the browser timestamps of the probe's console events; the largest event delivery lag was 3.7 ms. A shorter spike could still be missed.

RSS sums resident pages across processes and may count shared pages multiple times. Physical footprint uses macOS's process memory accounting, which treats shared and compressed pages differently. The renderer total includes all renderer processes in the dedicated browser, including browser overhead. Neither metric directly counts live app objects.

All 12 runs passed output counts, signatures and size checks. The cache-hit and cache-miss ZIPs were 348841 bytes; preview sizes matched by phase. First Ready fell from 2469 to 1312 ms at the median, and the cache miss fell from 2052 to 993 ms. The table reports the median (range) of the per-run sampled maxima after fixture setup, in MiB. The three metrics reach their maxima independently.

| Metric | `1835d55` | `246db3e` |
| --- | ---: | ---: |
| Chrome process tree RSS | 1165 (1090–1181) | 1243 (993–1296) |
| Renderer RSS | 824 (783–837) | 900 (698–954) |
| Renderer physical footprint | 441 (368–458) | 521 (443–571) |

The paired differences in tree RSS were +142, −181, +121, +97, −10 and +111 MiB. The paired differences in renderer footprint were +142, +18, +115, +100, −15 and +138 MiB. RSS still changed direction; renderer footprint increased in five of six pairs and its largest consistent stage difference was the final cache miss:

| Stage | Renderer footprint peak median (MiB), baseline → current |
| --- | ---: |
| First Ready | 390 → 379 |
| Adjust JPG quality | 417 → 410 |
| JPG→PNG | 426 → 420 |
| Enable watermark | 387 → 426 |
| PNG→JPG | 336 → 439 |
| Cache-miss save after settings changes | 387 → 521 |

The cache-miss stage rose in all six pairs (+38 to +186 MiB). Five current runs reached their footprint maximum there; one peaked on PNG→JPG. The probe disposes the preview scope before constructing a new container for the save. The result establishes a memory difference in this sequence; it does not assign it to the save's own allocations or to live preview pixels.

### Separate garbage collection diagnostic

Two additional pairs ran with CDP tracing, marking phases with `console.timeStamp` and counting `MinorGC` and `MajorGC` on the marked page thread. At `done`, after both provider containers were disposed, the runner read `Runtime.getHeapUsage`, called `HeapProfiler.collectGarbage`, waited 300 ms, and read again. Traced runs are excluded from the six-pair results. All measurements below are in MiB. Backing storage covers ArrayBuffers and external strings.

| Metric | Baseline before → after collection | Current before → after collection |
| --- | ---: | ---: |
| Renderer physical footprint | 291–339 → 155–182 | 439–524 → 157–160 |
| JS heap used | 9.3–38.5 → 7.7–7.8 | 75.6–81.9 → 7.7–7.7 |
| V8 backing storage | 51.4–98.9 → 2.15–2.15 | 101.86–101.86 → 2.16–2.16 |

The page completed 98–102 minor and 3–4 major collections after fixture setup on the baseline, versus 57 minor and 2–3 major on the current build. The cache-miss stage contained 20–23 minor and two major collections on baseline, versus 16–17 minor and one major on current. Different work and elapsed times also change how often the browser collects. End-of-run collection removes the excess observed at that checkpoint; it does not measure which allocations caused the highest in-flight sample or demonstrate that production Chrome will reclaim them at the same point. The data supports investigating transient allocations and collection timing, without evidence of a large retained heap after disposal.

### Cache-miss save on a fresh page

An isolated build of each revision added a probe-only `only=save_miss` option and used the same fixture setup, settings and `_save` path, with no preceding preview or changes. Three alternating pairs used the same 35 ms sampler (maximum gap 39.6 ms), without tracing or forced collection. All six saves produced nine images and the expected 348841-byte ZIP.

| Metric, median (range) | `1835d55` | `246db3e` |
| --- | ---: | ---: |
| Save time (ms) | 2175 (2156–2185) | 996 (957–1010) |
| Chrome process tree RSS (MiB) | 1102 (1102–1127) | 1099 (1094–1117) |
| Renderer physical footprint (MiB) | 381 (359–404) | 377 (376–395) |

The renderer footprint differences in order were +36, −28 and −4 MiB. A fresh save did not reproduce the consistent increase seen after settings changes. This narrows the regression to the combined sequence.

### Controlled collection before save

A separate build of the current probe paused after disposing the preview and before creating the save container. Both variants waited one second at the same checkpoint; only one called `HeapProfiler.collectGarbage` during the pause. Three pairs alternated order, each with a fresh browser profile. All six passed the probe's output checks. These figures are excluded from the ordinary performance comparison.

| Metric, median (range), MiB | Wait only | Wait with collection |
| --- | ---: | ---: |
| Renderer footprint just before the pause | 472 (435–472) | 472 (431–472) |
| Renderer footprint just before resuming | 472 (435–472) | 175 (174–178) |
| JS heap used just before resuming | 133.2 (111.3–133.8) | 7.69 (7.68–7.69) |
| V8 backing storage just before resuming | 97.54 (97.54–98.41) | 27.17 (27.17–27.17) |
| Renderer footprint peak during save | 472 (467–473) | 399 (389–400) |

Waiting alone did not drop either memory measure. At the same wait length, collection reduced the save-stage peak in all three pairs by 72–78 MiB. This confirms that memory eligible for collection from earlier work contributes to the combined peak. The diagnostic does not isolate allocation sites or establish how much time the page would need to reclaim the same memory on its own. The next production experiment should profile transient allocations during the format and watermark stages, then verify any reduction against the full workflow without forced collection. No wait or GC call was added to the application.

### Reproduction

Use the [release build recipe](web-release-acceptance.md#reproduce-the-builds-and-measurements) for `1835d55` and repeat the current-build steps at `246db3e`. Use the full JPG query. The local evidence bundle `picraft-web-memory-replay.zip` contains the sampler, the Node variants, the probe-entrypoint patch, commands and the raw logs. Build the sampler with `clang -O2 -Wall -Wextra -Werror sample.c -o sample`, then run the batches in its `README.md`. Keep Chrome profiles separate, alternate run order, and keep the CDP trace and forced-collection runs separate from ordinary timing. Read the independent maxima of process-tree RSS and renderer footprint after the `ready` event; use stage timestamps to limit a comparison to `save_miss`.
