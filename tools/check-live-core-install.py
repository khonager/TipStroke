"""Install the public TipStroke update through released Core and Android's installer."""
from hashlib import sha256
from pathlib import Path
import os
import re
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ET

CORE = "dev.khonager.core.dev"
TIPSTROKE = "dev.tipstroke.app"
PREVIOUS = "0.1.0-flutter.6"
TARGET = "0.1.0-flutter.7"
PROOF = Path("core-proof")


def adb(*args):
    return subprocess.check_output(["adb", *args], text=True, timeout=40).strip()


def snapshot(name):
    (PROOF / f"{name}.png").write_bytes(
        subprocess.check_output(["adb", "exec-out", "screencap", "-p"], timeout=25)
    )


def labels(node):
    return {
        label.strip().casefold()
        for attr in ("text", "content-desc", "hint")
        for label in node.get(attr, "").splitlines()
    }


def tap(node):
    left, top, right, bottom = map(int, re.findall(r"-?\d+", node.get("bounds")))
    adb("shell", "input", "tap", str((left + right) // 2), str((top + bottom) // 2))


def tree():
    try:
        # Never reuse the previous window's dump if Android is changing windows.
        adb("shell", "rm", "-f", "/sdcard/core-test-ui.xml")
        adb("shell", "uiautomator", "dump", "/sdcard/core-test-ui.xml")
        xml = adb("shell", "cat", "/sdcard/core-test-ui.xml")
        (PROOF / "last-ui.xml").write_text(xml)
        nodes = list(ET.fromstring(xml).iter("node"))
    except (subprocess.CalledProcessError, subprocess.TimeoutExpired, ET.ParseError):
        return []
    if any(n.get("resource-id") == "android:id/alertTitle"
           and "Pixel Launcher isn't responding" == n.get("text") for n in nodes):
        # A stock emulator launcher can hang on the test display override.
        # Only dismiss the launcher's system alert, never Core or TipStroke's.
        close = next(n for n in nodes if n.get("resource-id") == "android:id/aerr_close")
        tap(close)
        return []
    for node in nodes:
        if node.get("package") in {"android", "com.android.systemui"} and "got it" in labels(node):
            tap(node)
            return []
    return nodes


def find(names, *, scroll=False, timeout=50, tester=lambda node: True):
    end = time.monotonic() + timeout
    wanted = {name.casefold() for name in names}
    attempts = 0
    while time.monotonic() < end:
        nodes = tree()
        for node in nodes:
            if tester(node) and (not wanted or labels(node) & wanted):
                return node
        if scroll and nodes and attempts % 3 == 2:
            start, end_y = (1460, 870) if attempts % 12 < 7 else (700, 1490)
            adb("shell", "input", "swipe", "540", str(start), "540", str(end_y), "430")
        attempts += 1
        time.sleep(0.7)
    raise RuntimeError(f"Timed out looking for {names}")


def package_version(package):
    dump = adb("shell", "dumpsys", "package", package)
    match = re.search(r"^\s*versionName=(.+)$", dump, re.M)
    return match.group(1).strip() if match else None


def launch(package):
    adb("shell", "monkey", "-p", package, "-c", "android.intent.category.LAUNCHER", "1")


def install():
    adb("install", "previous/TipStroke-Flutter-Lab.apk")
    assert package_version(TIPSTROKE) == PREVIOUS
    adb("install", "-g", "core/app-x86_64-release.apk")
    assert package_version(CORE), "Core package was not installed"
    adb("shell", "wm", "density", "420")
    adb("shell", "wm", "size", "1080x2100")
    adb("shell", "wm", "dismiss-keyguard")
    time.sleep(5)
    launch(CORE)
    # Core 0.1.0-dev.36 paints the field hint without exposing it through
    # uiautomator. The library exposes one editable control.
    tap(find([], tester=lambda n: n.get("package") == CORE
             and n.get("class") == "android.widget.EditText"))
    adb("shell", "input", "text", "TipStroke")
    time.sleep(0.8)
    if "mInputShown=true" in adb("shell", "dumpsys", "input_method"):
        adb("shell", "input", "keyevent", "BACK")
    card = find(["TipStroke"], tester=lambda n: n.get("class") != "android.widget.EditText")
    tap(card)
    tap(find(["Development"]))
    tap(find(["Other versions"], scroll=True, timeout=70))
    find(["App versions"])
    find([PREVIOUS])
    target = find([TARGET])
    snapshot("1-core-version-picker")
    tap(target)
    find([TARGET])
    tap(find(["Install this version", "Update / reinstall", "Install"], scroll=True))
    # Core's download manager fetches the real release asset; only the earlier
    # version was passed to adb install. The actual APK under test comes from Core.
    end = time.monotonic() + 180
    confirmed = False
    while time.monotonic() < end:
        nodes = tree()
        settings_labels = set().union(*(labels(n) for n in nodes
                                        if n.get("package") == "com.android.settings"))
        if {"core dev", "allow from this source"} <= settings_labels:
            # Grant this specific released Core app the one-time Android
            # permission through the same screen a first-time user sees.
            source_toggle = next(n for n in nodes if n.get("checkable") == "true")
            if source_toggle.get("checked") == "false":
                snapshot("2a-allow-core-as-installer")
                tap(source_toggle)
            else:
                adb("shell", "input", "keyevent", "BACK")
            time.sleep(1)
            continue
        for node in nodes:
            text = labels(node)
            package = node.get("package", "")
            if package != CORE and package.startswith(("com.android.", "com.google.android.")):
                if text & {"update", "install"}:
                    snapshot("2-system-update-confirmation")
                    tap(node)
                    confirmed = True
                    break
            if package == CORE and "install downloaded apk" in text:
                tap(node)
                break
            if any("download failed." in line for line in text):
                raise RuntimeError("Core's public release download failed")
        if confirmed:
            break
        time.sleep(1)
    assert confirmed, "Android's install confirmation did not appear"
    end = time.monotonic() + 80
    while package_version(TIPSTROKE) != TARGET and time.monotonic() < end:
        time.sleep(1)
    assert package_version(TIPSTROKE) == TARGET, "Core update did not install"
    installed = adb("shell", "pm", "path", TIPSTROKE).splitlines()[0].removeprefix("package:")
    expected = Path("expected/TipStroke-Flutter-Lab.apk.sha256").read_text().split()[0]
    with tempfile.TemporaryDirectory() as tmp:
        base = Path(tmp) / "base.apk"
        adb("pull", installed, str(base))
        actual = sha256(base.read_bytes()).hexdigest()
        assert actual == expected, "Installed APK differs from the release checksum"
        signer = max(
            (Path(os.environ["ANDROID_HOME"]) / "build-tools").glob("*/apksigner"),
            key=lambda p: tuple(int(n) for n in re.findall(r"\d+", p.parent.name)),
        )
        certificates = subprocess.check_output([signer, "verify", "--print-certs", base], text=True)
    source = adb("shell", "pm", "list", "packages", "-i", TIPSTROKE)
    report = (
        f"Core {package_version(CORE)}\nSelected {TARGET} from Development → Other versions.\n"
        f"Replaced {PREVIOUS} with {package_version(TIPSTROKE)} in Android's installer.\n"
        f"Installed APK SHA-256 {actual}\n{source}\n{certificates}"
    )
    (PROOF / "installed.txt").write_text(report)
    print(report, flush=True)
    # Android can finish the install before it delivers the system-activity
    # result back to Core. Wait for Core to report the new installed version
    # before opening the app from the library's real launch button.
    end = time.monotonic() + 55
    while time.monotonic() < end:
        nodes = tree()
        if any(n.get("package") == CORE
               and any(f"installed {TARGET}" in label for label in labels(n)) for n in nodes):
            break
        done = next((n for n in nodes if n.get("package", "").endswith("packageinstaller")
                     and "done" in labels(n)), None)
        if done is not None:
            tap(done)
        elif any(n.get("package") == CORE for n in nodes):
            adb("shell", "input", "swipe", "540", "600", "540", "1550", "350")
        time.sleep(1)
    else:
        raise RuntimeError("Core did not display the updated installed version")
    snapshot("3-core-installed-version")
    tap(find(["Back"], tester=lambda n: n.get("package") == CORE))
    tap(find(["Open TipStroke"], tester=lambda n: n.get("package") == CORE))
    find(["New drawing"], tester=lambda n: n.get("package") == TIPSTROKE)
    find(["Native gallery"], tester=lambda n: n.get("package") == TIPSTROKE)
    snapshot("4-installed-flutter-gallery")


if __name__ == "__main__":
    PROOF.mkdir(exist_ok=True)
    try:
        install()
    except Exception:
        snapshot("failure")
        raise
