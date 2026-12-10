"""Exercise the exact Android release through system pen and keyboard key routing."""
import importlib.util
from pathlib import Path
import subprocess
import time
import xml.etree.ElementTree as ET

spec = importlib.util.spec_from_file_location('compare', Path(__file__).with_name('compare-editors.py'))
c = importlib.util.module_from_spec(spec)
spec.loader.exec_module(c)
c.OUTPUT.mkdir(exist_ok=True)


def check(stage, wanted):
    root = c.tree()
    (c.OUTPUT / (stage + '.xml')).write_bytes(ET.tostring(root, encoding='utf-8'))
    c.screenshot().save(c.OUTPUT / (stage + '.png'))
    seen = {tag for item in root.iter('node') for tag in c.labels(item)}
    print(stage, 'pen', 'Brush library' in seen, 'eraser', 'Eraser tips' in seen, flush=True)
    assert wanted in seen, f'{stage} expected {wanted}'


try:
    c.adb('install', '-r', 'TipStroke-Flutter-Lab.apk')
    c.shell('settings', 'put', 'secure', 'immersive_mode_confirmations', 'confirmed')
    c.shell('wm', 'size', '768x1024')
    c.shell('wm', 'density', 165)
    c.shell('input', 'keyevent', 'KEYCODE_WAKEUP')
    c.shell('wm', 'dismiss-keyguard')
    time.sleep(3)
    c.start(launcher=True)
    c.tap('New drawing')
    c.tap('Create')
    c.tap('Pen')
    c.find('Brush library')
    check('01-before', 'Brush library')
    for stage, source, expected in (
        ('02-keyboard', 'keyboard', 'Brush library'),
        ('03-stylus', 'stylus', 'Eraser tips'),
        ('04-stylus-again', 'stylus', 'Brush library'),
    ):
        c.shell('input', source, 'keyevent', 'KEYCODE_PAGE_UP')
        time.sleep(.4)
        check(stage, expected)
finally:
    (c.OUTPUT / 'input.txt').write_text(c.shell('dumpsys', 'input'))
    (c.OUTPUT / 'logcat.txt').write_bytes(subprocess.check_output(['adb', 'logcat', '-d', '-t', '1500']))
