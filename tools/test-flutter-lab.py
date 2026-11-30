"""Open the signed build through the Android gallery and exercise its Flutter editor."""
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
adb("shell", "am", "start", "-W", "-n", "dev.tipstroke.app/.MainActivity")
find("Flutter drawing lab", tap=True)
find("Pen", tap=True)
size = adb("shell", "wm", "size")
width, height = map(int, re.findall(r"(\d+)x(\d+)", size)[-1])
adb("shell", "input", "swipe", str(width//3), str(height//2), str(width*2//3), str(height//2), "250")
for tool in ("Eraser", "Smudge", "Select", "Pencil"):
    find(tool, tap=True)
with open("flutter-drawing-lab.png", "wb") as capture:
    subprocess.run(["adb", "exec-out", "screencap", "-p"], stdout=capture, check=True)
