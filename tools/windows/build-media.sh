#!/usr/bin/env bash
# Build the three independent Windows media tools. See MEDIA.md.
set -euo pipefail
export LC_ALL=C
root=$(cd "$(dirname "$0")/../.." && pwd)
out="$root/build/win-media"
if [[ -e "$out" ]]; then
    echo "Use a clean build directory. Already exists at $out" >&2
    exit 1
fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
src="$work/source"
prefix="$work/prefix"
stage="$work/output"
media="$stage/media"
notes="$media/notices"
mkdir -p "$src"/{archives,tools/windows} "$prefix"/{include,lib} "$notes"
cp "$root"/tools/windows/{build-media.sh,MEDIA.md} "$src/tools/windows/"

# Rebuilding from the source ZIP uses its local inputs, with the same pins.
fetch() {
    local url=$1 digest=$2 name=${1##*/}
    if [[ -d "$root/archives" ]]; then
        cp "$root/archives/$name" "$src/archives/$name"
    else
        curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 \
            --connect-timeout 20 --max-time 180 "$url" -o "$src/archives/$name"
    fi
    printf '%s  archives/%s\n' "$digest" "$name" >> "$src/SHA256SUMS"
}

x264=x264-b35605ace3ddf7c1a5d67a2eb553f034aef41d55
fetch https://ffmpeg.org/releases/ffmpeg-8.1.4.tar.xz \
    8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac
fetch "https://code.videolan.org/videolan/x264/-/archive/${x264#x264-}/$x264.tar.gz" \
    cd71a7515b0e9a012e1ac9b1f8415bebcaf6fc97d4db32286642ac4c0fbe24f9
fetch https://github.com/libsdl-org/SDL/releases/download/release-2.32.10/SDL2-2.32.10.tar.gz \
    5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165
fetch https://github.com/madler/zlib/releases/download/v1.3.2/zlib-1.3.2.tar.gz \
    bb329a0a2cd0274d05519d61c667c062e06990d72e125ee2dfa8de64f0119d16
(cd "$src" && sha256sum --strict -c SHA256SUMS)
for archive in "$src"/archives/*; do
    tar --no-same-owner -xf "$archive" -C "$work"
done

host=x86_64-w64-mingw32
cc=$host-gcc-win32
jobs=$(nproc)
export PKG_CONFIG_LIBDIR="$prefix/lib/pkgconfig" PKG_CONFIG_PATH=
(
    cd "$work/zlib-1.3.2"
    make -j"$jobs" -f win32/Makefile.gcc PREFIX="$host-" CC="$cc" libz.a
    cp libz.a "$prefix/lib/"
    cp zlib.h zconf.h "$prefix/include/"
    cp LICENSE "$notes/zlib-LICENSE.txt"
)
(
    cd "$work/$x264"
    CC="$cc" ./configure --prefix="$prefix" --host="$host" --cross-prefix="$host-" \
        --enable-static --disable-cli --disable-opencl --bit-depth=8
    make -j"$jobs" install-lib-static
    cp COPYING "$notes/x264-COPYING.txt"
    cp AUTHORS "$notes/x264-AUTHORS.txt"
)
(
    cd "$work/SDL2-2.32.10"
    CC="$cc" ./configure --host="$host" --prefix="$prefix" --enable-static \
        --disable-shared --disable-hidapi --disable-libiconv --disable-libsamplerate
    make -j"$jobs"
    make install
    cp LICENSE.txt "$notes/SDL2-LICENSE.txt"
    cp CREDITS.txt "$notes/SDL2-CREDITS.txt"
    cp src/video/yuv2rgb/LICENSE "$notes/SDL2-yuv2rgb-LICENSE.txt"
)

# Local files and pipes only. Keep both the editor's soundtrack graph and
# its video thumbnail decoder available in the packaged command-line tools.
(
    cd "$work/ffmpeg-8.1.4"
    ./configure --target-os=mingw32 --arch=x86_64 --enable-cross-compile \
        --cross-prefix="$host-" --cc="$cc" --pkg-config=pkg-config --pkg-config-flags=--static \
        --extra-cflags="-I$prefix/include" --extra-ldflags="-L$prefix/lib -static" \
        --disable-debug --disable-doc --disable-shared --enable-static \
        --disable-autodetect --disable-network --disable-everything \
        --enable-gpl --enable-libx264 --enable-sdl2 --enable-zlib --enable-w32threads \
        --enable-ffmpeg --enable-ffprobe --enable-ffplay --enable-protocol=file,pipe \
        --enable-indev=lavfi \
        --enable-demuxer=rawvideo,mov,m4v,matroska,h264,hevc,image2,image2pipe,wav,mp3,aac,ogg,flac,aiff \
        --enable-muxer=mp4,mov,ipod,wav,null,rawvideo,image2,image2pipe,pcm_s16le,pcm_f32le \
        --enable-encoder=libx264,aac,pcm_s16le,pcm_f32le,rawvideo,png,wrapped_avframe \
        --enable-decoder=rawvideo,h264,hevc,h263,mpeg4,vp8,vp9,mjpeg,prores,png,wrapped_avframe \
        --enable-decoder='pcm_*,adpcm_ima_wav,adpcm_ms,mp3,mp3float,aac,aac_latm,alac,vorbis,opus,flac,ac3,eac3' \
        --enable-parser=h264,hevc,h263,mpeg4video,vp8,vp9,mjpeg,prores,png,mpegaudio,aac,aac_latm,opus,vorbis,flac,ac3 \
        --enable-bsf=aac_adtstoasc,extract_extradata,h264_mp4toannexb,hevc_mp4toannexb \
        --enable-filter=scale,pad,format,crop,fps,select,setpts,color,testsrc2 \
        --enable-filter=aresample,asetpts,areverse,atempo,volume,afade,atrim,adelay,amix,apad,asplit,concat,aloop \
        --enable-filter=aformat,asetnsamples,astats,ametadata,sine,anullsrc
    # Some unavailable components only produce configure warnings.
    for feature in FFMPEG FFPLAY FFPROBE GPL LIBX264_ENCODER PNG_ENCODER \
        AAC_ENCODER RAWVIDEO_DEMUXER MP4_MUXER IPOD_MUXER IMAGE2PIPE_MUXER \
        H264_DECODER AMETADATA_FILTER ASTATS_FILTER SCALE_FILTER PAD_FILTER; do
        grep -qx "#define CONFIG_$feature 1" config.h config_components.h || {
            echo "Missing FFmpeg feature $feature" >&2
            exit 1
        }
    done
    grep -qx '#define CONFIG_NONFREE 0' config.h
    make -j"$jobs" ffmpeg.exe ffprobe.exe ffplay.exe
    for tool in ffmpeg ffprobe ffplay; do
        "$host-objdump" -f "$tool.exe" | grep -q 'file format pei-x86-64'
        "$host-objdump" -p "$tool.exe" | awk '/DLL Name:/ {print tolower($3)}' > "$notes/$tool-imports.txt"
        # Reject a runtime dependency on a codec or MinGW DLL in PATH.
        test -s "$notes/$tool-imports.txt"
        if grep -Ev '^(advapi32|bcrypt|comctl32|comdlg32|crypt32|dwmapi|gdi32|imm32|iphlpapi|kernel32|msvcrt|ntdll|ole32|oleaut32|psapi|secur32|setupapi|shell32|shlwapi|user32|version|winmm|ws2_32)\.dll$' "$notes/$tool-imports.txt"; then
            echo "Unexpected DLL dependency for $tool" >&2
            exit 1
        fi
        cp "$tool.exe" "$media/"
    done
    cp COPYING.GPLv2 COPYING.LGPLv2.1 LICENSE.md CREDITS "$notes/"
    grep '^#define FFMPEG_\(CONFIGURATION\|LICENSE\) ' config.h > "$notes/FFmpeg-build.txt"
    cp config.h config_components.h "$src/"
)
cp "$src"/{SHA256SUMS,tools/windows/MEDIA.md} "$notes/"
(cd "$media" && sha256sum *.exe > notices/executables.sha256)
cp -r "$notes" "$src/"
bundle=TipStroke-Windows-media-source.zip
(cd "$src" && zip -q -r "$stage/$bundle" .)
(cd "$stage" && unzip -tq "$bundle" && sha256sum "$bundle" > "$bundle.sha256")
mkdir -p "$root/build"
mv -T "$stage" "$out"
