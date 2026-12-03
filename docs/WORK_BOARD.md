# TipStroke work board

**Goal** · Make Flutter the everyday editor on Android, iPhone and iPad, with existing artwork still editable. Linux uses the Android app.

**Last updated** · 3 December 2026. **Android** · Core verified the .33 → .34 upgrade. **Apple** · TestFlight 0.1.1 (65) is the last confirmed build. The .34 delivery check is running. The .35 candidate bundles the gallery redesign, playback navigation and timed media overlays.

### In progress

| Work | Latest result | What closes it |
| --- | --- | --- |
| Verify .34 in Core and TestFlight | Signed .34 is published on GitHub. All four Android comparison runs, native editable-copy, mobile codec and iPhone checks passed. | Core installed .34 over .33 through the version picker. The iPad test timed out saving a GIF to Photos. A fresh run watches authorization through export completion. TestFlight delivery waits for that result. |
| Keep long animations practical | The shared editor uses timed clips and transform keys. A regression covers a 20-minute still with two keys. Android passed a synthetic reproduction of the 19.17-second seek into an audio tail. | Verify disk-based export and reopen for editable projects and finished movies, then assess memory across a full-length production. |
| Next bundle regression | All 439 shared regressions passed, including gallery layout, photo scale and editable media round trips. Editable package export now streams media to disk. A separate regression covers importing video over 512 MiB and the 2 GiB interchange limit. | Android saved a real movie through Files and its bytes matched the source. The mobile codec checks passed on both hosts. Both mobile hosts reopened a saved 20-minute video and sought across its 28,800 frames. Verify the Apple Files picker and a moving PNG over that movie. |

**Live release checks** · [Android build and comparison](https://github.com/khonager/TipStroke/actions/runs/47092881685) · [Core picker upgrade](https://github.com/khonager/TipStroke/actions/runs/47098209660) · [iPhone and iPad](https://github.com/khonager/TipStroke/actions/runs/47100224796) · [TestFlight delivery](https://github.com/khonager/TipStroke/actions/runs/47100257787) · [.35 signed Android build](https://github.com/khonager/TipStroke/actions/runs/47100630613) · [.35 Core upgrade](https://github.com/khonager/TipStroke/actions/runs/47100630663) · [.35 Apple checks](https://github.com/khonager/TipStroke/actions/runs/47100630276) · [Mobile movie export](https://github.com/khonager/TipStroke/actions/runs/47096768352) · [20-minute video seeks](https://github.com/khonager/TipStroke/actions/runs/47098263060) · [Moving overlay over video](https://github.com/khonager/TipStroke/actions/runs/47099716031) · [Apple Files export](https://github.com/khonager/TipStroke/actions/runs/47098423563)

### Implemented and awaiting release

| Bundle | Changes |
| --- | --- |
| .34 candidate | Brush-tip previews, removal of duplicate pixel tools from the pen picker, an onion-skin tile fix and touch placement of animation transform keys. |
| .35 candidate | Masonry gallery with proportional previews and full inspection for extreme shapes. Pan and pinch during timeline playback. Add timed media from Layers and set a still image’s visible duration. Expand transform placement and preview the result with paint and other active clips before saving a key. |

### Next milestones

1. **Animation layers.** Independently timed PNG, GIF and movie overlays now have stacking order, splits, transform keys and visibility controls in Layers. Shared tests cover actual composited pixels, undo, gaps and editable round trips. Verify moving overlays on both mobile hosts and support positioning media among paint layers.
2. **Close native feature gaps.** Compare the remaining brush, fill, selection, layer, gesture and gallery workflows against the originals. The detailed checklist records each area and its acceptance checks. [Native parity checklist](FLUTTER_PARITY.md)
3. **Private gallery vault.** Project storage and restore tests are in place. The access gesture, authentication, optional in-app passcode and its 24-hour recovery flow are still open. Keep the distinction between device credentials and the app passcode.
4. **Retire the original editor.** Verify migration of existing drawings, media and editable exports, then verify installable Android and Apple releases before switching away from the legacy editor.

### Device checks that can wait

Physical stylus tilt and pressure, palm rejection, and perceived latency on the Galaxy S25 and tablet still need hands-on confirmation. Cloud tests cover replayed pen samples, saved pixels and emulator or simulator behavior. No device check is currently assigned to you.

### How this stays current

Update the board during normal development when a milestone changes, a release reaches testers, or a blocker changes what can ship. The linked jobs show the running CI status directly. Board updates are bundled with development and use no scheduled Codex task.
