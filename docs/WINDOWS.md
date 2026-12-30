# TipStroke Development on Windows x64

The windows-development branch packages the shared editor from d5228d19,
the source for Android Development 0.1.4-dev.220800385. It retains the
Windows preview's executable name, publisher string and gallery location.
The release is unsigned. Extract the entire TipStroke-Windows-x64.zip and
open tipstroke.exe. Keep the DLLs, data and media folders beside the executable.
Compare Get-FileHash on the ZIP with the checksum from the same release.
TipStroke-build.json identifies the editor and package revisions. The full
Development version is also in the executable's file and product strings.
The fourth numeric Windows version component is the Windows workflow run
number, since a numeric resource component only holds 16 bits.

For a drawing timeline, open **Export → Sprite sheet** to preview the PNG grid. Enable **Include timing JSON** to reimport holds and repeat sections with **Import → Sprite sheet** in the gallery. Keep .tipstroke for the original layers.

Select **Tools → Layer picker** and left-click a visible mark to switch layers.
A locked mark keeps the current layer and shows the lock.
Draw using the left mouse button. Pan using the right or middle button.
Use Ctrl and the wheel to zoom.

## Adaptive Hybrid

Use **New drawing → Page layout → Adaptive Hybrid** to try bounded wet paint. Scalable lines are redrawn at export density. Watercolor retains its working detail and can look softer on enlargement. Older builds do not list these separate projects.

## Pen and tablet buttons

In Settings → Gestures and pen, open **Assign tablet button**. Hold a side
button and tap the capture area. Choose the action shown for that signal.
Repeat with the other button. Try each over an existing mark, then turn the
pen around if it has a separate eraser. **Eraser end** can erase temporarily,
use the selected tool or ignore contact. Reopen the drawing to check the
assignments. Disable a pen shortcut or remove a learned binding to reset it.

The Windows Ink path in Flutter 3.50.1 reports pressure, hover location,
a barrel flag and an eraser flag. Side buttons can require contact. A separate
inversion flag identifies the eraser end and takes precedence over the second
button. Windows tilt axes are unavailable on this Flutter path. If both Ugee
buttons produce the same signal, or neither registers, configure distinct
shortcuts (for example Ctrl+F9 and Ctrl+F10) in the driver, then learn them
here. A learned key or mouse click also affects a real keyboard or mouse
sending the same input. Right and middle clicks pan until assigned. Primary
click stays available for drawing. Bindings are local to the editor.

## Media tools

MP4 export, video
import and audio playback use [bundled media tools](../tools/windows/MEDIA.md).
No system codec installation or PATH change is required. Keep the complete
ZIP contents when upgrading. The separate media source ZIP is for rebuilding
or redistributing the tools.

In Drawing progress, Full at 4× preserves each recorded step at 48 fps. Full
at 5× uses 60 fps. Playback can coalesce late previews into the latest complete
state. The selected export resolution, step sequence and holds stay independent
of the display and preview workload.

To reproduce, use Flutter 3.50.1, PowerShell 7 and Visual Studio 2022 with
Desktop development with C++. Enable Developer Mode for plugin symlinks.
Run the preparation script from a clean checkout.

```powershell
./tools/windows/prepare.ps1 -Version 0.1.4-dev.220800385
Set-Location build/tipstroke
flutter test --no-pub test/windows_desktop_test.dart
flutter build windows --release --no-pub --build-name=0.1.4 --build-number=1 --dart-define=TIPSTROKE_INK_EXPERIMENTS=true
```

Build the matching media directory separately following MEDIA.md and copy it to
the Release directory alongside tipstroke.exe. The [Windows workflow](../.github/workflows/windows.yml) also checks gallery
durability, export, gestures, the extracted app window, the x64 executable
and the editor revision before publishing a Development prerelease.
