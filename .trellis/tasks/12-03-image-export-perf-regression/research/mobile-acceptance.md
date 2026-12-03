# Mobile gallery acceptance

At the start of this pass (`7a2ef4a`, Xcode 26.3 and ADB 36.0.0), `adb devices -l` reported an empty device list and `xcrun devicectl list devices` reported `No devices found`. The host has an iOS 26.3 simulator runtime, but no Android virtual device. Device-list results do not establish native permission behavior or Photos/MediaStore persistence on hardware.

## iOS 26.3 simulator

A disposable iPhone 17 Pro simulator ran debug builds with the production `ExportController` and Gal plugin. A standalone entrypoint injected generated 360×360 images, enabled a text watermark and attempted a JPG stitch after preview Ready and a cold PNG grid. The entrypoint used a 30-second deadline for each save and checked its result; the host compared the simulator's Photos media files before and after each run. The optimized build used the production sources from `7a2ef4a`.

| Permission and build | Result | New Photos files |
| --- | --- | ---: |
| Photos denied, `7a2ef4a` | Both stitch and grid returned the expected gallery permission message | 0 |
| Photos and add-only access set via `simctl`, `7a2ef4a` | Stitch `save()` exceeded 30 s; the probe stopped before trying grid | 0 |
| Same `simctl` settings and simulator, `1835d55` | Stitch `save()` also exceeded 30 s; the probe stopped before trying grid | 0 |

Before those comparisons, `xcrun simctl addmedia` imported a PNG and confirmed the simulator could ingest a file. It was excluded from each save's before/after count. The first probe did not verify authorization inside the app or observe the permission prompt. These runs establish neither a regression from the optimization nor successful saving with permission.

### Retest on the booted iPhone 16e

An iOS 26.3 simulator already running in the Simulator app was retested with the current workspace sources in a separate debug app, `PiCraft Gallery QA`. Its bundle identifier is `com.mallotec.reb.flPicraft.galleryqa`; installing it did not replace the existing Fl PiCraft app or change that app's permissions. The two denied cases again returned the expected user message and created no Photos files.

The probe checked `Gal.hasAccess(toAlbum: true)` before saving. It returned `false` after `simctl` granted both Photos services, and again after resetting add-only access and granting Photos alone. The app triggered an iOS prompt to upgrade photo library access, which was visible in Simulator. The stitch save timed out at 30 seconds with no new file while that authorization remained unresolved. This run did not test the write stage with authorization or the subsequent grid save.

After the user chose **Allow Full Access**, Gal reported named-album access for both runs. The host verified the new originals and their album membership in the simulator's Photos library:

| Scenario | Persisted in `Fl PiCraft` | Comparison with preview |
| --- | --- | --- |
| Watermarked stitch JPG, preview already rendered | 1 JPG, 360×720 | Decoded pixels match. Photos inserted one 192-byte EXIF segment; the rest of the file matches byte for byte. |
| Watermarked grid PNG, cold save | 9 PNGs, each 120×120, in row-major order | All nine files match the preview bytes exactly. |

The grid probe's initial transparency assertion failed after the save succeeded because the generated source was RGB. To verify the saved files without creating duplicates, a Flutter test regenerated the preview with identical inputs and settings. It also compared the RGB fixture and an equivalent RGBA fixture against `1835d55`: the two versions matched pixel for pixel for both inputs. The RGB source produced opaque black corners in both versions; the RGBA source produced transparent corners in both. The RGBA comparison was a rendering test; only the RGB grid ran through the real Photos save. The simulator check passes for permission denial, file count and format, album membership, and preview parity. Hardware is still pending.

## Physical device procedure

Use one trusted Android device with USB debugging enabled and one trusted iPhone with a development build installed. Use disposable screenshots or generated test images. Record the tested commit, OS version, device, permission state and result count for each case.

| Case | Steps | Expected result |
| --- | --- | --- |
| Stitch JPG, warm save | Select two images, export JPG with a visible watermark, wait for the preview, then save | One asset in the `Fl PiCraft` album, same dimensions and visual result as the preview |
| Grid PNG, warm save | Export a 3×3 grid from an RGBA PNG with rounded corners, wait for preview, then save | Nine assets, one for each preview cell; identify the first and last cells by image content and check clipping and transparency |
| Gallery access denied | Start from a disposable install without permission, attempt one save and deny access where the OS prompts; retry after granting access | Clear denial message, zero new assets on denial, expected count on retry. Newer Android MediaStore flows may not require a write permission prompt; record the actual OS behavior |

The automated `grid_export_pipeline_test.dart` case still covers cold mobile pulls and cleanup after partial gallery cancellation through a fake gallery. The physical smoke test validates the real plugin and system album, which the fake cannot verify.
