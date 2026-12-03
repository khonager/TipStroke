# TipStroke work board

**Last updated 3 December 2026.** The goal is to retire the original editor once existing drawings open, edit and export reliably in Flutter on Android, iPhone and iPad. Linux uses the Android app.

## What you can install

- **Android via Core · .37.** In TipStroke, choose Development → Other versions → 0.1.0-flutter.37. The cloud emulator installed it over .36 through Android’s installer. [Core upgrade check](https://github.com/khonager/TipStroke/actions/runs/47127855875) · [Signed APK](https://github.com/khonager/TipStroke/releases/tag/flutter-lab-37)
- **Apple via TestFlight · 0.1.1 (69).** Apple confirmed the .36 build is available to all three existing internal tester groups. [Apple confirmation](https://github.com/khonager/TipStroke/actions/runs/47119977009)

## In progress

- **Ship .37.** The installed Android build passed gallery migration and historical replay. All four Android size comparisons passed, including the 2K retry. The iPhone passed drawing and replay, then timed out opening the vault. The iPad also timed out in the vault test. The .38 simulator retry is queued after GitHub could not allocate Mac runners. [Android](https://github.com/khonager/TipStroke/actions/runs/47127834878) · [Apple](https://github.com/khonager/TipStroke/actions/runs/47129835068) · [Core picker](https://github.com/khonager/TipStroke/actions/runs/47127855875) · [TestFlight](https://github.com/khonager/TipStroke/actions/runs/47129899690)
- **Verify .38 on phones and tablets.** This candidate adds on-canvas clip placement, brush-tip previews, smaller held-frame GIF exports and portable drawing history. Its shared suite passed 469 tests. The extra exchange test passed with Android’s native writer on this release revision. Core and TestFlight delivery checks are underway. [Android build](https://github.com/khonager/TipStroke/actions/runs/47137992426) · [Core install](https://github.com/khonager/TipStroke/actions/runs/47138022485) · [iPhone and iPad](https://github.com/khonager/TipStroke/actions/runs/47138639425) · [TestFlight](https://github.com/khonager/TipStroke/actions/runs/47138700727) · [Native exchange test](https://github.com/khonager/TipStroke/actions/runs/47137992330)

## Next milestones

1. **Finish animation editing.** Verify moving and splitting timed photos and videos between paint layers, including the saved canvas, onion skin and export. On the development branch, the move icon places the clip on the current drawing canvas. The hand button pans and zooms without changing its pose. Cancel discards the move and Set key saves it at the visible time. [Layer comparison](https://github.com/khonager/TipStroke/actions/runs/47117805779)
2. **Close native feature gaps.** Compare tools, gestures, layer controls, gallery actions and file exchange. The optional vault passcode and 24-hour reset passed shared tests. Device notification and cancellation checks are next. [Feature checklist](FLUTTER_PARITY.md)
3. **Retire the original editor.** Confirm existing drawings, media and replay survive migration. Verify both install paths and the remaining physical pen checks before removing the fallback.

<details>
<summary>Verification and changes in testing</summary>

- The gallery vault passed Android system PIN authentication, relocking after Home, and restoring a drawing. The iPhone test timed out waiting for biometric authentication. The .38 retry starts the pull from the gallery scroll area and handles privacy consent from either the app or SpringBoard. Physical Face ID still needs a device. [Android vault](https://github.com/khonager/TipStroke/actions/runs/47107208243) · [Apple vault](https://github.com/khonager/TipStroke/actions/runs/47129835068)
- **Full-HD export verified.** Both mobile hosts exported and verified a 20-minute 1080p held-photo MP4. Android took 38 min 30 s and peaked at 273 MiB of sampled process memory. The iPhone simulator took 9 min 6 s and peaked at 1.18 GiB. [Export trial](https://github.com/khonager/TipStroke/actions/runs/47130302815)
- **Measure long animations.** Six full-resolution seeks through a 20-minute 1080p movie with a moving subject and a separate paint layer passed on both mobile hosts. Each seek took 0.76–1.54 s on the Android emulator and 0.30–0.48 s on the iPhone simulator. Sampled process memory rose by 4.4 MiB and 18.1 MiB respectively. Both hosts also exported and reopened a 20-minute 192 × 108 held-photo animation. The full-HD export trial checks dimensions, duration and the actor’s position after reopening the MP4. Physical-device measurements remain open. [Full-HD export trial](https://github.com/khonager/TipStroke/actions/runs/47130302815) [Mobile results](https://github.com/khonager/TipStroke/actions/runs/47123114810)
- The development gallery shows which original drawing it is copying and lets you stop after that drawing. Opening the picker again offers the remaining originals. Project imports verify file checksums before adding drawings to the gallery. Editable copies also preserve original Android and Apple replay files across reopening and re-export. Flutter now plays and exports original Apple recording steps before new Flutter steps. Apple hosts now prepare retained Android TSR recordings when playback or export is requested. Android hosts now use the historical Android brush renderer for retained TSR steps. Cloud checks cover replay and GIF export. The .37 native Android import and replay pixel check passed. The Android and iPhone codec runs also matched the reopened artwork pixel for pixel. The signed Android upgrade passed, including playing the historical brush recording in the installed app. [Codec comparison](https://github.com/khonager/TipStroke/actions/runs/47127835162) [Native round trip](https://github.com/khonager/TipStroke/actions/runs/47127834854)
- The development vault supports a separate optional app passcode. Its 24-hour reset has a cancel action. Shared tests cover reopening, rejecting an early reset, cancelling during confirmation, and replacing only the app code. The Android and Apple device tests exercise posting and cancelling the system notification. [Android run](https://github.com/khonager/TipStroke/actions/runs/47143521158)
- After .38, the vault uses the same staggered covers, preview size and pinch-to-inspect gesture as the gallery. The private preview relocks when the app leaves the foreground. Returning a drawing to the gallery keeps its original proportions.
- After .38, moving a timed photo or video shows the surrounding paint even when a layer uses Multiply. Moving a clip during a crossfade previews the same color mixing as export. Shared tests compare pixels during a drag, check that Cancel keeps the original pose, and count video decoder requests.
- After .37, the brush-library button shows a stroke from the selected pen or custom brush, or the selected pixel pattern. At high zoom, pixel tools stay in their dock shortcut and the Tools sheet omits the duplicate entries. The sheet includes them again when the shortcut disappears.
- After .37, editable backups also include drawing steps recorded in Flutter. A round-trip test verifies two replay frames after deleting the source, then appends another step. First-time recovery of a standalone lab sketch also keeps its media, recording and backup generation. A further regression check confirmed that damaged replay imports leave no partial recording.
- The .34 Android build passed four canvas comparisons. The iPad test timed out saving a GIF to Photos. The repeat check watches authorization through export completion. [.34 Android comparisons](https://github.com/khonager/TipStroke/actions/runs/47092881685) · [.34 Apple checks](https://github.com/khonager/TipStroke/actions/runs/47100224796)
- The .35 candidate passed 439 shared tests. Both mobile hosts reopened a 20-minute video, sought across 28,800 frames and checked a moving PNG over the video. Android also passed the 19.17-second seek into an audio tail. [Mobile round trip](https://github.com/khonager/TipStroke/actions/runs/47100630350) · [Long seeks](https://github.com/khonager/TipStroke/actions/runs/47098263060) · [Moving overlay](https://github.com/khonager/TipStroke/actions/runs/47099716031)
- Android saved a movie through Files with matching bytes. Both Apple simulators saved an editable project through Files and the archives passed integrity checks. Editable packages stream to disk. Regression coverage includes importing a movie over 512 MiB and the 2 GiB interchange limit. [Movie export](https://github.com/khonager/TipStroke/actions/runs/47096768352) · [Apple Files export](https://github.com/khonager/TipStroke/actions/runs/47098423563)
- On the development branch, a 20-minute GIF test renders two distinct poses once each and preserves their exact durations on reopening. After .35, held stills reuse rendered pixels during playback and MP4 export. PNG sequences write directly into the ZIP, preserving numbered frames and exposure timing.

</details>

<details>
<summary>Gesture decisions and hardware checks</summary>

Two fingers can navigate during playback. A blocking fill and committing a photo change still block canvas touches. During a rectangular or elliptical selection, an extra finger modifies the selection. During a pen stroke, touch can modify a held shape or be ignored by palm rejection.

Physical stylus tilt and pressure, palm rejection, and perceived latency on the Galaxy S25 and tablet still need hands-on confirmation. No device check is currently assigned to you.

</details>

The board changes alongside development when a milestone, release or blocker changes. Its links show live CI results. There is no scheduled Codex task.
