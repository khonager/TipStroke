"""Measure the same large brush inside two signed Android builds on one emulator."""
from io import BytesIO
import json
import math
import os
import re
import shlex
from pathlib import Path
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ET

from PIL import Image, ImageChops


def _screen():
    png = subprocess.check_output(["adb", "exec-out", "screencap", "-p"], timeout=30)
    return Image.open(BytesIO(png)).convert("RGB")


def _span(center, limit, matches):
    if not matches(center):
        return 0, 0
    start, end = center, center + 1
    while start > 0 and matches(start - 1):
        start -= 1
    while end < limit and matches(end):
        end += 1
    return start, end


def _presented_frames(output):
    lines = output.strip().splitlines()
    if not lines or not lines[0].strip().isdigit():
        return 0, []
    times = set()
    for row in lines[1:]:
        values = row.split()
        if len(values) == 3 and all(value.isdigit() for value in values):
            presented = int(values[1])
            if 0 < presented < 2**63 - 1:
                times.add(presented)
    return int(lines[0]), sorted(times)


def _measure_presentation(package, adb, draw):
    def frame_timeline():
        from frame_timeline import measure_gesture
        performed = False
        def replay():
            nonlocal performed
            performed = True
            draw()
        try:
            return measure_gesture(replay)
        except Exception as error:
            if not performed:
                draw()
            return {"unavailable": str(error)}

    names = adb("shell", "dumpsys", "SurfaceFlinger", "--list").splitlines()
    surfaces = [name for name in names if package in name and "SurfaceView" in name]
    # Modern Android also lists parent and background container layers. Only
    # the BLAST buffer surface carries the Flutter frames in that hierarchy.
    buffers = [name for name in surfaces if "(BLAST)" in name]
    candidates = buffers or [name for name in surfaces if "Background" not in name]
    if len(candidates) != 1:
        return frame_timeline()

    command = "dumpsys SurfaceFlinger --latency " + shlex.quote(candidates[0])
    period, before = _presented_frames(adb("shell", command))
    if period <= 0 or not before:
        return frame_timeline()
    draw()
    time.sleep(.12)
    final_period, after = _presented_frames(adb("shell", command))
    fresh = [ns for ns in after if ns > before[-1]]
    intervals = sorted(b - a for a, b in zip(fresh, fresh[1:]))
    if len(intervals) < 2 or period != final_period:
        return {"unavailable": "Too few presented frames or display period changed"}
    # Exclude the idle interval before contact. This measures presentation
    # intervals for the app surface, not physical input-to-display latency.
    return {
        "presented_frames": len(fresh),
        "display_period_ms": round(period / 1e6, 3),
        "p95_interval_ms": round(intervals[math.ceil(.95 * len(intervals)) - 1] / 1e6, 3),
        "intervals_over_1_5_periods": sum(delta > 1.5 * period for delta in intervals),
    }


def _measure_layer_opacity(package, adb, find, cpu, point):
    before = _screen().getpixel(point)
    if max(before) >= 128:
        return {"unavailable": "Could not verify the dark stroke for the opacity drag"}
    find("Layers", identifier="editor-layers", tap=True)
    try:
        find("Close layers")
        root = ET.fromstring(adb("shell", "cat", "/sdcard/lab-ui.xml"))
        nodes = list(root.iter("node"))
        sliders = [node for node in nodes if "Active layer opacity" in node.get("content-desc", "")]
        if not sliders:
            sliders = [node for node in nodes if node.get("class") == "android.widget.SeekBar"]
        if len(sliders) != 1:
            return {"unavailable": "Could not identify one layer opacity slider"}
        left, top, right, bottom = map(int, re.findall(r"-?\d+", sliders[0].get("bounds", "")))
        width, y = right - left, (top + bottom) // 2
        elapsed = None

        def drag():
            nonlocal elapsed
            start = cpu()
            adb("shell", "input", "swipe", str(left + width * 9 // 10), str(y),
                str(left + width // 4), str(y), "450")
            elapsed = cpu() - start

        timing = _measure_presentation(package, adb, drag)
        if elapsed is None:
            drag()
    finally:
        find("Close layers", tap=True)
    time.sleep(.3)
    after = _screen().getpixel(point)
    if min(after) < max(before) + 35 or max(after) >= 245:
        return {"unavailable": "The committed opacity change was not visible on the stroke"}
    return {"swipe_ms": 450, "drag_process_cpu_seconds": round(elapsed, 3),
            "before_rgb": before, "after_rgb": after, "presentation": timing}


def _interaction_timings(device, activity):
    deadline = time.monotonic() + 5
    while True:
        root = ET.fromstring(device.dump_hierarchy())
        lines = [line.strip() for node in root.iter("node") for key in ("content-desc", "text")
                 for line in node.get(key, "").splitlines()]
        timings = [line for line in lines if " · p95 " in line]
        matching = next((line for line in timings if line.startswith(activity + " · p95 ")), None)
        if matching or time.monotonic() >= deadline:
            return timings, matching or {"unavailable": f"No {activity} frames reported by Flutter"}
        time.sleep(.25)


def _layer_opacity_percent(hierarchy):
    root = ET.fromstring(hierarchy)
    for node in root.iter("node"):
        for key in ("text", "content-desc"):
            match = re.search(r"\bOpacity\s+(\d{1,3})%", node.get(key, ""))
            if match and int(match[1]) <= 100:
                return int(match[1])
    return None


def _opacity_stage_timings(device, point, *, increase=True):
    # Replay a drag after enabling diagnostics, separately from the CPU trial.
    before = _screen().getpixel(point)
    layers = device(resourceIdMatches=".*editor-layers$")
    if not layers.exists:
        layers = device(descriptionContains="Layers")
    layers.click(timeout=6)
    try:
        slider = device(descriptionContains="Active layer opacity")
        if not slider.exists:
            slider = device(className="android.widget.SeekBar")
        if slider.count != 1:
            return {"unavailable": "Could not identify one layer opacity slider"}
        bounds = slider.info["bounds"]
        width = bounds["right"] - bounds["left"]
        y = (bounds["top"] + bounds["bottom"]) // 2
        low, high = bounds["left"] + width // 4, bounds["left"] + width * 9 // 10
        start, end = (low, high) if increase else (high, low)
        before_percent = _layer_opacity_percent(device.dump_hierarchy())
        device.swipe(start, y, end, y, duration=.45)
        after_percent = _layer_opacity_percent(device.dump_hierarchy())
    finally:
        device(description="Close layers").click(timeout=6)
    time.sleep(.35)
    after = _screen().getpixel(point)
    observed = {"before_rgb": before, "after_rgb": after,
                "before_percent": before_percent, "after_percent": after_percent}
    lighter, darker = (before, after) if increase else (after, before)
    if max(darker) + 35 >= min(lighter):
        return {"unavailable": "Layer opacity did not visibly change the stroke in the expected direction",
                **observed}
    _, timing = _interaction_timings(device, "Layer opacity")
    return {**observed, "flutter_stage_timing": timing}


def _measure_quick_fit(package, adb, find, draw, left, top, side):
    import uiautomator2

    find("Canvas actions", tap=True)
    device = uiautomator2.connect()
    try:
        # Short Android screens show only the first part of Canvas actions.
        # Scroll its own menu and use the same accessibility session to tap.
        diagnostics = device(description="Diagnostics", packageName=package)
        if not diagnostics.exists:
            menu = device(scrollable=True, packageName=package)
            if menu.exists:
                menu.scroll.vert.to(description="Diagnostics")
        if not diagnostics.exists:
            return {"unavailable": "Diagnostics did not appear after scrolling Canvas actions"}
        diagnostics.click()
        # Paint the measured stroke over an existing, partly transparent
        # layer. Overlapping paint must continue to blend during the slider drag.
        multilayer = os.environ.get("TIPSTROKE_MULTILAYER_GESTURES") == "1"
        if multilayer:
            layers = device(resourceIdMatches=".*editor-layers$")
            layers.click(timeout=6)
            device(description="Add layer").click(timeout=6)
            if not device(descriptionContains="Layers (2)").exists(timeout=4):
                raise RuntimeError("The second paint layer did not appear")
            device(description="Close layers").click(timeout=6)
        # Capture Flutter stages separately from the uninstrumented CPU trial.
        draw(top + round(side * .77))
        time.sleep(.6)
        app = device(packageName=package)
        if not app.exists:
            return {"unavailable": "Editor was not visible for the two-finger gesture"}
        center, y = left + side // 2, top + round(side * .58)
        def pinch(start, end, steps):
            if not app.gesture((center - start, y), (center + start, y),
                               (center - end, y), (center + end, y), steps):
                raise RuntimeError("Android did not inject the two-finger gesture")

        # The ink/white boundary in the lower canvas is independent of the
        # diagnostics overlay. Require the outward zoom and exact fit visually.
        roi = (left + side // 5, top + round(side * .65),
               left + side * 4 // 5, top + round(side * .98))
        original = _screen().crop(roi)
        def changed():
            diff = ImageChops.difference(original, _screen().crop(roi)).convert("L")
            return sum(diff.histogram()[18:]) / (diff.width * diff.height)
        small, large = round(side * .13), round(side * .34)
        pinch(small, large, 48)
        time.sleep(.35)
        zoomed = changed()
        if zoomed < .05:
            return {"unavailable": "The outward gesture did not visibly zoom the paper"}
        # This inward ratio would leave the paper enlarged with ordinary pinch
        # zoom. Only the quick-fit recognizer can return it to the baseline.
        injected = False
        def quick_pinch():
            nonlocal injected
            pinch(large, round(large * .61), 10)
            injected = True
        presentation = _measure_presentation(package, adb, quick_pinch)
        if not injected:
            quick_pinch()
        time.sleep(.75)
        restored = changed()
        if restored > .02:
            return {"unavailable": "The quick pinch did not restore the fitted paper",
                    "zoom_changed_fraction": round(zoomed, 3), "end_changed_fraction": round(restored, 3)}
        # Flutter can deliver timings a few seconds after the interaction. Its
        # overlay refreshes independently, so a stroke row can appear first.
        timings, fit_timing = _interaction_timings(device, "Pinch to fit")
        repeated = os.environ.get("TIPSTROKE_REPEAT_GESTURES") == "1"
        fit_trials = []
        if repeated:
            for _ in range(4):
                pinch(small, large, 48)
                time.sleep(.35)
                enlarged = changed()
                quick_pinch()
                time.sleep(.75)
                end = changed()
                if enlarged < .05 or end > .02:
                    raise RuntimeError(f"Repeated fit failed its pixel check: {enlarged=} {end=}")
                _, timing = _interaction_timings(device, "Pinch to fit")
                fit_trials.append({"zoom_changed_fraction": round(enlarged, 3),
                                   "end_changed_fraction": round(end, 3), "rolling_stage_timings": timing})
        opacity_trials = []
        try:
            point = (center, top + round(side * .70))
            opacity = _opacity_stage_timings(device, point, increase=not multilayer)
            if repeated and "unavailable" not in opacity:
                for increase in (multilayer, not multilayer, multilayer, not multilayer):
                    opacity_trials.append(_opacity_stage_timings(device, point, increase=increase))
        except Exception as error:
            opacity = {"unavailable": str(error)}
        return {"layers": 2 if multilayer else 1, "zoom_changed_fraction": round(zoomed, 3), "end_changed_fraction": round(restored, 3),
                "flutter_stage_timings": timings, "pinch_stage_timing": fit_timing,
                "presentation": presentation, "instrumented_opacity": opacity,
                "repeated_fits": fit_trials, "repeated_opacity": opacity_trials}
    finally:
        device.stop_uiautomator()


def measure_large_brush(package, adb, launch, find, *, unified=False):
    installed = adb("shell", "dumpsys", "package", package)
    match = re.search(r"^\s*versionName=([a-zA-Z0-9_.+-]+)\s*$", installed, re.MULTILINE)
    if not match:
        raise ValueError(f"Could not identify installed {package} for brush timing")
    version = match.group(1)
    # Use a separate gallery and preferences on this CI emulator. Its previous
    # drawings must still pass the independent upgrade/open tests.
    app = f"/data/user/0/{package}"
    gallery = app + "/files/flutter-ink-lab"
    saved = gallery + "-upgrade"
    output = Path(f"large-brush-{version}.json")
    try:
        adb("root")
        adb("wait-for-device")
        adb("shell", "am", "force-stop", package)
        adb("shell", "mv", gallery, saved)
    except subprocess.SubprocessError as error:
        output.write_text(json.dumps(dict(version=version, unavailable=str(error))))
        return
    try:
        try:
            adb("shell", "mkdir", gallery)
            settings = {
                "brushes.json": {"finger": True, "penNib": "direct", "tipAdjustments": {"sizes": {"pen.direct": 256}, "screenSize": False}},
                "canvas-presets.json": {"default": "Brush timing", "custom": [{"name": "Brush timing", "width": 1024, "height": 1024}]},
            }
            with tempfile.TemporaryDirectory() as temp:
                for name, data in settings.items():
                    local = Path(temp, name)
                    local.write_text(json.dumps(data))
                    adb("push", str(local), gallery + "/" + name)
            uid = adb("shell", "stat", "-c", "%u", app).strip()
            adb("shell", "chown", "-R", f"{uid}:{uid}", gallery)
            adb("shell", "restorecon", "-RF", gallery)
            launch()
            find("New drawing", tap=True)
            find("1024 × 1024 px")
            find("Create", tap=True)
            if unified:
                find("Brushes", identifier="editor-current-tip", selected=True)
            else:
                find("Pen", tap=True)
                find("Brush library")
            initial = _screen()
            midpoint_x, midpoint_y = initial.width // 2, initial.height // 2
            left, right = _span(midpoint_x, initial.width, lambda x: min(initial.getpixel((x, midpoint_y))) > 245)
            top, bottom = _span(midpoint_y, initial.height, lambda y: min(initial.getpixel((midpoint_x, y))) > 245)
            side = right - left
            if side < 100 or abs(side - (bottom - top)) > 4:
                raise ValueError(f"Could not identify square paper: {side} × {bottom-top}")

            def draw(y):
                adb("shell", "input", "swipe", str(left + side // 4), str(y),
                    str(right - side // 4), str(y), "250")

            y = (top + bottom) // 2
            draw(y)
            find("Undo")
            painted = _screen()
            y1, y2 = _span(y, painted.height, lambda row: max(painted.getpixel((midpoint_x, row))) < 128)
            diameter = (y2 - y1) * 1024 / side
            if abs(diameter - 256) > 10:
                raise ValueError(f"Displayed stroke measured {diameter:.1f} document pixels")
            find("Undo", tap=True)
            time.sleep(1)

            pid = adb("shell", "pidof", package).split()[0]
            ticks = int(adb("shell", "getconf", "CLK_TCK"))
            def cpu():
                # Fields 14 and 15 are process-wide user and kernel CPU ticks.
                fields = adb("shell", "cat", f"/proc/{pid}/stat").rsplit(") ", 1)[1].split()
                return (int(fields[11]) + int(fields[12])) / ticks

            start = cpu()
            for fraction in (.22, .34, .46, .58, .70, .78):
                draw(top + round(side * fraction))
            time.sleep(1)
            result = dict(version=version, swipes=6, swipe_ms=250, canvas_size=1024, brush="Direct round",
                          measured_brush_px=round(diameter, 1), process_cpu_seconds=round(cpu() - start, 3))
            # Replay the last verified swipe separately so reading system frame
            # timestamps cannot change the six-swipe CPU measurement.
            try:
                find("Undo", tap=True)
                time.sleep(.3)
                result["presentation"] = _measure_presentation(
                    package, adb, lambda: draw(top + round(side * .78)))
            except (ValueError, RuntimeError, subprocess.SubprocessError) as error:
                result["presentation"] = {"unavailable": str(error)}
            try:
                result["layer_opacity"] = _measure_layer_opacity(
                    package, adb, find, cpu, (midpoint_x, top + round(side * .34)))
            except (ValueError, ET.ParseError, RuntimeError, subprocess.SubprocessError) as error:
                result["layer_opacity"] = {"unavailable": str(error)}
            try:
                # CI disables Android animations for deterministic UI tests. Flutter
                # honors that accessibility setting by fitting the canvas instantly.
                # Flutter's Android AccessibilityBridge observes TRANSITION_ANIMATION_SCALE.
                key = "transition_animation_scale"
                previous_scale = adb("shell", "settings", "get", "global", key).strip()
                try:
                    adb("shell", "settings", "put", "global", key, "1")
                    result["quick_fit"] = _measure_quick_fit(package, adb, find, draw, left, top, side)
                finally:
                    if previous_scale == "null":
                        adb("shell", "settings", "delete", "global", key)
                    else:
                        adb("shell", "settings", "put", "global", key, previous_scale)
            except Exception as error:
                # The optional instrumentation server may be unsupported on a
                # device. Preserve the independently verified brush/opacity results.
                result["quick_fit"] = {"unavailable": str(error)}
        except (ValueError, RuntimeError, subprocess.SubprocessError) as error:
            # Telemetry cannot approve or block a release. Never report a time
            # when the actual canvas or applied brush width was not verified.
            result = dict(version=version, unavailable=str(error))
        output.write_text(json.dumps(result, indent=2))
        print(f"Large brush: {result}", flush=True)
    finally:
        adb("shell", "am", "force-stop", package)
        adb("shell", f"if [ -d {gallery} ]; then mv {gallery} {gallery}-bench-{version}; fi")
        adb("shell", "mv", saved, gallery)
