# TipStroke on Windows

Download **TipStroke-Windows-x64.zip** from the [Windows preview](https://github.com/khonager/TipStroke/releases/tag/windows-v0.1.2-preview.1). On 64-bit Windows, choose **Extract All** and open **tipstroke.exe**. Keep the DLLs and the data folder beside the executable. This preview is unsigned. If the Microsoft C++ runtime is missing, install [Microsoft’s x64 Visual C++ Redistributable](https://aka.ms/vs/17/release/vc_redist.x64.exe).

Draw with the left mouse button. Drag with the right or middle button to pan. Hold Ctrl and scroll to zoom. For tablet express keys that send keyboard shortcuts, use **Settings → Gestures and pen → Assign tablet button**. Pressure and tilt depend on the driver and device.

The gallery lives in the current Windows user's application support folder. Export a .tipstroke copy before moving to another computer. The vault uses an app passcode. Video frame decoding and MP4 export require ffmpeg and ffprobe on PATH, with libx264 support for export.

## Build from source

Use the Windows release tag or the windows-desktop branch. Install Flutter 3.50.1, Visual Studio 2022 with Desktop development with C++, and PowerShell 7. Enable Developer Mode for plugin symlinks. From the repository root in a clean checkout, run these commands.

```powershell
./tools/windows/prepare.ps1
Set-Location build/tipstroke
flutter test test/windows_desktop_test.dart
flutter build windows --release
```

The preparation script generates the Windows runner and copies the shared editor into a disposable build directory. Use a fresh build directory after changing the shared source. Distribute the entire build/windows/x64/runner/Release directory. The [Windows workflow](../.github/workflows/windows.yml) runs additional editor and storage tests and checks that the extracted package opens a responsive window.
