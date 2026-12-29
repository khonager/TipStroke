# Flutter storage and upgrades

The mobile apps use the same Flutter gallery, settings and recording formats. On installation they do not scan the Kotlin or UIKit drawing directories, query their preferences or import their journals. Removing the conversion code does not delete original files on a device. The [archive](../legacy/README.md) records the source boundary.

## What to preserve in every update

- Keep application identifiers and signing identities stable. Upgrade in place over a Flutter build. Check projects, grouped drawings, page books, vault and Trash with their original IDs. Already converted projects such as `native-*` are ordinary Flutter projects.
- Keep the single-drawing Flutter upgrade and Flutter backup fallback. Verify an interrupted save and a backup-only drawing with media and drawing progress. Honor deletion records.
- Decode missing settings with defaults and preserve an explicit empty user choice. Ignore obsolete fields. When changing a saved field, add a fixture from the previous Flutter version and verify load, edit, save and reopen. Keep writes staged.
- Preserve editable `.tipstroke` exchange, frame holds and repeats, media and full-resolution tiles. Explicit package imports are independent of any previous installation.
- Load decoded historical progress in a Flutter project only for replay or export. Native-only Android `.tsr` commands can no longer be played. Package exchange preserves the sidecars. Flutter recordings remain playable.

## Verification

Run the [gallery](../test/gallery_store_test.dart), [launch](../test/app_launch_test.dart), [preferences](../test/brush_library_test.dart), [editable transfer](../test/gallery_transfer_test.dart) and [replay](../test/apple_progress_test.dart) tests. Check a fresh installation and an in-place Flutter upgrade on mobile. Check Android artifacts with [the APK verifier](../tools/check-flutter-apk.py). On Apple regenerate the project, build the Runner workspace and run the iPhone and iPad suites.

The previous audit and native recovery design are preserved in Git at `34493ed:docs/NATIVE_RETIREMENT.md`.
