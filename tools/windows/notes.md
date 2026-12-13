Windows x64 preview based on TipStroke v0.1.2.

### Install
1. Download **TipStroke-Windows-x64.zip** below and choose **Extract All**.
2. Open **tipstroke.exe** from the extracted folder. Keep the DLLs and data folder alongside it.

This preview is unsigned. If Windows reports a missing Visual C++ runtime, install [Microsoft’s x64 Redistributable](https://aka.ms/vs/17/release/vc_redist.x64.exe).

### Drawing
Draw with the left mouse button, pan with the right or middle button, and zoom with Ctrl + scroll. Tablet keys mapped to keyboard shortcuts can be assigned in **Settings → Gestures and pen**.

Physical pen pressure and tilt have not been tested. Video frame decoding and MP4 export require FFmpeg and ffprobe on PATH, with libx264 support for export.

### Verification
[All 40 tests passed on Windows Server 2022](https://github.com/khonager/TipStroke/actions/runs/49165732978), including a mouse stroke saved on exit and read back from disk. The extracted release opened a responsive window. To verify the ZIP, compare the output of `Get-FileHash .\TipStroke-Windows-x64.zip` with the attached SHA-256 file.
