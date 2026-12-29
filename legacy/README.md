# Archive of the original editors

The Flutter app lives at the repository root. Android and Apple app targets do not compile these folders. The last integrated mobile builds can be reconstructed from Git revision `34493ed`.

- `core`, `drawing-android` and `paint` hold the Kotlin models, renderer, replay reader and original tests. Run `./tipstroke legacy-test` explicitly for reference work.
- `apple` contains the retired UIKit editor and its original unit tests. It has no target in the current Xcode project.
- The standalone interoperability workflow remains available by manual dispatch for historical package comparisons.

See [Flutter storage and upgrades](../docs/NATIVE_RETIREMENT.md) for what the current app supports.
