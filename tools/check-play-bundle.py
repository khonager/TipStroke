#!/usr/bin/env python3
"""Check TipStroke AAB contents and ELF alignment before private Play testing."""

import argparse
import hashlib
import pathlib
import subprocess
import tempfile
import zipfile


def check_library(path, name):
    lines = subprocess.check_output(["readelf", "-lW", path], text=True)
    loads = [line.split() for line in lines.splitlines() if line.strip().startswith("LOAD ")]
    if not loads or any(int(fields[-1], 0) < 16384 for fields in loads):
        raise ValueError(f"{name} lacks 16 KB LOAD alignment")


def check_bundle(path):
    with zipfile.ZipFile(path) as archive, tempfile.TemporaryDirectory() as work:
        archive.getinfo("base/assets/flutter_assets/assets/privacy.txt")
        for abi in ("arm64-v8a", "x86_64"):
            for lib in ("libflutter.so", "libapp.so"):
                archive.getinfo(f"base/lib/{abi}/{lib}")
        for name in archive.namelist():
            if name.endswith(".so") and ("/lib/arm64-v8a/" in name or "/lib/x86_64/" in name):
                library = pathlib.Path(work) / "library.so"
                library.write_bytes(archive.read(name))
                check_library(library, name)
                print(f"16 KB LOAD alignment   {name}")
    with path.open("rb") as stream:
        print(f"SHA-256   {hashlib.file_digest(stream, 'sha256').hexdigest()}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bundle", type=pathlib.Path)
    check_bundle(parser.parse_args().bundle)
