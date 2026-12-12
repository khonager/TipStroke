"""One signed APK upgrade on a disposable Android emulator, using the released editor UI."""
import importlib.util
import json
from pathlib import Path
import subprocess
import time

from PIL import Image, ImageChops
import uiautomator2

spec = importlib.util.spec_from_file_location('compare', Path(__file__).with_name('compare-editors.py'))
c = importlib.util.module_from_spec(spec)
spec.loader.exec_module(c)
root = Path('comparison-output')
root.mkdir(exist_ok=True)
report = {}
roi = (280, 340, 490, 705)


def note(key, value):
    report[key] = value
    (root / 'upgrade-trial.json').write_text(json.dumps(report, indent=2))
    print(key, json.dumps(value), flush=True)


def capture(label):
    image = c.screenshot()
    image.save(root / (label + '.png'))
    return image


def measure(image, baseline):
    region = image.crop(roi)
    delta = ImageChops.difference(region, baseline.crop(roi))
    band_dark = []
    for i in range(32):
        band = image.crop((300, 422 + i * 7, 469, 429 + i * 7))
        band_dark.append(sum(max(rgb) < 225 for rgb in band.getdata()))
    return dict(unique=len(region.getcolors(region.width * region.height)),
                dark=sum(max(rgb) < 225 for rgb in region.getdata()),
                delta_max=max(high for _, high in delta.getextrema()),
                visible_bands=sum(n > 15 for n in band_dark))


def pinch(label, baseline):
    try:
        d = uiautomator2.connect()
        try:
            d().gesture((346, 535), (422, 535), (175, 535), (593, 535), steps=55)
        finally:
            d.stop_uiautomator()
    except Exception as exc:
        note(label + '-input-error', str(exc))
    time.sleep(2)
    note(label, measure(capture(label), baseline))


def gallery(label):
    c.shell('input', 'keyevent', 'BACK')
    c.find('Native gallery')
    time.sleep(1)
    capture(label + '-gallery')
    files = f'/data/user/0/{c.PACKAGE}/files'
    data = c.inspect_project(False, (c.shell, c.adb, files), root, label)
    note(label + '-stored', data)
    paths = c.shell('find', files, '-name', 'thumbnail.png').splitlines()
    if paths:
        out = root / (label + '-thumbnail.png')
        out.write_bytes(subprocess.check_output(['adb', 'exec-out', 'cat', paths[0]], timeout=30))
        with Image.open(out) as opened:
            tex = opened.convert('RGBA')
            white = Image.new('RGBA', tex.size, 'white')
            white.alpha_composite(tex)
            note(label + '-thumbnail', dict(size=tex.size, dark=sum(max(rgb) < 225 for rgb in white.convert('RGB').getdata())))
    return data


def cold():
    c.shell('am', 'force-stop', c.PACKAGE)
    c.start(launcher=True)
    c.tap('Untitled')
    c.find('Brushes')
    time.sleep(2)


assert c.shell('getprop', 'ro.kernel.qemu') == '1' or c.shell('getprop', 'ro.boot.qemu') == '1'
for attempt in range(4):
    subprocess.run(['adb', 'root'], check=False, timeout=30)
    c.adb('wait-for-device')
    try:
        if c.shell('id', '-u') == '0':
            break
    except subprocess.CalledProcessError:
        pass
    time.sleep(2)
assert c.shell('id', '-u') == '0'
c.adb('install', '-r', 'published/TipStroke-Flutter-Lab.apk')
c.shell('wm', 'size', '768x1024')
c.shell('wm', 'density', 165)
c.shell('settings', 'put', 'secure', 'immersive_mode_confirmations', 'confirmed')
c.shell('input', 'keyevent', 'KEYCODE_WAKEUP')
c.shell('wm', 'dismiss-keyguard')
time.sleep(5)
c.lab_fixture(8192)
blank = capture('released-empty')
for y in (360, 370, 380, 390):
    c.stroke(y, 900)
for i in range(32):
    c.stroke(425 + i * 7, 95)
time.sleep(2)
note('released-fit', measure(capture('released-fit'), blank))
prior = gallery('released')
cold()
note('released-cold-fit', measure(capture('released-cold-fit'), blank))
pinch('released-midzoom', blank)
c.shell('am', 'force-stop', c.PACKAGE)
c.adb('install', '-r', 'TipStroke-Flutter-Lab.apk')
cold()
fit = measure(capture('candidate-cold-fit'), blank)
note('candidate-cold-fit', fit)
pinch('candidate-midzoom', blank)
latest = gallery('candidate')
result = c.trial('flutter', 8192, 1)
note('candidate-fresh-stress', result)
assert not result.get('error') and result['painted_bands'] >= 28 and result['bands_back_to_painted_after_redo'] == result['painted_bands']
assert prior['layers'] == latest['layers'], 'Stored drawing changed during the upgrade or pinch'
assert fit['dark'] >= 1000 and fit['visible_bands'] >= 28, 'The same saved strokes are still missing at fit'
assert 'candidate-midzoom-input-error' not in report and report['candidate-midzoom']['dark'] > 1000, 'Zoomed strokes did not render'
