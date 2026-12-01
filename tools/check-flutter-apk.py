#!/usr/bin/env python3
"""Check ABI coverage and production packaging in the universal Core APK."""

import argparse
from pathlib import Path
import subprocess
import tempfile
import zipfile


def check_apk(apk, debug=False):
    flutter_abis = ("armeabi-v7a", "arm64-v8a", "x86_64")
    with zipfile.ZipFile(apk) as archive, tempfile.TemporaryDirectory() as work:
        for abi in (*flutter_abis, "x86"):
            archive.getinfo(f"lib/{abi}/libtipstroke_pixels.so")
        archive.getinfo("assets/flutter_assets/assets/brushes/android_presets.json")
        if debug:
            archive.getinfo("assets/flutter_assets/kernel_blob.bin")
            for abi in ("arm64-v8a", "x86_64"):
                archive.getinfo(f"lib/{abi}/libflutter.so")
            print(f"Embedded debug APK {apk.stat().st_size:,} bytes")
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
