"""Check the Development zip before release and independently after download."""
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import posixpath
import stat
import struct
import zipfile

NAME = "TipStroke-macOS-universal.zip"
INFO = "TipStroke-macOS.json"
ROOT = "TipStroke.app/Contents/"
STOCK = {
    "assets/brushes/Experimental.tipbrushpack",
    *("assets/samples/" + name + ".tipstroke"
      for name in ("chart", "garden", "lake", "moon", "orbit", "tide", "wisp")),
}
ASSETS = ROOT + "Frameworks/App.framework/Versions/A/Resources/flutter_assets/"
SOURCE = Path(__file__).resolve().parents[2]
FAT = {b"\xca\xfe\xba\xbe": 20, b"\xca\xfe\xba\xbf": 32}


def metadata():
    return dict(version=os.environ["VERSION"], editor=os.environ["EDITOR"],
                revision=os.environ["GITHUB_SHA"], platform="macos-universal",
                architectures=["arm64", "x86_64"], bundleId="dev.tipstroke.mac",
                minimumMacOS="13.0", channel="Development",
                signing="ad-hoc", notarized=False, testOnly=True)


def verify_minimum(binary, stride, name, minimum):
    # Read each universal slice independently. A dynamically loaded framework
    # can require a newer OS than the main executable and its Info.plist.
    major, minor = map(int, minimum.split("."))
    for offset in (8, 8 + stride):
        size_pair = ">QQ" if stride == 32 else ">II"
        start, size = struct.unpack_from(size_pair, binary, offset + 8)
        if binary[start:start + 4] != b"\xcf\xfa\xed\xfe" or start + size > len(binary):
            raise ValueError(f"Invalid Mach-O slice in {name}")
        count, length = struct.unpack_from("<II", binary, start + 16)
        cursor = start + 32
        end = cursor + length
        if end > start + size:
            raise ValueError(f"Invalid load commands in {name}")
        for _ in range(count):
            cmd, step = struct.unpack_from("<II", binary, cursor)
            if step < 8 or cursor + step > end:
                raise ValueError(f"Invalid command in {name}")
            if cmd in (0x32, 0x24):  # LC_BUILD_VERSION or LC_VERSION_MIN_MACOSX
                if cmd == 0x32 and struct.unpack_from("<I", binary, cursor + 8)[0] != 1:
                    raise ValueError(f"Non-macOS platform in {name}")
                version, = struct.unpack_from("<I", binary, cursor + (12 if cmd == 0x32 else 8))
                if version > (major << 16 | minor << 8):
                    raise ValueError(f"{name} requires a newer system than macOS {minimum}")
                break
            cursor += step
        else:
            raise ValueError(f"Missing deployment target in {name}")


def verify():
    expected = metadata()
    path = Path(NAME)
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    if Path(NAME + ".sha256").read_text().strip() != digest + "  " + NAME:
        raise ValueError("Archive checksum mismatch")
    if json.loads(Path(INFO).read_text()) != dict(expected, asset=NAME, sha256=digest, bytes=path.stat().st_size):
        raise ValueError("Release metadata mismatch")
    with zipfile.ZipFile(path) as z:
        if z.testzip() or len(z.namelist()) != len(set(z.namelist())):
            raise ValueError("Invalid zip")
        if json.loads(z.read(INFO)) != expected or not z.read("LICENSES/NOTICE.txt"):
            raise ValueError("Missing provenance or notices")
        plist = plistlib.loads(z.read(ROOT + "Info.plist"))
        version, build = expected["version"].split("-dev.")
        for key, value in dict(CFBundleIdentifier=expected["bundleId"], CFBundleExecutable="TipStroke",
                               CFBundleShortVersionString=version, CFBundleVersion=build,
                               LSMinimumSystemVersion=expected["minimumMacOS"],
                               TipStrokeVersion=expected["version"], TipStrokeEditor=expected["editor"],
                               TipStrokeRevision=expected["revision"]).items():
            if plist.get(key) != value:
                raise ValueError(f"{key} got {plist.get(key)!r}, expected {value}")
        stock = set()
        binaries = set()
        for item in z.infolist():
            name = item.filename
            p = PurePosixPath(name)
            if name.startswith(ASSETS) and name[len(ASSETS):] in STOCK:
                relative = name[len(ASSETS):]
                if stat.S_ISLNK(item.external_attr >> 16) or z.read(item) != (SOURCE / relative).read_bytes():
                    raise ValueError(f"Modified sample {name}")
                stock.add(relative)
                continue
            if (p.is_absolute() or ".." in p.parts or "\\" in name or
                p.parts[0] not in ("TipStroke.app", "LICENSES", INFO) or
                p.suffix.lower() in {".p12", ".p8", ".key", ".pem", ".jks", ".mobileprovision",
                                     ".tipstroke", ".brushset", ".brush", ".tipbrushpack"}):
                raise ValueError(f"Unexpected path {name}")
            if stat.S_ISLNK(item.external_attr >> 16):
                target = posixpath.normpath(posixpath.join(str(p.parent), z.read(item).decode()))
                if not target.startswith(ROOT):
                    raise ValueError(f"Unsafe symlink {name}")
                continue
            with z.open(item) as stream:
                head = stream.read(64)
            if head[:4] in {b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xcf"}:
                raise ValueError(f"Single-slice binary {name}")
            stride = FAT.get(head[:4])
            if stride:
                if (struct.unpack_from(">I", head, 4)[0] != 2 or
                    {struct.unpack_from(">I", head, offset)[0] for offset in (8, 8 + stride)}
                        != {0x01000007, 0x0100000C}):
                    raise ValueError(f"Non-universal binary {name}")
                verify_minimum(z.read(item), stride, name, expected["minimumMacOS"])
                binaries.add(p.name)
        if stock != STOCK:
            raise ValueError(f"Missing factory assets: {STOCK - stock}")
        required = {"TipStroke", "FlutterMacOS", "App", "ffmpegkit", "libavcodec"}
        if not required.issubset(binaries):
            raise ValueError(f"Missing universal binaries: {required - binaries}")
        print(f"Verified {len(binaries)} universal Mach-O files, {path.stat().st_size} bytes, SHA-256 {digest}")


if __name__ == "__main__":
    verify()
