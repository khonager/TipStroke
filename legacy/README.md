# Original editor and compatibility tests

The app starts in [lib/main.dart](../lib/main.dart). Keep new features and editor tests in the root Flutter project.

- `core` supplies shared historical document and brush types for Android replay and the Apple compatibility framework.
- `drawing-android` and `paint` preserve the original editor for reference tests. The Flutter app does not depend on these modules.
- The reference tests compile the same replay sources as the Android host and read the frozen fixtures under `test/fixtures/recording`.

Run `./tipstroke legacy-test` from the repository root. See the [retirement plan](../docs/NATIVE_RETIREMENT.md) before deleting reference sources.
