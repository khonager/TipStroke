# TipStroke store checks

Run these checks against one candidate commit. The rolling Android APK can change independently of the branch being tested. Keep test projects disposable and use synthetic photos and recordings.

## Candidate record

Record the output of `git rev-parse HEAD`, the app version and build number, signing certificate fingerprint, checksums, test run links, device and OS versions and any accepted exceptions. Keep credentials and key files outside version control. Recheck the record after merging or rebuilding.

1. Run `./tipstroke test`. Run the [native exchange workflow](../.github/workflows/flutter-native-project-import.yml) on the same revision. The two fixture-dependent checks exercise an Android-written drawing and a recording returned by the Android importer.
2. Install the previous signed build. Create a named stack, a multi-page book, photo layers, a private project and a looping animation. Upgrade in place. Compare ink, names, order, timing, undo availability, gallery thumbnails and media access after relaunch.
3. On Android phone and tablet, iPhone and iPad, test finger, pen, pressure, fast pinch with the color picker, inside and outside transforms and the floating pan control. Rotate four ways with the timeline expanded, a temporary loop and large text. Check focus order and labels with TalkBack and VoiceOver.
4. Force a write failure on a test device. Check the latest ink stays visible. Cancel a copy, free space, retry and reopen. Repeat using an editable copy in Files and import it into a fresh gallery. Check the original and the copy separately. Interrupt a save and repeat after relaunch. Check that the warning accurately distinguishes recovery from a normal save.
5. Lock and unlock a private project while exporting. Cancel Files and Share, switch apps and restart. Inspect app-switcher previews, share destinations, logs and temporary storage. Confirm private files are absent outside the intended destination.
6. Crop and obscure a synthetic photo. Reopen an editable project and inspect hidden sources and replay. Confirm a separately exported PNG shows only intended pixels. Round-trip a named drawing stack with a book. Verify page and member order. Books are currently separate from ordinary drawing stacks in this archive.
7. Export an animation with a held frame and an odd canvas size. Check GIF repeat on and off, MP4 padding, sound sync and mute, PNG numbering and timing, first and last frame, colors and cancellation in an independent viewer.

## Android App Bundle

Use a private signing environment with the existing Gradle signing variables and an approved increasing version code. The GitHub APK release remains independent. For a Play build, run the following from the clean candidate with the pinned Flutter SDK, JDK, Android SDK, Python 3.11+ and readelf.

```sh
flutter build appbundle --release
bundle=build/app/outputs/bundle/release/app-release.aab
jarsigner -verify -verbose -certs "$bundle"
keytool -printcert -jarfile "$bundle"
python3 tools/check-play-bundle.py "$bundle"
```

Check the certificate against the expected upload identity and reject unsigned content. The script checks required files, 64-bit ELF LOAD alignment and prints the digest. Verify the [current target API](https://support.google.com/googleplay/android-developer/answer/11926878) and [16 KB requirements](https://developer.android.com/guide/practices/page-sizes). Use bundletool to validate the bundle and inspect delivered splits. Test on both 4 KB and 16 KB Android devices using the private test track. Confirm the Play signing identity and upgrade path before distributing to existing APK users.

## Apple archive

Review [submission requirements](https://developer.apple.com/news/upcoming-requirements/) and validate the signed archive in Xcode. Check the merged privacy report, SDK signatures, required-reason APIs, photo and biometric permission prompts and export compliance for the actual encryption shipped. Install and upgrade through TestFlight. Repeat the Files and Photos scenarios in the iOS UI tests on iPad and iPhone.

## Listing and privacy

Review [the in-app privacy text](../assets/privacy.txt) with the publisher. Add a verified contact and publish the approved policy on a public, stable, accessible page. Link it from the listings and verify access without sign-in. Reconcile local activity, logs, file export, platform backups and third-party SDK behavior with [Apple privacy disclosures](https://developer.apple.com/app-store/review/guidelines/#privacy) and [Google Play Data safety](https://support.google.com/googleplay/android-developer/answer/10144311). Confirm the support URL, sample artwork rights, current screenshots, content ratings and reviewer instructions. Include the steps to create a test project and open the timeline. Verify the microphone permission prompt, denial path and recording indicator. Check the FFmpegKit binary notices and source availability for each distribution.
