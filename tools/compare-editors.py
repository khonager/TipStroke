"""Exercise native and Flutter TipStroke on the same disposable Actions Android emulator."""
import argparse
import io
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import time
import traceback
import xml.etree.ElementTree as ET
import zlib

from PIL import Image, ImageChops
from comparison_pixels import inspect_project

PACKAGE = "dev.tipstroke.app"
OUTPUT = Path("comparison-output")
SCREEN = (768, 1024)
STROKES = 32


def adb(*args, input=None):
    return subprocess.check_output(["adb", *args], input=input, text=True, timeout=120)


def shell(*args):
    return adb("shell", *map(str, args)).strip()


def connect_root_emulator():
    # A restarting adbd can close the root request before reporting success.
    for attempt in range(3):
        adb("wait-for-device")
        if shell("id", "-u") == "0":
            return
        result = subprocess.run(["adb", "root"], capture_output=True, text=True, timeout=30)
        if result.returncode:
            if "closed" not in result.stderr.lower() or attempt == 2:
                raise RuntimeError(f"Could not restart adbd as root: {result.stderr.strip()}")
        else:
            adb("wait-for-device")
            if shell("id", "-u") == "0":
                return
        time.sleep(2)
    raise RuntimeError("The comparison emulator did not grant root access.")


def screenshot():
    data = subprocess.check_output(["adb", "exec-out", "screencap", "-p"], timeout=30)
    return Image.open(io.BytesIO(data)).convert("RGB")


def tree(*, check_errors=True):
    shell("uiautomator", "dump", "/sdcard/comparison-ui.xml")
    xml = shell("cat", "/sdcard/comparison-ui.xml")
    (OUTPUT / "last-ui.xml").write_text(xml)
    if check_errors and ("could not be saved" in xml or "could not be opened" in xml):
        raise RuntimeError("Editor displayed a storage error")
    root = ET.fromstring(xml)
    if "Viewing full screen" in xml:
        for node in root.iter("node"):
            if "Got it" in labels(node):
                shell("input", "tap", *center(node))
                time.sleep(.3)
                break
    if "Launcher isn" in xml and "responding" in xml:
        for node in root.iter("node"):
            if "Close app" in labels(node):
                shell("input", "tap", *center(node))
                time.sleep(.8)
                break
    return root


def labels(n):
    return set((n.get("text", "") + "\n" + n.get("content-desc", "")).splitlines())


def center(n):
    left, top, right, bottom = map(int, re.findall(r"-?\d+", n.get("bounds")))
    return ((left + right) // 2, (top + bottom) // 2)


def find(label, *alternatives):
    for _ in range(9):
        for n in tree().iter("node"):
            if labels(n).intersection((label, *alternatives)):
                return n
        time.sleep(.25)
    raise ValueError(f"Control '{label}' unavailable")


def tap(label, *alternatives):
    shell("input", "tap", *center(find(label, *alternatives)))


def start(*, launcher):
    # The host routes ordinary launcher starts to Flutter. Addressing MainActivity
    # without the LAUNCHER category opens the native editor cold, so this sample
    # does not retain Flutter runtime allocations from a visit to its gallery.
    args = ["am", "start", "-W", "-a", "android.intent.action.MAIN"]
    if launcher:
        args.extend(["-c", "android.intent.category.LAUNCHER"])
    shell(*args, "-n", PACKAGE + "/.MainActivity")


def open_settings():
    tap("Canvas actions", "Show menu")
    tap("Canvas and layers")


def native_fixture(side):
    # The user-selectable saved canvas preset is seeded before first app launch.
    # The dialog, document creator, layers and drawing surface are the shipped UI.
    root = ET.Element("map")
    ET.SubElement(root, "string", name="default-id").text = "trial"
    ET.SubElement(root, "string", name="saved").text = json.dumps([
        {"id": "trial", "name": "Comparison", "width": side, "height": side}
    ])
    path = "/data/user/0/" + PACKAGE
    uid = shell("stat", "-c", "%u", path)
    local = OUTPUT / "canvas-presets.xml"
    local.write_bytes(ET.tostring(root))
    shell("mkdir", "-p", path + "/shared_prefs")
    adb("push", str(local), path + "/shared_prefs/canvas-presets.xml")
    shell("chown", "-R", f"{uid}:{uid}", path + "/shared_prefs")
    shell("restorecon", "-RF", path + "/shared_prefs")
    start(launcher=False)
    tap("New drawing")
    tap("Create")
    find("Layers")


def lab_fixture(side):
    start(launcher=True)
    find("Gallery options")
    tap("New drawing")
    tap("Create")
    find("Brushes")
    open_settings()
    tap(f"{side} square")
    find(f"{side} × {side} px")
    shell("input", "keyevent", "BACK")
    find("Brushes")


def add_layer(native, count):
    if native:
        tap("Layers")
    else:
        open_settings()
    tap("Add layer")
    nodes = tree().iter("node")
    if native:
        assert any(any(re.search(rf"\b{count}/\d+ Layers", t) for t in labels(n)) for n in nodes), f"Failed to add layer {count}"
        tap("Done")
    else:
        find(f"Layers ({count})")
        shell("input", "keyevent", "BACK")

        # BACK starts the sheet's dismissal. Wait until it has actually
        # released the canvas before injecting the next layer's first stroke.
        for _ in range(9):
            if not any(f"Layers ({count})" in labels(n) for n in tree().iter("node")):
                break
        else:
            raise AssertionError(f"Layer sheet still open after adding layer {count}")


def stroke(y, duration):
    shell("input", "stylus", "swipe", 295, y, 473, y, duration)


def exercise_history(label, limit):
    # Counting attempts overstates history when the app has evicted large strokes.
    # Inspect the shipped control after every tap, outside the measured workload.
    accepted = 0
    node = find(label)
    while node.get("enabled") == "true" and accepted < limit:
        shell("input", "tap", *center(node))
        accepted += 1
        node = find(label)
    return {"enabled_taps": accepted, "more_available": node.get("enabled") == "true"}


def memory():
    output = shell("dumpsys", "meminfo", PACKAGE)
    match = re.search(r"TOTAL PSS:\s*([\d,]+)", output)
    if not match:
        raise ValueError("No Android process PSS available")
    return round(int(match[1].replace(",", "")) / 1024, 1)


def process_cpu_seconds():
    pid = shell("pidof", PACKAGE).split()[0]
    # /proc/[pid]/stat includes all threads of the process and uses USER_HZ.
    fields = shell("cat", f"/proc/{pid}/stat").rsplit(") ", 1)[1].split()
    return (int(fields[11]) + int(fields[12])) / int(shell("getconf", "CLK_TCK"))


def changed(image, baseline, roi=(280, 340, 490, 705)):
    delta = ImageChops.difference(image.crop(roi), baseline.crop(roi))
    return sum(max(rgb) > 24 for rgb in delta.getdata())


def profile(editor):
    from frame_timeline import surface_frame_stats

    path = f"/data/misc/perfetto-traces/{editor}.perfetto-trace"
    config = """
buffers: { size_kb: 8192 fill_policy: RING_BUFFER }
data_sources: { config { name: "android.surfaceflinger.frametimeline" } }
data_sources: { config { name: "linux.process_stats" process_stats_config { scan_all_processes_on_start: true } } }
duration_ms: 6000
"""
    adb("shell", "perfetto", "--background-wait", "--txt", "-c", "-", "-o", path, input=config)
    start_time = time.monotonic()
    for y in (360, 370, 380, 390):
        stroke(y, 900)
    time.sleep(max(0, 6.4 - (time.monotonic() - start_time)))
    local = OUTPUT / f"{editor}.perfetto-trace"
    adb("pull", path, str(local))
    return surface_frame_stats(local)


def saved_geometry(native, side, count):
    # Leave the activity normally so native autosave can finish. Read the same
    # on-disk project/tiles that each editor reopens, after timing and screenshots.
    shell("input", "keyevent", "HOME")
    files = f"/data/user/0/{PACKAGE}/files"
    observed = None
    for _ in range(18):
        time.sleep(.5)
        if native:
            manifests = shell("find", files + "/drawings", "-name", "manifest.json").splitlines()
            docs = [p for p in manifests if "/." not in p]
            if len(docs) != 1:
                continue
            manifest = json.loads(shell("cat", docs[0]))
            width, height = manifest["widthPx"], manifest["heightPx"]
            folder = docs[0].rsplit("/", 1)[0]
            tile_counts = [len(shell("find", f"{folder}/layers/{layer['id']}/tiles",
                                     "-name", "'*.png'").splitlines()) for layer in manifest["layers"]]
        else:
            paths = shell("find", files + "/flutter-ink-lab/projects", "-name", "sketch.bin").splitlines()
            if len(paths) != 1:
                continue
            packed = subprocess.check_output(["adb", "exec-out", "cat", paths[0]], timeout=30)
            if packed.startswith(b"{"):
                manifest = json.loads(packed)
                assert manifest["format"] == "tipstroke.tiles" and manifest["version"] == 1
                width, height = manifest["width"], manifest["height"]
                blobs = set(shell("ls", "-1", paths[0] + ".tiles").splitlines())
                tile_counts = []
                for layer in manifest["layers"]:
                    assert set(layer["tiles"].values()) <= blobs
                    tile_counts.append(len(layer["tiles"]))
            else:
                raw = zlib.decompress(packed)
                assert raw[:6] == b"TSLAB\x02"
                width, height, layers = struct.unpack_from("<III", raw, 8)
                offset, tile_counts = 24, []
                for _ in range(layers):
                    _, tiles = struct.unpack_from("<II", raw, offset)
                    tile_counts.append(tiles)
                    offset += 8 + tiles * (4 + 128 * 128 * 4)
                assert offset == len(raw)
        observed = dict(width=width, height=height, tiles_per_layer=tile_counts)
        if (width, height, len(tile_counts)) == (side, side, count) and all(tile_counts):
            return observed
    raise AssertionError(f"Expected {side} × {side} with {count} painted layers. Observed: {observed}")


def diagnose_blank(editor, native, baseline, painted):
    # Collect evidence before clearing or reusing this emulator. Screenshot input
    # and sparse saved pixels answer different questions and are reported separately.
    result = {}
    files = f"/data/user/0/{PACKAGE}/files"
    try:
        # Back exits the editor through its normal save path.
        shell("input", "keyevent", "BACK")
        if native:
            find("New drawing")
        else:
            find("Gallery options")
        result["saved_pixels"] = inspect_project(native, (shell, adb, files), OUTPUT, editor)
    except Exception as exc:
        result["inspect_error"] = str(exc)
    try:
        shell("am", "force-stop", PACKAGE)
        start(launcher=not native)
        name = result.get("saved_pixels", {}).get("name") or ("Untitled drawing" if native else "Untitled")
        tap(name)
        find("Layers" if native else "Pen")
        time.sleep(2)
        reopened = screenshot()
        reopened.save(OUTPUT / f"{editor}-reopened.png")
        result["reopened_vs_baseline_roi_pixels"] = changed(reopened, baseline)
        result["reopened_vs_painted_roi_pixels"] = changed(reopened, painted)
        result["reopened_roi_dark_pixels"] = sum(max(rgb) < 225 for rgb in reopened.crop((280, 340, 490, 705)).getdata())
    except Exception as exc:
        result["reopen_error"] = str(exc)
        screenshot().save(OUTPUT / f"{editor}-reopen-error.png")
    (OUTPUT / f"{editor}-blank-diagnostics.json").write_text(json.dumps(result, indent=2))
    return result


def trial(editor, side, layer_count):
    native = editor == "native"
    # pm clear only targets this job's newly-created emulator and installed APK.
    shell("pm", "clear", PACKAGE)
    if native:
        native_fixture(side)
    else:
        lab_fixture(side)
    for layer in range(2, layer_count + 1):
        stroke(405 - layer * 5, 180)
        add_layer(native, layer)
    # Capture undo anchors only after a real edit has enabled them.
    before = memory()
    frames = profile(editor)
    find("Undo")
    baseline = screenshot()
    baseline.save(OUTPUT / f"{editor}-before.png")
    shell("dumpsys", "SurfaceFlinger", "--timestats", "-clear")
    shell("dumpsys", "SurfaceFlinger", "--timestats", "-enable")
    cpu_start = process_cpu_seconds()
    for i in range(STROKES):
        stroke(425 + i * 7, 95)
    time.sleep(1)
    cpu_seconds = process_cpu_seconds() - cpu_start
    shell("dumpsys", "SurfaceFlinger", "--timestats", "-disable")
    (OUTPUT / f"{editor}-surface-stats.txt").write_text(
        shell("dumpsys", "SurfaceFlinger", "--timestats", "-dump"))
    painted = screenshot()
    painted.save(OUTPUT / f"{editor}-painted.png")
    painted_pixels = changed(painted, baseline)
    after = memory()
    if painted_pixels < 100:
        # Preserve timed metrics as observations only. A blank ROI still fails this trial.
        return dict(editor=editor, side=side, painted_layers=layer_count, stress_strokes=STROKES,
                    error=f"Insufficient displayed change ({painted_pixels} ROI pixels)",
                    changed_pixels=painted_pixels, resident_pss_mib_before=before, resident_pss_mib_after=after,
                    drawing_process_cpu_seconds=round(cpu_seconds, 2), frames=frames,
                    diagnostics=diagnose_blank(editor, native, baseline, painted))
    undo = exercise_history("Undo", STROKES)
    time.sleep(1)
    undone = screenshot()
    undone.save(OUTPUT / f"{editor}-undone.png")
    redo = exercise_history("Redo", undo["enabled_taps"])
    time.sleep(1)
    redone = screenshot()
    redone.save(OUTPUT / f"{editor}-redone.png")
    bands = [(300, 422 + i * 7, 469, 429 + i * 7) for i in range(STROKES)]
    valid = [band for band in bands if changed(painted, baseline, band) > 15]
    return dict(
        editor=editor, brush="Ink (native default)" if native else "Direct round",
        side=side, painted_layers=layer_count, stress_strokes=STROKES,
        resident_pss_mib_before=before, resident_pss_mib_after=after,
        changed_pixels=painted_pixels, drawing_process_cpu_seconds=round(cpu_seconds, 2),
        undo=undo, redo=redo, painted_bands=len(valid),
        bands_back_to_baseline_after_undo=sum(changed(undone, baseline, b) == 0 for b in valid),
        bands_back_to_painted_after_redo=sum(changed(redone, painted, b) == 0 for b in valid),
        remaining_vs_baseline_after_undo=changed(undone, baseline),
        remaining_vs_painted_after_redo=changed(redone, painted),
        frames=frames, saved=saved_geometry(native, side, layer_count),
    )


def check_history(result):
    # Signed .16 measurements on the fixed 32-stroke Actions fixtures.
    minimum = {(1024, 4): 32, (2048, 1): 32, (4096, 1): 30, (8192, 1): 16}
    key = result.get("side"), result.get("painted_layers")
    if result.get("editor") != "flutter" or "error" in result or key not in minimum:
        return
    if result["stress_strokes"] != 32:
        return
    undo = result["undo"]["enabled_taps"]
    redo = result["redo"]["enabled_taps"]
    if undo < minimum[key] or redo != undo:
        result["error"] = (f"History regression on {key[0]}² with {key[1]} painted layers. "
                           f"Retained {undo} undo and {redo} redo. "
                           f"Expected at least {minimum[key]} undo and all undone strokes replayable.")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--side", type=int, required=True)
    p.add_argument("--layers", type=int, required=True)
    args = p.parse_args()
    if os.environ.get("GITHUB_ACTIONS") != "true" or "1" not in {shell("getprop", "ro.kernel.qemu"), shell("getprop", "ro.boot.qemu")}:
        raise RuntimeError("This test requires a disposable GitHub Actions emulator")
    OUTPUT.mkdir(exist_ok=True)
    connect_root_emulator()
    assert shell("id", "-u") == "0", "The Google APIs emulator must support root for fixture setup"
    adb("install", "-r", "TipStroke-Flutter-Lab.apk")
    shell("wm", "size", f"{SCREEN[0]}x{SCREEN[1]}")
    shell("wm", "density", 165)
    shell("settings", "put", "secure", "immersive_mode_confirmations", "confirmed")
    shell("input", "keyevent", "KEYCODE_WAKEUP")
    shell("wm", "dismiss-keyguard")
    # Give the launcher time to settle after the test display override.
    time.sleep(5)
    results = []
    for editor in ["native", "flutter"]:
        try:
            result = trial(editor, args.side, args.layers)
            check_history(result)
            results.append(result)
        except Exception as exc:
            traceback.print_exc()
            results.append(dict(editor=editor, error=str(exc)))
            screenshot().save(OUTPUT / f"{editor}-error.png")
            (OUTPUT / f"{editor}-error-ui.xml").write_text(ET.tostring(tree(check_errors=False), encoding="unicode"))
        finally:
            (OUTPUT / "results.json").write_text(json.dumps(results, indent=2))
            print(json.dumps(results[-1]), flush=True)
    if any("error" in result for result in results):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
