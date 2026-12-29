# TipStroke for macOS

The `macos-development` branch packages the shared editor for Apple Silicon and Intel on macOS 13 or newer. Flutter 3.50.1 sets macOS 13 as the minimum for native Dart assets, including objective_c. The preview uses ad hoc signing. It has no Developer ID signature or Apple notarization. Gatekeeper may refuse the download. For local development, use a trusted source checkout on a Mac with Xcode, CocoaPods and Flutter 3.50.1. Run `./tipstroke macos` to prepare the app icon and launch.

The sandbox grants access to user-selected files and microphone input for recording. Finder opens a .tipstroke project by making a temporary copy for the gallery. Imports keep the original. Use the existing gallery and editor actions for other imports and exports. The single window requests an editor save before quitting. A pending edit can cancel the request.

## Verification

Run `./tipstroke test test/macos_desktop_test.dart` for mouse drawing, keyboard mapping, exit and save, local vault and a simulated Darwin picker round trip. The Mac job builds the release bundle, verifies both machine architectures, ad hoc signature, entitlements, hashes and source revision, launches the archived app, waits for its visible gallery, then opens an automatically generated empty project through Launch Services and checks both the mounted drawing surface and the unchanged original bytes. The verifier permits only the eight matching project and tip pack samples from the pinned shared editor. The signing identity and notarization status are recorded in the release metadata.

After opening the synthetic Finder project, the packaged-app test records a separate two-layer drawing, exports at 48 fps and checks all 12 H.264 frames with the bundled probe. Temporary recording and video files stay in the sandbox and are removed after the check.

On a physical Mac, draw with a mouse, undo with Command-Z and save a copy via the system picker. Reopen the copy from Finder. Check pen pressure and hover separately with a supported tablet and driver. Flutter can deliver external pen events as mouse events on macOS. Automated stylus tests only validate the events the editor receives.

For later Development releases update the workflow's VERSION and EDITOR together. Increment the Mac build for packaging corrections to the same editor revision. The release job checks the branch head and publishes a separate macos-v prerelease with the universal ZIP, SHA-256 and JSON metadata. It never updates the stable channel.
