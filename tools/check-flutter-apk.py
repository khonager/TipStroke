#!/usr/bin/env python3
"""Check ABI coverage and production packaging in the universal Core APK."""

import argparse
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import zipfile


def defined_classes(dex):
    # A name may be referenced in one DEX and defined in another. Follow the
    # class_defs → type_ids → string_ids tables to require a real definition.
    strings = struct.unpack_from("<I", dex, 60)[0]
    types = struct.unpack_from("<I", dex, 68)[0]
    count, definitions = struct.unpack_from("<II", dex, 96)
    for entry in range(definitions, definitions + count * 32, 32):
        type_index = struct.unpack_from("<I", dex, entry)[0]
        string_index = struct.unpack_from("<I", dex, types + 4 * type_index)[0]
        offset = struct.unpack_from("<I", dex, strings + 4 * string_index)[0]
        # The modified UTF-8 bytes start after the unsigned LEB128 length.
        while dex[offset] & 0x80:
            offset += 1
        yield dex[offset + 1:dex.index(b"\0", offset)]


def check_apk(apk, debug=False):
    flutter_abis = ("armeabi-v7a", "arm64-v8a", "x86_64")
    with zipfile.ZipFile(apk) as archive, tempfile.TemporaryDirectory() as work:
        required = {
            b"Lio/flutter/embedding/android/FlutterActivity;",
            b"Ldev/tipstroke/app/MainActivity;",
            b"Ldev/tipstroke/media/StylusActivity;",
            b"Ldev/tipstroke/drawing/android/LocalDiagnostics;",
        }
        excluded = {
            b"Ldev/tipstroke/drawing/android/LegacyRecordingBridge;",
            b"Ldev/tipstroke/drawing/android/DrawingSurface;",
            b"Ldev/tipstroke/drawing/android/RasterCanvasView;",
            b"Ldev/tipstroke/drawing/android/ProcessRecorder;",
            b"Ldev/tipstroke/drawing/android/ExportService;",
        }
        for name in archive.namelist():
            if re.fullmatch(r"classes(?:[0-9]+)?\.dex", name):
                dex = archive.read(name)
                for item in defined_classes(dex):
                    required.discard(item)
                    if item in excluded or item.startswith((b"Ldev/tipstroke/core/", b"Landroidx/ink/")):
                        raise ValueError(f"Original editor class in APK: {item.decode()}")
            elif name.endswith(("/libtipstroke_pixels.so", "/libink.so")):
                raise ValueError(f"Original editor native library in APK: {name}")
        if required:
            missing = ", ".join(sorted(item.decode() for item in required))
            raise ValueError(f"The Android host is missing class definitions: {missing}")
        archive.getinfo("assets/flutter_assets/assets/brushes/android_presets.json")
        if debug:
            archive.getinfo("assets/flutter_assets/kernel_blob.bin")
            for abi in ("arm64-v8a", "x86_64"):
                archive.getinfo(f"lib/{abi}/libflutter.so")
            print(f"Flutter debug APK {apk.stat().st_size:,} bytes")
            return
        for abi in flutter_abis:
            archive.getinfo(f"lib/{abi}/libapp.so")
            engine = archive.extract(f"lib/{abi}/libflutter.so", work)
            sections = subprocess.check_output(["readelf", "-SW", engine], text=True)
            if ".debug_info" in sections or ".zdebug_info" in sections:
                raise ValueError(f"{abi} engine contains DWARF debug information. Check the host NDK.")
        for entry in archive.infolist():
            name = entry.filename
            is_native = name.startswith("lib/") and name.endswith(".so")
            is_dex = name.startswith("classes") and name.endswith(".dex")
            if (is_native or is_dex) and entry.compress_type != zipfile.ZIP_DEFLATED:
                raise ValueError(f"{name} was packaged without compression.")
        print(f"Universal APK {apk.stat().st_size:,} bytes")
        for abi in flutter_abis:
            entry = archive.getinfo(f"lib/{abi}/libflutter.so")
            print(f"{abi}: {entry.compress_size:,} bytes of engine in the download")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apk", type=Path)
    parser.add_argument("--debug", action="store_true", help="Validate the JIT debug host built for phones and the Linux emulator")
    args = parser.parse_args()
    check_apk(args.apk, debug=args.debug)
