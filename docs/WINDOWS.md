# TipStroke Development on Windows x64

The windows-development branch packages the shared editor from 55a0a3ab,
the source for Android Development 0.1.3-dev.220653198. It retains the
Windows preview's executable name, publisher string and gallery location.
The release is unsigned. Extract the entire TipStroke-Windows-x64.zip and
open tipstroke.exe. Keep the DLLs and data folder beside the executable.
Compare Get-FileHash on the ZIP with the checksum from the same release.
TipStroke-build.json identifies the editor and package revisions. The full
Development version is also in the executable's file and product strings.
The fourth numeric Windows version component is the Windows workflow run
number, since a numeric resource component only holds 16 bits.

Select **Tools → Layer picker** and left-click a visible mark to switch layers.
A locked mark keeps the current layer and shows the lock.
Draw using the left mouse button. Pan using the right or middle button.
Use Ctrl and the wheel to zoom. Assign tablet shortcuts in Gestures and pen.
Pen pressure and tilt depend on your hardware and driver. For video and
audio features, install FFmpeg with libx264, ffprobe and ffplay on PATH.

To reproduce, use Flutter 3.50.1, PowerShell 7 and Visual Studio 2022 with
Desktop development with C++. Enable Developer Mode for plugin symlinks.
Run the preparation script from a clean checkout.

```powershell
./tools/windows/prepare.ps1 -Version 0.1.3-dev.220653198
Set-Location build/tipstroke
flutter test --no-pub test/windows_desktop_test.dart
flutter build windows --release --no-pub --build-name=0.1.3 --build-number=1 --dart-define=TIPSTROKE_INK_EXPERIMENTS=true
```

The [Windows workflow](../.github/workflows/windows.yml) also checks gallery
durability, export, gestures, the extracted app window, the x64 executable
and the editor revision before publishing a Development prerelease.
