# TipStroke work board

**Last updated 3 December 2026.** The goal is to retire the original editor once existing drawings open, edit and export reliably in Flutter on Android, iPhone and iPad. Linux uses the Android app.

## What you can install

- **Android via Core · .36.** In TipStroke, choose Development → Other versions → 0.1.0-flutter.36. The cloud emulator installed it over .35 through Android’s installer. [Core upgrade check](https://github.com/khonager/TipStroke/actions/runs/47117443226) · [Signed APK](https://github.com/khonager/TipStroke/releases/tag/flutter-lab-36)
- **Apple via TestFlight · 0.1.1 (69).** Apple confirmed the .36 build is available to all three existing internal tester groups. [Apple confirmation](https://github.com/khonager/TipStroke/actions/runs/47119977009)

## In progress

- **Test the .37 bundle.** The candidate adds resumable gallery copying, replay of original drawing steps and direct placement of animated layers. Android and Apple device checks are running. The Core upgrade check will install .37 over .36 once the signed APK is published. [Android candidate](https://github.com/khonager/TipStroke/actions/runs/47127834878) · [Apple candidate](https://github.com/khonager/TipStroke/actions/runs/47129835068) · [Core upgrade](https://github.com/khonager/TipStroke/actions/runs/47127855875)
- **Deliver .37 to TestFlight.** The delivery run uses build 69’s three internal tester groups and waits for the matching signed Android, iPhone and iPad checks before uploading. [TestFlight delivery](https://github.com/khonager/TipStroke/actions/runs/47129899690)
- **Verify the gallery vault.** Pull down and hold in Drawings to open it. Shared tests cover moving and restoring projects, device-lock setup guidance and relocking an open editor. A signed Android build passed the emulator test using the real system PIN prompt to move a drawing, open it privately, reauthenticate after returning from Home, and restore it to the public gallery. The first Apple simulator test could not compile its biometric notification call. The replacement uses the public Core Foundation API to exercise the system prompt, Home and a second unlock. Physical Face ID and the optional app passcode with its 24-hour reset remain open. [Apple vault check](https://github.com/khonager/TipStroke/actions/runs/47129835068) [Android vault check](https://github.com/khonager/TipStroke/actions/runs/47107208243)
- **Measure long animations.** Six full-resolution seeks through a 20-minute 1080p movie with a moving subject and a separate paint layer passed on both mobile hosts. Each seek took 0.76–1.54 s on the Android emulator and 0.30–0.48 s on the iPhone simulator. Sampled process memory rose by 4.4 MiB and 18.1 MiB respectively. Both hosts also exported and reopened a 20-minute 192 × 108 held-photo animation. A full-length 1080p held-photo export is running. It will check output dimensions, duration and the actor’s position after reopening the MP4. Physical-device measurements remain open. [Full-HD export trial](https://github.com/khonager/TipStroke/actions/runs/47130302815) [Mobile results](https://github.com/khonager/TipStroke/actions/runs/47123114810)

## Next milestones

1. **Finish animation layering.** The development branch supports dragging timed overlays in Layers, undoing the reorder, and displaying each overlay’s visible interval. Split and transform keys act inside that interval. Comparing overlay order preserves the playhead. Moving an overlay’s visible interval follows the same source frame, with its timing and playhead restored together by Undo. The clip editor now supports duplication, exact time jumps and crossfades, direct keyframe editing, and clip Undo and Redo. Timed overlays can now sit between paint layers. Verification includes comparing the canvas, eyedropper, gallery and exported pixels, then reopening a 20-minute layered scene on each mobile host. The first Android trial sampled an antialiased reference mark. A local reproduction confirmed the expected blend. The corrected trial passed on the Android emulator and iPhone simulator. On the development branch, the move icon beside a timed overlay opens full-screen placement directly from Layers. Cancel discards the pose. Set key saves it at the visible time, and Undo restores the previous state. [Android and iPhone layer test](https://github.com/khonager/TipStroke/actions/runs/47117805779)
2. **Close native feature gaps.** Verify brush, fill, selection, layer, gesture and gallery behavior against the originals. [Detailed parity checklist](FLUTTER_PARITY.md)
3. **Retire the original editor.** Confirm existing drawings and media survive migration and round trips. Verify installs and upgrades through Core and the existing TestFlight groups before switching away from the original.

<details>
<summary>Verification and changes in testing</summary>

- The development gallery shows which original drawing it is copying and lets you stop after that drawing. Opening the picker again offers the remaining originals. Project imports verify file checksums before adding drawings to the gallery. Editable copies also preserve original Android and Apple replay files across reopening and re-export. Flutter now plays and exports original Apple recording steps before new Flutter steps. Apple hosts now prepare retained Android TSR recordings when playback or export is requested. Android hosts now use the historical Android brush renderer for retained TSR steps. Cloud checks cover replay and GIF export. The .37 native Android import and replay pixel check passed. The Android and iPhone codec runs also matched the reopened artwork pixel for pixel. The signed Android upgrade passed, including playing the historical brush recording in the installed app. The 2K comparison lost its emulator connection during startup and needs a retry. [Codec comparison](https://github.com/khonager/TipStroke/actions/runs/47127835162) [Native round trip](https://github.com/khonager/TipStroke/actions/runs/47127834854)
- After .37, the brush-library button shows a stroke from the selected pen or custom brush, or the selected pixel pattern. At high zoom, pixel tools stay in their dock shortcut and the Tools sheet omits the duplicate entries. The sheet includes them again when the shortcut disappears.
- After .37, editable backups also include drawing steps recorded in Flutter. A round-trip test verifies two replay frames after deleting the source, then appends another step. First-time recovery of a standalone lab sketch also keeps its media, recording and backup generation. All 464 shared tests passed. A further regression check confirmed that damaged replay imports leave no partial recording.
- The .34 Android build passed four canvas comparisons. The iPad test timed out saving a GIF to Photos. The repeat check watches authorization through export completion. [.34 Android comparisons](https://github.com/khonager/TipStroke/actions/runs/47092881685) · [.34 Apple checks](https://github.com/khonager/TipStroke/actions/runs/47100224796)
- The .35 candidate passed 439 shared tests. Both mobile hosts reopened a 20-minute video, sought across 28,800 frames and checked a moving PNG over the video. Android also passed the 19.17-second seek into an audio tail. [Mobile round trip](https://github.com/khonager/TipStroke/actions/runs/47100630350) · [Long seeks](https://github.com/khonager/TipStroke/actions/runs/47098263060) · [Moving overlay](https://github.com/khonager/TipStroke/actions/runs/47099716031)
- Android saved a movie through Files with matching bytes. Both Apple simulators saved an editable project through Files and the archives passed integrity checks. Editable packages stream to disk. Regression coverage includes importing a movie over 512 MiB and the 2 GiB interchange limit. [Movie export](https://github.com/khonager/TipStroke/actions/runs/47096768352) · [Apple Files export](https://github.com/khonager/TipStroke/actions/runs/47098423563)
- After .35, held stills reuse rendered pixels during playback and MP4 export. PNG sequences write directly into the ZIP, preserving numbered frames and exposure timing.

</details>

<details>
<summary>Gesture decisions and hardware checks</summary>

Two fingers can navigate during playback. A blocking fill and committing a photo change still block canvas touches. During a rectangular or elliptical selection, an extra finger modifies the selection. During a pen stroke, touch can modify a held shape or be ignored by palm rejection.

Physical stylus tilt and pressure, palm rejection, and perceived latency on the Galaxy S25 and tablet still need hands-on confirmation. No device check is currently assigned to you.

</details>

The board changes alongside development when a milestone, release or blocker changes. Its links show live CI results. There is no scheduled Codex task.
