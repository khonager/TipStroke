"""Prepare, verify and launch only the packaged macOS Development app."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import time
from verify import NAME, INFO, metadata, verify


def run(*args):
    subprocess.run(args, check=True)


def stamp():
    file = Path("macos/Runner/Info.plist")
    info = plistlib.loads(file.read_bytes())
    for key in ("version", "editor", "revision"):
        info["TipStroke" + key.title()] = metadata()[key]
    file.write_bytes(plistlib.dumps(info, sort_keys=False))


def launch(app, temp):
    project = temp / "Smoke.tipstroke"
    before = project.read_bytes()
    log = temp / "runner.log"
    with log.open("wb") as output:
        process = subprocess.Popen([str(app / "Contents/MacOS/TipStroke")],
                                   env=dict(os.environ, TIPSTROKE_MAC_SMOKE="1"),
                                   stdout=output, stderr=subprocess.STDOUT)
        try:
            def wait_for(marker, timeout=30):
                deadline = time.monotonic() + timeout
                while time.monotonic() < deadline and process.poll() is None:
                    if marker in log.read_bytes():
                        print(marker.decode(), flush=True)
                        return
                    time.sleep(.25)
                lines = log.read_text(errors="replace").splitlines()
                errors = [row for row in lines if "TIPSTROKE_MAC_" in row or "Unhandled Exception" in row]
                detail = "\n".join(errors[:12] + lines[-12:])
                raise RuntimeError(f"Did not see {marker}. Exit={process.poll()}\n{detail[:3500]}")
            wait_for(b"TIPSTROKE_MAC_GALLERY_READY")
            run("open", "-a", str(app), str(project))
            wait_for(b"TIPSTROKE_MAC_STAGED")
            wait_for(b"TIPSTROKE_MAC_EDITOR_READY")
            wait_for(b"TIPSTROKE_MAC_CODEC_READY", timeout=90)
            time.sleep(1)
            messages = log.read_text(errors="replace")
            if process.poll() is not None or project.read_bytes() != before or "Unhandled Exception" in messages:
                raise RuntimeError("Finder launch failed or changed the original. " + messages[-1000:])
            print("Gallery alive and Finder original preserved")
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


def package():
    temp = Path(os.environ["RUNNER_TEMP"])
    source = Path("build/macos/Build/Products/Release/TipStroke.app")
    with tempfile.TemporaryDirectory(dir=temp) as work:
        stage = Path(work) / "stage"
        stage.mkdir()
        run("ditto", str(source), str(stage / source.name))
        run("unzip", "-oq", str(temp / "kit.zip"), "LICENSES/*", "-d", str(stage))
        (stage / INFO).write_text(json.dumps(metadata(), indent=2) + "\n")
        run("ditto", "-c", "-k", "--norsrc", str(stage), NAME)
        path = Path(NAME)
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        Path(NAME + ".sha256").write_text(digest + "  " + NAME + "\n")
        Path(INFO).write_text(json.dumps(dict(metadata(), asset=NAME, bytes=path.stat().st_size,
                                              sha256=digest), indent=2) + "\n")
        verify()
        extracted = Path(work) / "extracted"
        run("ditto", "-x", "-k", NAME, str(extracted))
        app = extracted / source.name
        run("codesign", "--verify", "--strict", "--deep", "--verbose=2", str(app))
        status = subprocess.check_output(["codesign", "-dv", "--verbose=4", str(app)], stderr=subprocess.STDOUT)
        if b"Signature=adhoc" not in status:
            raise RuntimeError("Unexpected signature for a test-only build")
        # Modern codesign prints a human-readable dictionary by default.
        # Request an XML plist from the signed app for each CPU independently.
        for arch in metadata()["architectures"]:
            signed = subprocess.check_output(
                ["codesign", "-d", "-a", arch, "--entitlements", "-", "--xml", str(app)])
            entitlements = plistlib.loads(signed.strip().rstrip(b"\x00"))
            if not all(entitlements.get("com.apple.security." + key) is True
                       for key in ("app-sandbox", "files.user-selected.read-write")):
                raise RuntimeError(f"Missing sandbox or user file access for {arch}")
            print(f"Verified signed {arch} sandbox and file entitlements", flush=True)
        run("lipo", "-archs", str(app / "Contents/MacOS/TipStroke"))
        launch(app, temp)


if __name__ == "__main__":
    if sys.argv[1:] == ["--stamp"]:
        stamp()
    else:
        package()
