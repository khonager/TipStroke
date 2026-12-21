"""Upgrade an installed Flutter lab, open its ink, then draw and reopen a new project."""
from io import BytesIO
from pathlib import Path
import json
import re
import subprocess
import time
from tempfile import TemporaryDirectory
import xml.etree.ElementTree as ET

from PIL import Image

from android_ui_labels import labels
from large_brush_probe import measure_large_brush

PACKAGE = "dev.tipstroke.app"
IMAGE_COLLECTION = "content://media/external/images/media"


def adb(*args):
    return subprocess.check_output(["adb", *args], text=True, timeout=120 if args[0] == "install" else 45)


def image_ids(subtype):
    rows = adb("shell", "content", "query", "--uri", IMAGE_COLLECTION, "--projection", "_id:mime_type")
    return set(re.findall(r"_id=(\d+), mime_type=image/" + re.escape(subtype) + r"\b", rows))


def touch(node):
    x, y, right, bottom = map(int, re.findall(r"-?\d+", node.get("bounds")))
    adb("shell", "input", "tap", str((x + right) // 2), str((y + bottom) // 2))


def find(label, tap=False, identifier=None, scroll_filter_row=False, scroll_gallery=False, device=None, selected=False):
    for _ in range(25):
        try:
            if device is None:
                adb("shell", "uiautomator", "dump", "/sdcard/lab-ui.xml")
                xml = adb("shell", "cat", "/sdcard/lab-ui.xml")
            else:
                xml = device.dump_hierarchy()
            root = ET.fromstring(xml)
            nodes = list(root.iter("node"))
            if any("could not be" in str(node.attrib).lower() for node in nodes):
                raise RuntimeError("The editor reported a storage error")
            for node in nodes:
                # Flutter exposes Semantics.identifier as an Android view ID.
                view_id = node.get("resource-id", "").rsplit("/", 1)[-1]
                if selected and node.get("selected") != "true":
                    continue
                if label in labels(node) or (identifier and view_id == identifier):
                    if tap:
                        touch(node)
                    return node
            if scroll_gallery:
                gallery = next((node for node in nodes if node.get("class") == "android.widget.ScrollView"
                                and node.get("scrollable") == "true"), None)
                if gallery is not None:
                    left, top, right, bottom = map(int, re.findall(r"-?\d+", gallery.get("bounds")))
                    x = str((left + right) // 2)
                    height = bottom - top
                    adb("shell", "input", "swipe", x, str(bottom - height // 5),
                        x, str(top + height // 5), "350")
            if scroll_filter_row:
                row = next((node for node in nodes if node.get("class") == "android.widget.HorizontalScrollView"
                            and node.get("scrollable") == "true"), None)
                if row is not None:
                    left, top, right, bottom = map(int, re.findall(r"-?\d+", row.get("bounds")))
                    y = str((top + bottom) // 2)
                    width = right - left
                    adb("shell", "input", "swipe", str(left + 3 * width // 4), y,
                        str(left + width // 4), y, "550")
            for node in nodes:
                if node.get("package") in ("android", "com.android.systemui") and node.get("text") in ("Got it", "GOT IT"):
                    touch(node)
        except (ET.ParseError, subprocess.CalledProcessError):
            pass
        time.sleep(1)
    print(device.dump_hierarchy() if device is not None else adb("shell", "cat", "/sdcard/lab-ui.xml"), flush=True)
    print(adb("logcat", "-d", "-s", "AndroidRuntime:E", "flutter:I"), flush=True)
    raise RuntimeError(f"Could not find {label} in Android accessibility tree")


def launch():
    adb("shell", "am", "start", "-W", "-a", "android.intent.action.MAIN",
        "-c", "android.intent.category.LAUNCHER", "-n", PACKAGE + "/.MainActivity")


def draw(stylus=False):
    size = adb("shell", "wm", "size")
    width, height = map(int, re.findall(r"(\d+)x(\d+)", size)[-1])
    source = ["stylus"] if stylus else []
    adb("shell", "input", *source, "swipe", str(width // 3), str(height // 2),
        str(width * 2 // 3), str(height // 2), "250")


def ink_on_paper():
    for _ in range(15):
        capture = subprocess.check_output(["adb", "exec-out", "screencap", "-p"], timeout=30)
        image = Image.open(BytesIO(capture)).convert("RGB")
        width, height = image.size
        # Find a dark horizontal run on otherwise white paper in the middle of
        # the editor. Older layouts fit the same paper at a different offset.
        x0, x1 = width * 2 // 5, width * 3 // 5
        for y in range(height // 4, height * 2 // 3):
            dark = sum(max(image.getpixel((x, y))) < 95 for x in range(x0, x1))
            white = sum(min(image.getpixel((x, y - 10))) > 245 for x in range(x0, x1))
            if dark > (x1 - x0) * .65 and white > (x1 - x0) * .85:
                return capture
        time.sleep(1)
    raise AssertionError("Reopened project did not display the saved pen stroke")


old = Path("original-lab/TipStroke-Flutter-Lab.apk")
adb("install", str(old))
old.unlink()
launch()
find("Flutter drawing lab", tap=True)
find("Pen", tap=True)
draw()
find("Undo")
ink_on_paper()
adb("shell", "am", "force-stop", PACKAGE)

# Android verifies the application ID, signing certificate and version code.
previous = Path("previous-lab/TipStroke-Flutter-Lab.apk")
adb("install", "-r", str(previous))
previous.unlink()
launch()
find("Lab sketch", tap=True, scroll_gallery=True)
find("Brushes")
ink_on_paper()
adb("shell", "input", "keyevent", "BACK")
find("New drawing", tap=True)
find("Create", tap=True)
find("Brushes", selected=True)
draw()
find("Eraser", tap=True)
find("Brushes", tap=True)
adb("shell", "am", "force-stop", PACKAGE)
launch()
find("Untitled", tap=True)
find("Brushes")
ink_on_paper()
adb("shell", "am", "force-stop", PACKAGE)

measure_large_brush(PACKAGE, adb, launch, find, unified=True)

# Seed the old native preference format on this disposable CI emulator.
adb("shell", "am", "force-stop", PACKAGE)
adb("root")
adb("wait-for-device")
app_path = "/data/user/0/" + PACKAGE
prefs_path = app_path + "/shared_prefs"
paper_path = prefs_path + "/canvas-presets.xml"
owner = adb("shell", "stat", "-c", "%u:%g", app_path).strip()
with TemporaryDirectory() as directory:
    local = Path(directory) / "canvas-presets.xml"
    existing = adb("shell", "sh", "-c", "'if test -f " + paper_path + "; then cat " + paper_path + "; fi'").strip()
    prefs = ET.fromstring(existing) if existing else ET.Element("map")
    for key, value in {
        "saved": json.dumps([{"id": "migration-paper", "name": "Studio postcard", "width": 1280, "height": 960}]),
        "favorites": json.dumps(["migration-paper"]),
    }.items():
        entry = prefs.find(f"string[@name='{key}']")
        if entry is None:
            entry = ET.SubElement(prefs, "string", name=key)
        entry.text = value
    local.write_bytes(ET.tostring(prefs))
    adb("shell", "mkdir", "-p", prefs_path)
    adb("push", str(local), paper_path)
    adb("shell", "chown", owner, prefs_path, paper_path)
    adb("shell", "restorecon", "-RF", prefs_path)

    # Use the original editor's on-disk brush format on the upgrade fixture.
    packages = Path(__file__).resolve().parents[1] / "assets/brushes/android_presets.json"
    tip = dict(json.loads(packages.read_text())[0], id="custom-upgrade-test", name="Postcard nib")
    library = Path(directory) / "brush-library.json"
    library.write_text(json.dumps([dict(tip, ownsDefault=True)]))
    native_library = app_path + "/files/brush-library.json"
    adb("push", str(library), native_library)
    adb("shell", "chown", owner, native_library)
    adb("shell", "restorecon", native_library)

# Place a known legacy document and recording in the old sandbox before the update.
original = app_path + "/files/drawings/upgrade-fixture"
fixture = Path(__file__).resolve().parents[1] / "test/fixtures/recording/v1.tsr"
with TemporaryDirectory() as directory:
    manifest = Path(directory) / "manifest.json"
    manifest.write_text(json.dumps({"id": "upgrade-fixture", "schemaVersion": 14,
        "name": "Upgrade fixture", "widthPx": 256, "heightPx": 256,
        "selectedLayerId": "ink", "layers": [{"id": "ink", "name": "Ink", "kind": "raster"}]}))
    adb("shell", "mkdir", "-p", original)
    adb("push", str(manifest), original + "/manifest.json")
    adb("push", str(fixture), original + "/process.tsr")
    adb("shell", "chown", "-R", owner, app_path + "/files/drawings")
    adb("shell", "restorecon", "-RF", original)

# Verify the new release opens both generations of user data.
adb("install", "-r", "TipStroke-Flutter-Lab.apk")
launch()
find("Untitled", tap=True)
find("Tips", identifier="editor-current-tip")
ink_on_paper()
adb("shell", "input", "keyevent", "BACK")
find("Lab sketch", tap=True, scroll_gallery=True)
find("Tips", identifier="editor-current-tip")
# Android 15 reserves KEYCODE_STYLUS_BUTTON_* in system policy. A delivered
# stylus-source Page Up exercises the same Activity and the shared primary action.
# This phase only runs against the APK under test, after both earlier upgrades.
find("Tips", identifier="editor-current-tip", selected=True)
adb("shell", "input", "keyboard", "keyevent", "KEYCODE_PAGE_UP")
find("Tips", identifier="editor-current-tip", selected=True)
adb("shell", "input", "stylus", "keyevent", "KEYCODE_PAGE_UP")
find("Eraser", selected=True)
adb("shell", "input", "stylus", "keyevent", "KEYCODE_PAGE_UP")
find("Tips", identifier="editor-current-tip", tap=True)
find("Open tip library", tap=True)
find("Search tips", tap=True)
find("Filter tips", tap=True)
find("Custom", tap=True)
find("Postcard nib")
find("Close search", tap=True)
find("Collapse library", tap=True)
find("Tips", identifier="editor-current-tip", tap=True)
find("Tips", identifier="editor-current-tip", selected=True)
ink_on_paper()
draw()
find("Undo")
adb("shell", "am", "force-stop", PACKAGE)
launch()
find("Lab sketch", tap=True, scroll_gallery=True)
find("Tips", identifier="editor-current-tip")
Path("flutter-drawing-lab.png").write_bytes(ink_on_paper())
# The emulator is a portrait-natural phone. Exercise both landscape sides,
# including the 180-degree change with no viewport-size change.
original_rotation = adb("shell", "settings", "get", "system", "user_rotation").strip()
auto_rotation = adb("shell", "settings", "get", "system", "accelerometer_rotation").strip()
try:
    adb("shell", "settings", "put", "system", "accelerometer_rotation", "0")
    for rotation in (1, 3):
        adb("shell", "settings", "put", "system", "user_rotation", str(rotation))
        deadline = time.monotonic() + 18
        while True:
            pen = find("Tips", identifier="editor-current-tip")
            colors = find("Colors")
            pen_x = int(re.findall(r"\d+", pen.get("bounds"))[0])
            colors_x = int(re.findall(r"\d+", colors.get("bounds"))[0])
            if (pen_x < colors_x) == (rotation == 1) and abs(pen_x - colors_x) > 400:
                break
            if time.monotonic() >= deadline:
                raise AssertionError(f"Landscape {rotation}: Pen at {pen_x}, Colors at {colors_x}")
finally:
    for key, value in (("user_rotation", original_rotation), ("accelerometer_rotation", auto_rotation)):
        if value == "null":
            adb("shell", "settings", "delete", "system", key)
        else:
            adb("shell", "settings", "put", "system", key, value)
find("Canvas actions", tap=True)
find("Animation timeline", tap=True)
find("Expand timeline", tap=True)
find("Add blank frame", tap=True)
find("Collapse timeline", tap=True)
find("Export", identifier="editor-export", tap=True)
find("Export animation", tap=True)
find("Share", tap=True)
for _ in range(30):
    activities = adb("shell", "dumpsys", "activity", "activities")
    if any("ChooserActivity" in line and ("topResumedActivity" in line or "mResumedActivity" in line)
           for line in activities.splitlines()):
        break
    time.sleep(1)
else:
    raise AssertionError("Android did not open its share sheet for the GIF")
adb("shell", "input", "keyevent", "KEYCODE_BACK")
before_gifs = image_ids("gif")
find("Save", tap=True)
find("Gallery", tap=True)
for _ in range(30):
    new_gifs = image_ids("gif") - before_gifs
    if new_gifs:
        assert len(new_gifs) == 1, "Saving once created multiple GIFs"
        exported = subprocess.check_output(["adb", "exec-out", "content", "read", "--uri", IMAGE_COLLECTION + "/" + new_gifs.pop()], timeout=30)
        with Image.open(BytesIO(exported)) as gif:
            assert gif.format == "GIF" and gif.n_frames >= 2, "Gallery lost animation frames"
        break
    time.sleep(1)
else:
    raise AssertionError("Animation did not appear in Android MediaStore")
find("Undo", tap=True)
find("Canvas actions", tap=True)
find("Animation timeline", tap=True)
find("Export", identifier="editor-export", tap=True)
find("Export artwork")
adb("shell", "input", "keyevent", "BACK")
find("Layers", identifier="editor-layers", tap=True)
find("Add layer")
Path("flutter-drawing-layers.png").write_bytes(
    subprocess.check_output(["adb", "exec-out", "screencap", "-p"], timeout=30)
)
find("Close layers", tap=True)
adb("shell", "input", "keyevent", "BACK")
find("New drawing", tap=True)
find("Choose your paper")
find("From image")
find("Studio postcard")
find("Create")
Path("flutter-paper-chooser.png").write_bytes(
    subprocess.check_output(["adb", "exec-out", "screencap", "-p"], timeout=30)
)

measure_large_brush(PACKAGE, adb, launch, find, unified=True)

adb("shell", "am", "force-stop", PACKAGE)
launch()
find("Import", tap=True)
find("Recover older drawings", tap=True)
find("Upgrade fixture", tap=True, scroll_gallery=True)
find("Tips", identifier="editor-current-tip")
draw(stylus=True)
find("Undo")
find("Canvas actions", tap=True)
find("Replay drawing progress", tap=True, scroll_gallery=True)
find("Drawing progress replay")
replay_tree = adb("shell", "cat", "/sdcard/lab-ui.xml")
steps = re.search(r"1 / (\d+) steps", replay_tree)
assert steps and int(steps.group(1)) >= 4, "Missing original actions ahead of Flutter progress"
find("Play", tap=True)
find("Play")
find("Close", tap=True)

adb("shell", "input", "keyevent", "BACK")
find("Upgrade fixture", scroll_gallery=True)
find("Gallery options", tap=True)
find("Select drawings", tap=True)
find("Select visible drawings", tap=True)
find("Export selected drawings", tap=True)
find("Editable TipStroke project", tap=True)
find("PNG", tap=True)
find("Save", tap=True)
before_pngs = image_ids("png")
find("Gallery", tap=True)
for _ in range(40):
    added = image_ids("png") - before_pngs
    if len(added) >= 2:
        for entry in added:
            encoded = subprocess.check_output(["adb", "exec-out", "content", "read", "--uri", IMAGE_COLLECTION + "/" + entry], timeout=30)
            with Image.open(BytesIO(encoded)) as drawing:
                assert drawing.format == "PNG"
                drawing.verify()
        break
    time.sleep(1)
else:
    raise AssertionError("The selected drawings did not reach Gallery as separate images")

# The embedded build reads the same app-private diagnostic log as the original editor.
adb("shell", "am", "force-stop", PACKAGE)
launch()
find("Settings", tap=True)
find("Crash and debug log", tap=True)
find("TIPSTROKE LOCAL DIAGNOSTICS")
find("Close", tap=True)

# Exercise the real credential prompt only on the disposable CI emulator.
if adb("shell", "getprop", "ro.kernel.qemu").strip() == "1":
    import uiautomator2

    pin = "483962"
    assert "set to" in adb("shell", "locksettings", "set-pin", pin).lower()
    try:
        adb("shell", "am", "force-stop", PACKAGE)
        launch()
        find("Options for Lab sketch", tap=True, scroll_gallery=True)
        find("Move to vault", tap=True)
        device = uiautomator2.connect()

        def unlock_with_emulator_pin():
            # No fingerprint is enrolled. Android opens the system PIN keypad.
            keypad = device(resourceIdMatches=r".*:id/key1")
            field = device(className="android.widget.EditText", packageNameMatches=r"com.android.(settings|systemui)")
            if not keypad.exists(timeout=3) and not field.exists:
                credential = device(textMatches=r"(?i).*use pin.*")
                if credential.exists:
                    credential.click()
            if keypad.exists(timeout=4):
                for digit in pin:
                    device(resourceIdMatches=r".*:id/key" + digit).click()
            else:
                assert field.exists(timeout=6), "Android did not show the device PIN field"
                adb("shell", "input", "text", pin)
            adb("shell", "input", "keyevent", "ENTER")

        unlock_with_emulator_pin()
        public_drawing = device(description="Options for Lab sketch")
        assert public_drawing.wait_gone(timeout=10), "Moved project remained visible"
        header = device(description="New drawing").info["bounds"]
        density = float(re.findall(r"(\d+)", adb("shell", "wm", "density"))[-1]) / 160
        x, y = round(16 * density), header["bottom"] + round(24 * density)
        device.touch.down(x, y)
        try:
            device.touch.move(x, y + round(80 * density))
            time.sleep(1)
        finally:
            device.touch.up(x, y + round(80 * density))
        unlock_with_emulator_pin()
        find("Vault", device=device)
        find("Lab sketch", tap=True, scroll_gallery=True, device=device)
        find("Tips", identifier="editor-current-tip", device=device)
        adb("shell", "input", "keyevent", "HOME")
        launch()
        find("Unlock vault", tap=True, device=device)
        unlock_with_emulator_pin()
        find("Tips", identifier="editor-current-tip", device=device)
        adb("shell", "input", "keyevent", "BACK")
        if int(adb("shell", "getprop", "ro.build.version.sdk").strip()) >= 33:
            adb("shell", "pm", "grant", PACKAGE, "android.permission.POST_NOTIFICATIONS")
        # Set a separate app passcode, then exercise the OS recovery notice
        # and verify that cancelling it keeps the original passcode usable.
        find("Vault passcode", tap=True, device=device)
        find("Choose vault passcode", device=device)
        app_code = "951370"
        adb("shell", "input", "text", app_code)
        find("Continue", tap=True, device=device)
        find("Confirm vault passcode", device=device)
        adb("shell", "input", "text", app_code)
        find("Save", tap=True, device=device)
        find("Return to gallery", device=device)
        adb("shell", "input", "keyevent", "HOME")
        launch()
        find("Unlock vault", tap=True, device=device)
        # The autofocus keyboard moves the dialog during its entrance. Tap
        # only while the unlock action still exists, then observe recovery.
        forgot = device(description="Forgot passcode?")
        start_wait = device(description="Start 24-hour wait")
        for _ in range(5):
            if start_wait.exists(timeout=1):
                break
            if forgot.exists(timeout=1):
                forgot.click()
        find("Start 24-hour wait", tap=True, device=device)
        find("Cancel reset", device=device)
        def wait_for_recovery_notice(posted):
            key = f"|{PACKAGE}|27845|"
            deadline = time.monotonic() + 10
            while True:
                notices = adb("shell", "cmd", "notification", "list")
                if (key in notices) == posted:
                    return
                if time.monotonic() >= deadline:
                    raise AssertionError(f"Expected recovery notice posted={posted}. Active keys: {notices!r}")
                time.sleep(0.25)

        wait_for_recovery_notice(True)
        find("Cancel reset", tap=True, device=device)
        find("Start 24-hour wait", device=device)
        wait_for_recovery_notice(False)
        find("Cancel", tap=True, device=device)
        find("Unlock vault", tap=True, device=device)
        find("Forgot passcode?", device=device)
        adb("shell", "input", "text", app_code)
        find("Unlock", tap=True, device=device)
        find("Return to gallery", tap=True, device=device)
        find("No drawings in the vault", device=device)
        adb("shell", "input", "keyevent", "BACK")
        find("Options for Lab sketch", scroll_gallery=True, device=device)
    finally:
        adb("shell", "locksettings", "clear", "--old", pin)
