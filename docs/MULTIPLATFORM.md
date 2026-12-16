# Shared mobile editor

New development on this branch uses a single Dart editor for Android and iOS. Both use the same brush engine, project storage and gallery. Existing native drawings migrate into the gallery on launch. Linux has a native Flutter runner. Pantheon also runs the Android package. See the [migration build](FLUTTER_LAB.md).

## Platform integration

Android launches the Flutter stylus activity through the existing launcher component. Compatibility sources under `android/app/src/compat` read historical recordings. iOS presents a Flutter view controller as its scene root and links TipStrokeCore for legacy document conversion and replay. Native plugins handle stylus commands, media and system file integration. See [project storage](PROJECT_FORMAT.md) for the upgrade path.
