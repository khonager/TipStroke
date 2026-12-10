"""Compare the portable eraser against the output of TipStroke's original Android JNI kernel."""
import ctypes as c
import hashlib
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
# Each frame contains every pixel after a segment, serialized as big-endian ARGB.
ANDROID_REFERENCE = "902929276c043e544b5198cc953669cc869cf2d3aa2ed4b65e42996dd62afe03"


class EraserTest(unittest.TestCase):
    def test_saved_pixels_match_android(self):
        with tempfile.TemporaryDirectory() as build:
            lib = Path(build) / "eraser.so"
            subprocess.run([
                os.environ.get("CXX", "c++"), "-std=c++17", "-O3", "-ffp-contract=off",
                "-shared", "-fPIC", str(ROOT / "src/eraser.cpp"), "-o", str(lib),
            ], check=True)
            erase = c.CDLL(str(lib)).tipstroke_erase_segment
            erase.argtypes = [c.POINTER(t) for t in (c.c_int32, c.c_int32, c.c_uint8, c.c_float)] + [c.c_int] * 5 + [c.c_float] * 10
            erase.restype = c.c_int
            count = 256 * 256
            original = (c.c_int32 * count)(*[
                ((0 if i % 13 == 0 else (64 + i % 192) << 24) | 0x005977ab)
                for i in range(count)
            ])
            pixels = (c.c_int32 * count)(*original)
            coverage = (c.c_uint8 * count)()
            distances = (c.c_float * count)(*([float("inf")] * count))
            digest = hashlib.sha256()
            for line in (ROOT / "tests/eraser-segments.txt").read_text().splitlines():
                ax, ay, dx, dy, size_a, size_b, alpha_a, alpha_b, hardness = map(float, line.split())
                length_squared = dx * dx + dy * dy
                erase(pixels, original, coverage, distances, 256, 0, 256, 0, 256,
                      ax, ay, dx, dy, 1 / length_squared if length_squared else 0,
                      size_a, size_b, alpha_a, alpha_b, hardness)
                digest.update(struct.pack(f">{count}i", *pixels))
            self.assertEqual(digest.hexdigest(), ANDROID_REFERENCE)


if __name__ == "__main__":
    unittest.main()
