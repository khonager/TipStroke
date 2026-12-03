# TipStroke work board

**Goal** · Make Flutter the everyday editor on Android, iPhone and iPad, with existing artwork still editable. Linux uses the Android app.

**Last updated** · 3 December 2026. **Android** · Core verified the .33 → .34 upgrade. **Apple** · TestFlight 0.1.1 (65) is the last confirmed build. The .34 delivery check is running. The .35 candidate bundles the gallery redesign, playback navigation and timed media overlays.

### In progress

| Work | Latest result | What closes it |
| --- | --- | --- |
| Private drawings | All 440 shared tests passed. The vault test checks moving and restoring a drawing and relocking its open editor with simulated authentication. | The emulator accepted the device PIN during the vault flow. A second automation service then prevented inspection of the private gallery. The [corrected Android check](https://github.com/khonager/TipStroke/actions/runs/47107208243) uses the same service throughout PIN entry and verification. Apple authentication and separate app passcode recovery remain open. |
| Verify .34 in Core and TestFlight | Signed .34 is published on GitHub. All four Android comparison runs, native editable-copy, mobile codec and iPhone checks passed. | Core installed .34 over .33 through the version picker. The iPad test timed out saving a GIF to Photos. A fresh run watches authorization through export completion. TestFlight delivery waits for that result. |
| Keep long animations practical | The shared editor uses timed clips and transform keys. On the development branch, a held photo reuses its displayed image across timeline seeks. A canvas test checks the actual image and pixel color near both ends of a 20-minute hold. Android passed a synthetic reproduction of the 19.17-second seek into an audio tail. | The Android emulator exported all 28,800 frames of a 20-minute 192 × 108 MP4 with a held photo and a midpoint pose change. Export and verification took 61 seconds. Process memory rose from 284.4 MiB at the start to a sampled peak of 297.2 MiB. The [iPhone run](https://github.com/khonager/TipStroke/actions/runs/47103720344) is pending. A full-resolution episode with moving video remains to be measured. |
| Verify .35 | All 439 shared regressions passed, including gallery layout, photo scale and editable media round trips. Editable package export now streams media to disk. A separate regression covers importing video over 512 MiB and the 2 GiB interchange limit. | Android saved a real movie through Files and its bytes matched the source. The mobile codec checks passed on both hosts. Both mobile hosts reopened a saved 20-minute video and sought across its 28,800 frames. Android and iPhone also passed the moving PNG overlay check. The signed Android build passed its upgrade test, including reopening both generations of saved artwork on a 320-pixel-wide emulator. The four editor comparison runs are underway. The iPhone simulator saved an editable project through Files, and the exported archive passed its integrity check. The iPad and signed .35 delivery checks are pending. |

**Live release checks** · [Android build and comparison](https://github.com/khonager/TipStroke/actions/runs/47092881685) · [Core picker upgrade](https://github.com/khonager/TipStroke/actions/runs/47098209660) · [iPhone and iPad](https://github.com/khonager/TipStroke/actions/runs/47100224796) · [TestFlight delivery](https://github.com/khonager/TipStroke/actions/runs/47100257787) · [.35 signed Android build](https://github.com/khonager/TipStroke/actions/runs/47104006173) · [.35 Core upgrade](https://github.com/khonager/TipStroke/actions/runs/47100630663) · [.35 Android and iPhone media round trip](https://github.com/khonager/TipStroke/actions/runs/47100630350) · [.35 Apple checks](https://github.com/khonager/TipStroke/actions/runs/47100630276) · [Mobile movie export](https://github.com/khonager/TipStroke/actions/runs/47096768352) · [20-minute video seeks](https://github.com/khonager/TipStroke/actions/runs/47098263060) · [Moving overlay over video](https://github.com/khonager/TipStroke/actions/runs/47099716031) · [Apple Files export](https://github.com/khonager/TipStroke/actions/runs/47098423563)

### Implemented and awaiting release

| Bundle | Changes |
| --- | --- |
| .34 candidate | Brush-tip previews, removal of duplicate pixel tools from the pen picker, an onion-skin tile fix and touch placement of animation transform keys. |
| .35 candidate | Masonry gallery with proportional previews and full inspection for extreme shapes. Pan and pinch during timeline playback. Add timed media from Layers and set a still image’s visible duration. Expand transform placement and preview the result with paint and other active clips before saving a key. |
| Development after .35 | Layers shows each timed overlay’s visible interval and supports drag reordering. Split and transform keys act only inside the selected clip. Outside its interval, Go to clip returns to its start. Held stills reuse rendered pixels during playback and MP4 export. PNG sequences write directly into the ZIP file, retaining one encoded frame and preserving numbering and exposure timing. |

### Next milestones

1. **Animation layers.** Independently timed PNG, GIF and movie overlays now have stacking order, splits, transform keys and visibility controls in Layers. Shared tests cover actual composited pixels, undo, gaps and editable round trips. Both mobile hosts passed the moving overlay check. On the development branch, drag a timed overlay by its handle in Layers to change stacking order. Undo restores its previous position. Raising, lowering or selecting a visible overlay keeps the current frame in view. Next, support positioning media among paint layers.
2. **Close native feature gaps.** Compare the remaining brush, fill, selection, layer, gesture and gallery workflows against the originals. The detailed checklist records each area and its acceptance checks. [Native parity checklist](FLUTTER_PARITY.md)
3. **Private gallery vault.** On the development branch, pull down and hold in Drawings to open the vault with device authentication. A shared test exercises moving and restoring a drawing, opening its editor, and locking it again when the app loses focus. Verify the native prompts on mobile. The optional separate app passcode and its 24-hour recovery are still open.
4. **Retire the original editor.** Verify migration of existing drawings, media and editable exports, then verify installable Android and Apple releases before switching away from the legacy editor.

### Canvas gestures to review

Two fingers can pan and zoom during animation playback. Two operations still block canvas touches while work finishes: a blocking fill and committing a photo change. While drawing a rectangular or elliptical selection, an extra finger modifies the selection. During an active pen stroke, touch can modify a held shape or be ignored by palm rejection. These cases are separate from the playback fix.

### Device checks that can wait

Physical stylus tilt and pressure, palm rejection, and perceived latency on the Galaxy S25 and tablet still need hands-on confirmation. Cloud tests cover replayed pen samples, saved pixels and emulator or simulator behavior. No device check is currently assigned to you.

### How this stays current

Update the board during normal development when a milestone changes, a release reaches testers, or a blocker changes what can ship. The linked jobs show the running CI status directly. Board updates are bundled with development and use no scheduled Codex task.
