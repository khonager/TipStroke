# TipStroke work board

**Last updated 3 December 2026.** The goal is to retire the original editor once existing drawings open, edit and export reliably in Flutter on Android, iPhone and iPad. Linux uses the Android app.

## What you can install

- **Android · .35 is published.** The signed APK and checksum are available. The .34 → .35 upgrade through Core is awaiting verification. [Download .35](https://github.com/khonager/TipStroke/releases/tag/flutter-lab-35) · [Core upgrade check](https://github.com/khonager/TipStroke/actions/runs/47100630663)
- **Last verified Core install · .34.** The version picker installed .34 over .33. This bundle adds brush-tip previews, fixes onion-skin tile edges and supports positioning animation keys by touch. [Core upgrade check](https://github.com/khonager/TipStroke/actions/runs/47098209660)
- **Apple via TestFlight · 0.1.1 (65)** is the last build confirmed in the internal tester groups. The .34 IPA passed signing and embedded binary checks. Upload waits for the simulator results. [TestFlight delivery](https://github.com/khonager/TipStroke/actions/runs/47100257787)

## In progress

- **Deliver .35.** The signed Android build reopened artwork from both earlier versions. All four native-versus-Flutter canvas comparisons passed, from 1024 px with four layers to 8192 px with one layer. Core installation and Apple delivery remain open. The release includes the proportional masonry gallery, pan and pinch during playback, and timed PNG, GIF and movie overlays. [Android comparisons](https://github.com/khonager/TipStroke/actions/runs/47104006173) · [Core picker](https://github.com/khonager/TipStroke/actions/runs/47100630663) · [Apple checks](https://github.com/khonager/TipStroke/actions/runs/47100630276)
- **Verify the gallery vault.** Pull down and hold in Drawings to open it. Shared tests cover moving and restoring projects, device-lock setup guidance and relocking an open editor. Native Android verification resumed after fixing an automation conflict. Apple authentication and the optional app passcode with its 24-hour reset are open. [Android vault check](https://github.com/khonager/TipStroke/actions/runs/47107208243)
- **Measure long exports.** Android exported and checked a 20-minute, 24 fps MP4 in 61 seconds. This was a 192 × 108 held photo with a midpoint pose change. Sampled process memory peaked at 297.2 MiB from a 284.4 MiB start. The iPhone run and a full-resolution moving-video trial remain open. [Episode export check](https://github.com/khonager/TipStroke/actions/runs/47103720344)

## Next milestones

1. **Finish animation layering.** The development branch supports dragging timed overlays in Layers, undoing the reorder, and displaying each overlay’s visible interval. Split and transform keys act inside that interval. Comparing overlay order preserves the playhead. Moving an overlay’s visible interval follows the same source frame, with its timing and playhead restored together by Undo. Next, allow media to sit between paint layers.
2. **Close native feature gaps.** Verify brush, fill, selection, layer, gesture and gallery behavior against the originals. [Detailed parity checklist](FLUTTER_PARITY.md)
3. **Retire the original editor.** Confirm existing drawings and media survive migration and round trips. Verify installs and upgrades through Core and the existing TestFlight groups before switching away from the original.

<details>
<summary>Verification and changes in testing</summary>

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
