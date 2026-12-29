"""Prove an in-place signed upgrade on a disposable Android CI emulator."""
from io import BytesIO
import os
import re
import subprocess
import time
from xml.etree import ElementTree

from PIL import Image
from android_ui_labels import labels

APP = 'dev.tipstroke.app'


def adb(*args):
    return subprocess.check_output(['adb', *args], text=True, timeout=120)


def tap(node):
    x, y, r, b = map(int, re.findall(r'-?\d+', node.get('bounds')))
    adb('shell', 'input', 'tap', str((x+r)//2), str((y+b)//2))


def await_ui(name, click=False):
    end = time.monotonic() + 70
    seen = None
    while time.monotonic() < end:
        try:
            adb('shell', 'uiautomator', 'dump', '/sdcard/stable-smoke.xml')
            tree = ElementTree.fromstring(adb('shell', 'cat', '/sdcard/stable-smoke.xml'))
        except (ElementTree.ParseError, subprocess.CalledProcessError):
            time.sleep(1)
            continue
        current = [(node.get('package'), sorted(labels(node))) for node in tree.iter('node') if labels(node)]
        if seen != current:
            print('Waiting for', name, current[:18], flush=True)
            seen = current
        for node in tree.iter('node'):
            owner = node.get('package')
            # Acknowledge only the emulator's first-use immersive tutorial.
            if owner in ('android', 'com.android.systemui') and node.get('text') in ('Got it', 'GOT IT'):
                tap(node)
                break
            if owner == APP and (name in labels(node) or node.get('tooltipText') == name):
                if click:
                    tap(node)
                return
        time.sleep(.4)
    print(adb('logcat', '-d', '-s', 'AndroidRuntime:E', 'flutter:E')[-1800:], flush=True)
    raise RuntimeError(f'Missing {name} on disposable emulator')


def visible_ink():
    # Locate the test stroke independent of differences in chrome or insets.
    for _ in range(14):
        data = subprocess.check_output(['adb', 'exec-out', 'screencap', '-p'], timeout=25)
        image = Image.open(BytesIO(data)).convert('RGB')
        w, h = image.size
        start, stop = w*43//100, w*57//100
        for y in range(h//3, h*2//3):
            dark = sum(max(image.getpixel((x, y))) < 165 for x in range(start, stop))
            if dark < (stop-start)*.65:
                continue
            if all(sum(min(image.getpixel((x, k))) > 238 for x in range(start, stop))
                   > (stop-start)*.85 for k in (y-25, y+25)):
                return
        time.sleep(.5)
    raise RuntimeError('The gallery entry opened without the original test stroke')


if __name__ == '__main__':
    if os.environ.get('GITHUB_ACTIONS') != 'true' or adb('shell', 'getprop', 'ro.boot.qemu').strip() != '1':
        raise SystemExit('Requires a disposable GitHub Actions emulator')
    adb('shell', 'wm', 'dismiss-keyguard')
    adb('shell', 'am', 'wait-for-broadcast-idle')
    # v0.1.2 only exposes the text of New drawing above 410 logical
    # pixels. The default emulator uses a 320px icon-only layout.
    adb('shell', 'wm', 'size', '900x1280')
    adb('shell', 'wm', 'density', '160')
    previous = 0
    for package, version in [('v0.1.2', '0.1.2'), ('dev', '0.1.3-dev.220715342'), ('v0.1.3', '0.1.3')]:
        print('Installing', package, flush=True)
        adb('install', *(['-r'] if previous else []), f'TipStroke-{package}.apk')
        info = adb('shell', 'dumpsys', 'package', APP)
        code = int(re.search(r'versionCode=(\d+)', info)[1])
        if code <= previous or re.search(r'versionName=([^\s]+)', info)[1] != version:
            raise RuntimeError('Incompatible version')
        result = adb('shell', 'am', 'start', '-W', '-a', 'android.intent.action.MAIN',
            '-c', 'android.intent.category.LAUNCHER', '-n', APP+'/.MainActivity')
        print(result, flush=True)
        if 'Status: ok' not in result:
            raise RuntimeError('Activity failed to start')
        if not previous:
            await_ui('New drawing', True)
            await_ui('Create', True)
            await_ui('Canvas actions')
            w, h = map(int, re.findall(r'(\d+)x(\d+)', adb('shell', 'wm', 'size'))[-1])
            adb('shell', 'input', 'stylus', 'swipe', str(w//3), str(h//2), str(2*w//3), str(h//2), '400')
        else:
            await_ui('Untitled', True)
            await_ui('Canvas actions')
        visible_ink()
        adb('shell', 'input', 'keyevent', 'BACK')
        await_ui('New drawing')
        await_ui('Untitled')
        adb('shell', 'am', 'force-stop', APP)
        print('Ink visible and saved in', version, code, flush=True)
        previous = code
