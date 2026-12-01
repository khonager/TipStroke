"""Open the signed build through the Android gallery and exercise its Flutter editor."""
from io import BytesIO

from PIL import Image

import re
import subprocess
import time
import xml.etree.ElementTree as ET


def adb(*args):
    return subprocess.check_output(["adb", *args], text=True)


def find(label, tap=False):
    for _ in range(25):
        try:
            adb("shell", "uiautomator", "dump", "/sdcard/lab-ui.xml")
            root = ET.fromstring(adb("shell", "cat", "/sdcard/lab-ui.xml"))
            if "could not be" in ET.tostring(root, encoding="unicode").lower():
                print(adb("logcat", "-d", "-s", "flutter:I"), flush=True)
                raise RuntimeError("Flutter reported a sketch storage error")
            for node in root.iter("node"):
                if label in (node.get("text"), node.get("content-desc")):
                    if tap:
                        x, y, right, bottom = map(int, re.findall(r"-?\d+", node.get("bounds")))
                        adb("shell", "input", "tap", str((x + right) // 2), str((y + bottom) // 2))
                    return
        except (ET.ParseError, subprocess.CalledProcessError):
            pass
        time.sleep(1)
    print(adb("shell", "cat", "/sdcard/lab-ui.xml"), flush=True)
    print(adb("logcat", "-d", "-s", "AndroidRuntime:E", "flutter:E"), flush=True)
    raise RuntimeError(f"Could not find {label} in Android accessibility tree")


adb("install", "-r", "TipStroke-Flutter-Lab.apk")
def open_lab():
    adb("shell", "am", "start", "-W", "-a", "android.intent.action.MAIN",
        "-c", "android.intent.category.LAUNCHER", "-n", "dev.tipstroke.app/.MainActivity")
    find("Native gallery")


open_lab()
find("New drawing", tap=True)
find("Create", tap=True)
find("Pen", tap=True)
size = adb("shell", "wm", "size")
width, height = map(int, re.findall(r"(\d+)x(\d+)", size)[-1])
adb("shell", "input", "swipe", str(width//3), str(height//2), str(width*2//3), str(height//2), "250")
for tool in ("Eraser", "Smudge", "Select", "Pencil"):
    find(tool, tap=True)
# Relaunch a new process so the only source of painted pixels is the saved sketch.
adb("shell", "am", "force-stop", "dev.tipstroke.app")
open_lab()
find("Untitled", tap=True)
find("Pen")
for attempt in range(15):
    capture = subprocess.check_output(["adb", "exec-out", "screencap", "-p"])
    paper = Image.open(BytesIO(capture)).convert("RGB")
    # Sample the center of the white paper around the horizontal pen stroke.
    center = paper.crop((width * 2 // 5, height * 2 // 5, width * 3 // 5, height * 3 // 5))
    if sum(max(pixel) < 95 for pixel in center.getdata()) > width // 3 and sum(min(pixel) > 245 for pixel in center.getdata()) > center.width * center.height // 2:
        break
    time.sleep(1)
else:
    print(adb("logcat", "-d", "-s", "flutter:I"), flush=True)
    raise AssertionError("The pen stroke did not survive force-stop and relaunch")
with open("flutter-drawing-lab.png", "wb") as output:
    output.write(capture)
