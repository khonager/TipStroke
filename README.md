# TipStroke

TipStroke is a local-first raster drawing app. Android, iPhone, iPad and native Linux use one Flutter gallery and editor. See the [migration build and device checks](docs/FLUTTER_LAB.md).

[Work board](docs/WORK_BOARD.md) · [Editable strokes progress and next task](docs/EDITABLE_STROKES.md)

[![Get it on Obtainium](https://img.shields.io/badge/Get_it_on-Obtainium-5c2d91?logo=android&logoColor=white)](https://apps.obtainium.imranr.dev/redirect?r=obtainium://add/https://github.com/khonager/TipStroke)

The current milestone is a local drawing library with editable layered canvases. Stylus input draws on the selected paint layer; configurable finger gestures can navigate, smudge, pick color, undo, redo, or do nothing. Image layers retain their original source pixels while scale, opacity, and a non-destructive erase mask remain editable. Rectangular selections can constrain drawing or erasing on either layer type.

## Screenshots

Development captures of the shared editor. The watercolor screenshot is an earlier Hybrid prototype, not a feature-complete stable canvas.

<img src="docs/screenshots/tipstroke-canvas-color.webp" alt="Development phone editor: canvas background color picker" width="360">

*Development phone editor: canvas background color picker.*

![Development phone editor: layer blend mode comparison with a sample landscape](docs/screenshots/tipstroke-blend-modes.webp)

*Development phone editor: layer blend mode comparison with a sample landscape.*

![Earlier experimental Hybrid canvas: watercolor wash test](docs/screenshots/tipstroke-hybrid-wash.webp)

*Earlier experimental Hybrid canvas: watercolor wash test.*

## Run from the repository root

Use Flutter 3.50.1. On NixOS, enter `nix develop` first for Flutter, JDK 17 and Linux build dependencies.

```sh
flutter pub get
flutter run
```

Use `flutter devices` and `flutter run -d <device-id>` to choose a target. Run `flutter test` for the shared suite. The entry point is [lib/main.dart](lib/main.dart). [Original editor sources](legacy/README.md) are archived separately.

## Install

For tablet testing, use the signed [Android dev build](https://github.com/khonager/TipStroke/releases/tag/dev) or the current TestFlight build on iOS.

Tap **Get it on Obtainium** above on an Android device to add TipStroke from its [GitHub releases](https://github.com/khonager/TipStroke/releases). Obtainium will then install new signed APKs as releases are published. You can also download the latest APK directly from the releases page.

## Try a sample

Open the **Samples** stack in Drawings to try [all eight editable projects](docs/SAMPLE_DRAWINGS.md). Adjust manga screentones, edit an SVG path, or animate a paper plane over real ISS footage. Samples can change with app updates. Choose **Save a copy** from a drawing’s menu to keep it and your edits.

## Editing an existing drawing

Flutter updates preserve existing projects, including previously converted copies in Drawings, Trash and the vault. To import an editable file, use **Import → TipStroke project**. The app leaves earlier native installations' drawings untouched. Playback of historical Android recordings available only as `.tsr` has been retired.

An editable `.tipstroke` export from the selection toolbar preserves the selected drawings' organization, including stack names and drawing order.

Use **Import → Photo** to start a canvas with a paint layer above the photo. **GIF or video** starts a canvas with the clip attached. **Settings → Gestures and pen** opens the same controls you can use while drawing.

To reposition a selection, drag it, lift, and try another position. Tap the canvas, tap **Select** again, or choose another drawing tool to place it. One undo restores the entire move. [Shared editor controls and migration notes](docs/FLUTTER_LAB.md)

## Tip Studio

Open **Library → Create tip** to start with a continuous line, or choose
**Duplicate and edit** on an existing tip. Draw on the test pad while you
adjust the brush. **Advanced** reveals more settings. **Advanced only**
shows just those controls. Pin the sliders you use most to Quick Adjust.
See [Tip Studio](docs/BRUSH_LIBRARY.md#tip-studio-in-the-shared-editor)
for texture placement, saving variants and [brush examples](docs/BRUSH_ENGINE.md).

## Linux

Run `nix develop` and then `./tipstroke linux` for the native Flutter app. To launch with Flutter directly, run `flutter run -d linux` at the repository root. Tablet pen buttons and express keys can be assigned in **Settings → Gestures and pen**.

### Pantheon

Pantheon runs the signed Android APK with an Android emulator and a resizable scrcpy window. Choose the channel you want on x86_64 Linux with KVM access.

```sh
nix run github:khonager/pantheon#tipstroke           # stable channel
nix run github:khonager/pantheon#tipstroke-unstable  # development channel
```

Each installation keeps its emulator and drawings on disk. [Linux installation and updates](docs/LINUX.md)

## iPhone and iPad

Android, iPhone and iPad open the same Flutter gallery and drawing editor on this branch. The iOS app supports iOS/iPadOS 16 and later. Use a `.tipstroke` package to transfer artwork between installations.

The GitHub Actions embedded-editor workflow runs the app on an iPhone simulator and archives it for iPhone and iPad. A physical installation requires Apple signing. [iOS setup and TestFlight](docs/IOS.md)

## Build

Install Flutter 3.50.1 and JDK 17. For Android, set `ANDROID_HOME` or `ANDROID_SDK_ROOT`, or create `android/local.properties` containing `sdk.dir=/path/to/Android/Sdk`. The [reference editor](docs/NATIVE_RETIREMENT.md) uses NDK `28.2.13676358` and CMake `3.22.1` for native eraser tests. Accept the SDK licenses so Gradle can install missing components.

```sh
./tipstroke build           # Android debug APK with the shared editor
./tipstroke install         # install it on a connected Android device
./tipstroke emulator-setup  # create the Android tablet emulator once
./tipstroke laptop          # build and run the APK in the emulator
./tipstroke test            # shared Flutter tests
./tipstroke legacy-test     # isolated Kotlin compatibility tests
./tipstroke check           # tests, lint and Android build
./tipstroke brushes         # native brush comparisons on a connected device
./tipstroke ios             # macOS simulator build with the shared editor
./tipstroke ios-test        # macOS tests on iPhone and iPad simulators
```

For a USB install, enable USB debugging and confirm the device appears in `adb devices`. Debug builds use `dev.tipstroke.app.debug` and have their own local gallery. The built APK is at `build/app/outputs/flutter-apk/app-debug.apk`.

The laptop launcher runs the same Android app in a resizable scrcpy window. Set `TIPSTROKE_EMULATOR_WINDOW=tablet` to use the emulator's own window. Pen pressure and tilt depend on what the host and emulator pass to Android.

The iOS commands use Xcode, CocoaPods and `ios/Runner.xcworkspace` on macOS. [Shared-editor architecture](docs/MULTIPLATFORM.md)

### GitHub releases

Android CI runs Flutter tests separately from the debug APK build on pull requests and pushes to `stable` and `unstable`. Numbered stable releases require the shared test suite to pass. Development builds can ship with failing tests. Check Android CI for results. Each push to `unstable` independently builds, lints, verifies and publishes a signed `TipStroke-dev.apk` to the rolling [dev prerelease](https://github.com/khonager/TipStroke/releases/tag/dev). Dev builds need no version edit or tag. They use the same signing key and package ID as stable builds, with an automatically increasing internal Android version code.

To publish a numbered stable release from `stable`:

1. Update the version before the `+` in `pubspec.yaml`.
2. Create a signed Android keystore and add these GitHub Actions repository secrets: `TIPSTROKE_SIGNING_KEY` (the keystore encoded with `base64 -w 0`), `TIPSTROKE_KEYSTORE_PASSWORD`, `TIPSTROKE_KEY_ALIAS`, and `TIPSTROKE_KEY_PASSWORD`.
3. Push a tag on `stable` matching the version name, such as `v0.1.0`.

The release workflow tests and lints the project, verifies the APK signature, and attaches `TipStroke-vX.Y.Z.apk` plus its SHA-256 checksum to a GitHub release. Keep the keystore and its passwords backed up: Android will not install an update signed with a different key over an existing installation.

Obtainium users who want dev builds need to include prereleases and filter APK
asset names to `^TipStroke-dev\.apk$` to exclude Linux packaging artifacts. For a rolling release with the same `dev` tag, enable **Use latest asset upload as release date** and **Use release date as version string** so replacing the APK is detected as an update.

## Layers and images in the original Android editor

Open **Layers** in the top bar. Add paint layers with **+ Paint** or use **+ Image** to choose any raster format Android can decode on the device. Layer order, visibility, and opacity are editable. Select an image and tap **Move & resize on canvas**: drag to move, pinch to resize, and twist to rotate it. Choose **Eraser** to hide image pixels through a source-resolution mask; the imported file remains untouched. Imported images use a persisted document URI as the authoritative original and store transforms and masks separately, so scaling down and back to 100% does not resample or discard the original pixels.

Tap **Select**, choose **Lasso** or **Rectangle**, and draw with a finger or stylus to constrain edits on the current paint or image layer. On paint layers, choose **Move** and drag to reposition only the selected pixels; the move is undoable. **Adjust** beside the tip tools opens a compact Tip Studio with hardness, pressure-size, pressure-opacity, and speed-taper controls. TipStroke remembers size, opacity, and tuning separately for every tip and for the eraser.

Stylus side buttons are configurable in Settings. By default, the primary button switches between the current tip and eraser, and the secondary button undoes. TipStroke accepts standard Android stylus events plus the Page Up/Page Down key events reported by Xiaomi Smart Pen 2 on Pad 6; short presses are intended because the system may reserve Xiaomi long-press shortcuts.

Pencil and Ink use TipStroke-owned Jetpack Ink 1.1 custom families. Pencil combines pressure, tilt, barrel orientation, speed taper, and clustered procedural paper tooth; Ink uses a smooth pressure nib with pointed entry and exit tapers. Airbrush joins its pressure-sized samples into one native raster silhouette and blurs that mask once, matching the soft eraser technique without stacked translucent outlines. Its wet preview and sparse-tile commit share the same painter.

On Android 14+, **Tips → Jetpack Ink** offers Round, Stamp, Graphite, and Soft
comparison brushes alongside the existing custom tips. **Create tip** lets you
choose Custom tip or Jetpack Ink tip; Ink Studio includes a native drawing pad
and shape, texture, flow, pressure, and tilt controls. Large Ink marks can still
pause at pen-up during raster tile completion. See [Brush library](docs/BRUSH_LIBRARY.md)
for the controls and supported features. iOS integration follows separately.

## Gallery, export, and gestures

TipStroke starts in **Your drawings**. Create a named canvas up to 8192×8192, or reopen a local project with its paint tiles, image sources, transforms, layer ordering, and opacity intact. Projects autosave every 30 seconds, when the app backgrounds, and before returning to the gallery.

In **Gallery options → Drawing info**, select the fields shown on your cards. Name and date start on. Content, file size, layer count, dimensions and frame or page count are optional. **Empty** means the saved project has no artwork or media on any page or frame. **Hidden artwork** flags paint or photos on hidden layers, even when the preview looks blank. Unreadable projects are marked **Unknown**. File size includes project media, backups and progress files. Choose **Sort and group → File size** to put the largest projects first.

**Year in review → Artwork → Project details** shows the current size, layers and empty project count for drawings created in the selected year. Tip strokes are counted locally by year. The gallery collects no new stroke history or session timing.

While dragging in **Reorder**, the cards move aside to show the landing position. The checkmark saves the new order. Cancel restores the original.

Long-press a drawing or stack and drag it to reorder the gallery. Drop a drawing in the center of another drawing to create a stack, or in the center of an existing stack to add it. Open a stack to reorder its drawings, rename it, move drawings back out, or unstack everything. Gallery organization is local metadata and never rewrites the drawing packages.

Use **Export** in the editor to save PNG, JPEG, or WebP at canvas size, 50%, or 25%. PNG and WebP can preserve a transparent background; JPEG always composites onto white.

Screen orientation follows the device settings by default. Turn on **Settings → Gestures and pen → Rotate in TipStroke** to rotate the editor controls even when system auto-rotate is off. **Canvas actions → Lock screen rotation** temporarily holds the current view. The two-finger canvas rotation setting is independent.

Open **Settings** from the gallery to assign one-finger drag/hold and two-/three-finger taps. One-finger actions include canvas navigation, tile-local smudging, and color picking; tap actions include undo, redo, or disabled. Hold delay, smudge strength, and canvas rotation lock are configurable and stored locally.

See [architecture](docs/ARCHITECTURE.md), [input behavior](docs/INPUT.md), and the [reference-device checklist](docs/TESTING.md).

### Create and share tips (Android)

Open the **Tips** grid icon on the canvas to select tips, manage favorites, or create a
new tip from shape and grain sources. Import images or draw your own sources,
then tune spacing, scatter, rotation, flow, pressure, tilt, taper, and color dynamics
in Tip Studio's native drawing pad. Favorite icons show the actual stroke; hover
with a stylus or hold an icon to see its name. Slider endpoints preview minimum
and maximum settings. Save, duplicate, export, and share `.tipbrush`
files with their textures included.

Tip preview icons use the selected drawing color and update when it changes.
Light and dark colors use contrasting neutral preview backgrounds.
The favorites bar never scrolls: its capacity follows the available screen space.
The full library stays one tap away. Public publishing and community rankings are
not connected. See [Tip library](docs/BRUSH_LIBRARY.md) for supported controls and
format details.

On Android, choose **Image / GIF / video** in the gallery to make a canvas from
media. Images use their oriented pixel dimensions. GIFs and videos stay as one
local source file. Video plays through Android's native player at its original
speed. Scrub, choose **Add drawing here**, and set how long each drawing holds.
Drawing FPS sets the drawing grid without changing video speed or existing timings.
Export smooth video with held drawings, or sample the video at drawing FPS; both
keep the source duration. MP4 is silent. GIF and PNG-sequence export are also available.
Import supports 16 megapixels and 512 MiB per source (32 MiB for GIF). Projects
support 10,000 authored drawings; export supports 36,000 output frames.


For longer Android animations, inactive drawings now move to private disk storage
instead of keeping every edited frame in RAM. Use animation frames / **Add drawing
here** for time; the layer limit applies to the layer stack, not the number of
drawings. Three minutes at 12 drawing FPS is 2,160 drawings. Undo history outside
the active/onion-skin range is released when those drawings move out of memory.

Use **Resize → Reduce resolution** to scale the whole drawing, including animation
frames, to 50% or 25% per side. Layers remain separate and timing stays unchanged.
Half-size dimensions need roughly a quarter of the raster pixels and increase the
canvas's layer allowance (up to 64). This permanently removes pixel detail and
clears undo history; export a `.tipstroke` copy first to keep the original.
Image/video source files retain their quality. Tablet playback/export performance
still depends on the artwork and device.

### Video and audio in the timeline

To repeat a section of a drawn animation, hold the first frame, then hold the last. Tap **Repeat** above the frames, choose the total number of passes and confirm. Choose one pass to clear it. A section plays its original frames with their holds, so editing one changes every pass. Audio stays in place. Source-timed video keeps its own timing.

**Canvas actions → Video clips** opens the bottom timeline or imports the first clip. Tap a clip in **Layers** to select it in the timeline. Tap the waveform to switch between **Drawing
frames**, **Video clips** and **Audio clips**. Use **Record audio** or **Import
audio** to add a sound at the playhead. On narrow screens these actions are also
in the three-dot menu. Recording continues past the last drawing until you stop.
Changing a drawing hold keeps sound at its original time.

Tap a clip, scrub to the cut and tap **Split**. Drag an edge to trim. Hold the
middle and drag to move, or hold and release to select more clips by tapping.
Pinch to zoom. The number at the playhead lets you choose between overlapping
clips. A checkmark or a finger tap on the canvas returns to drawing.

The clip menu includes volume, fades, speed, reverse, mute, replacement and
reset. **Extract audio** makes the sound independent and mutes the original
video. Video clips on the main track need a free interval to move into.
Separate sounds can overlap freely. To fine-tune a video cut, pause mid-drag and move ten logical pixels per source frame. Pull away from the handle to reduce sensitivity. **Append drawing after media** adds time at the end. In **Drawing frames**, tap the FPS number to match the video rate and tap a drawing to reveal its hold handle.

Choose **Import and keyframes** to add media or edit the selected clip.
Use **Set transform key** at two different times to animate position, scale,
rotation and opacity. Tap a key to edit it. Use **Crossfade** to blend adjacent
clips. Drawing overlays keep their times when clips move.

Saves and `.tipstroke` packages include the sources, cuts, keyframes, and
transitions. Animation MP4 exports include unmuted sound within the animation.
GIF, PNG sequences and drawing progress exports remain silent. The shared editor uses the same clip timeline on Android and iOS. Edited
previews decode on a worker and may drop frames on slower devices without
changing timeline speed or exported timing.
