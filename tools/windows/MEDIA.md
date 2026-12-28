# Windows x64 media tools

TipStroke launches `ffmpeg.exe`, `ffprobe.exe` and `ffplay.exe` as separate
programs in the app's `media` directory. Keep them together when extracting
the Windows ZIP. No system installation, PATH change or network access is
needed for encoding, probing or playback.

## Notices and corresponding source

The FFmpeg project and its contributors hold the copyright on
[FFmpeg 8.1.4](https://ffmpeg.org/). This build enables GPL components
including [VideoLAN x264](https://code.videolan.org/videolan/x264)
at b35605ace3ddf7c1a5d67a2eb553f034aef41d55. These executables are distributed
under the GNU General Public License, version 2 or later, without warranty.
See `COPYING.GPLv2`, `LICENSE.md`, `CREDITS`, `x264-COPYING.txt` and
`x264-AUTHORS.txt` in the notices directory. [SDL 2.32.10](https://libsdl.org/)
and [zlib 1.3.2](https://zlib.net/) carry their respective zlib licenses.
The notices directory includes their attribution and license files.

Download **TipStroke-Windows-media-source.zip** and its SHA-256 file from
the same [TipStroke Windows Development release](https://github.com/khonager/TipStroke/releases)
as the application. Match the `windows-v` tag to the version in
`TipStroke-build.json`. The source ZIP includes the original unmodified
archives, checksums, exact build script, configuration and notices for these
tools. The generic GitHub repository source download alone does not contain
the media sources. Redistributors should offer this matching media source ZIP
alongside the binaries and keep the notices intact.

## Rebuild on Ubuntu 24.04 x64

Extract the media source ZIP into a fresh directory. From that directory run

```sh
sudo apt-get update
sudo apt-get install -y --no-install-recommends build-essential \
  gcc-mingw-w64-x86-64-win32 binutils-mingw-w64-x86-64 mingw-w64-x86-64-dev \
  nasm pkg-config curl ca-certificates xz-utils zip unzip
sha256sum --strict -c SHA256SUMS
bash tools/windows/build-media.sh
```

The same script runs from a clean TipStroke repository checkout. In that
case it fetches the four pinned archives over HTTPS. When `archives/` exists
the build uses only that local directory. In both cases it verifies every
archive before extraction. It writes `build/win-media/media/` and a sibling
source ZIP and checksum. The build checks PE architecture, required codec
features and direct DLL imports. The release job must also exercise the
tools on native Windows with no system FFmpeg on PATH.

This configuration targets local RGBA frame streams, H.264 MP4 export,
video frame extraction, and TipStroke's audio editing and playback pipeline.
The x264 encoder uses the app's 8-bit YUV420P output format. The encoder
does not set the project's dimensions, frame rate, playback speed or duration.
The tools support a subset of upstream FFmpeg codecs and filters.
