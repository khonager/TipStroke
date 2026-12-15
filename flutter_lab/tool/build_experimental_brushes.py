"""Rebuild the portable Experimental pack with the standard Tip Studio fields."""
from base64 import b64encode
from json import dumps, loads
from math import cos, hypot, pi, sin, sqrt
from pathlib import Path

assets = Path(__file__).resolve().parents[1] / "assets" / "brushes"
stock = {b["id"]: b for b in loads((assets / "android_presets.json").read_text())}
stamp, ink = loads((assets / "new_tip_templates.json").read_text())
tips = []


def texture(inside, n=48):
    # Supersample coverage at the edge of each stamp or repeating paper tile.
    samples = (0.25, 0.75)
    data = bytes(round(255 * sum(
        inside(2 * (x + dx) / n - 1, 2 * (y + dy) / n - 1)
        for dx in samples for dy in samples) / 4)
        for y in range(n) for x in range(n))
    return dict(width=n, height=n, coverage=b64encode(data).decode())


def tip(name, description, size, base=stamp, **controls):
    preset = dict(base, id="experimental-" + name.lower().replace(" ", "-") + "-v1",
                  name=name, description=description, size=size, **controls)
    tips.append(preset)
    return preset


def mark(name, description, size, spacing, *, shape=None, paper=None,
         pressure=.55, **options):
    preset = tip(name, description, size, spacing=spacing, pressureSizeStart=pressure)
    settings = dict(stamp["stamp"], **options)
    if shape:
        settings.update(shape="IMAGE", shapeTexture=texture(shape))
    if paper:
        settings.update(grain="IMAGE", grainTexture=texture(paper), grainDepth=1)
    preset["stamp"] = settings
    return preset


tip("Needle Flex", "Press into a hairline for a sudden broad downstroke.", 24,
    stock["ink-v1"], pressureSizeStart=.02, pressureSizeExponent=1.85, speedTaper=.12)
tip("Graphite Block", "Lay the stylus over to shade with the side of the block.", 46,
    stock["pencil-v1"], tiltMode="GRADUAL", shadeSize=.82, pointSize=.72, shadeOpacity=.84)
tip("Vellum", "Layer pale soft washes by lifting the pen between passes.", 80,
    stock["airbrush-v1"], opacity=.32, hardness=.14, pressureSizeStart=.68, pressureOpacityStart=.18)
tip("Poster Nib", "A broad flat nib held at a fixed angle for lettering.", 32, ink,
    ink=dict(ink["ink"], rounding=.12, aspectRatio=.22, rotationDegrees=-38))
tip("Carbon Dust", "Broken graphite particles widen when the stylus tilts.", 23, ink,
    spacing=.33, pressureOpacityStart=.16, ink=dict(ink["ink"], particles=True,
    texture="GRAPHITE", aspectRatio=.66, tiltSize=.72, flow=.52))

mark("Split Reed", "Two flexible rails turn with your stroke.", 26, .09,
     shape=lambda x, y: abs(x) < .31 and .38 < abs(y) < .68,
     followDirection=True, flow=1, pressure=.26)
mark("Dry Rake", "Drag a comb of uneven bristles through the color.", 38, .13,
     shape=lambda x, y: abs(x) < .42 + .22 * cos(15*y) and
     abs(sin(18*y)) < .55 + .22 * sin(39*y),
     followDirection=True, grain="PAPER", grainDepth=.58, flow=.65)
mark("Sashiko", "Rounded running stitches follow each curve.", 24, 1.04,
     shape=lambda x, y: hypot(max(0, abs(x)-.54), y) < .15,
     followDirection=True, flow=1, pressure=.8)
mark("Fishbone", "Short angled chevrons turn along the stroke.", 27, .49,
     shape=lambda x, y: abs(x + abs(y)*.62 - .25) < .115 and abs(y) < .86,
     followDirection=True, flow=1)
mark("Echo Rings", "A chain of overlapping circles. Vary pressure to change the rhythm.", 32, .39,
     shape=lambda x, y: .69 < hypot(x, y) < .82, flow=1, pressure=.36)

mark("Wave Screen", "A seamless repeating wave fixed to the page.", 60, .16,
     paper=lambda x, y: abs(sin(2*pi*y + 1.8*cos(pi*x))) < .42,
     grainScale=30, flow=1)
mark("Diamond Mesh", "Crossed diagonal threads stay aligned between strokes.", 58, .17,
     paper=lambda x, y: min(abs(sin(pi*(x+y))), abs(sin(pi*(x-y)))) < .23,
     grainScale=22, flow=1)
mark("Stardust", "Scatter sharp four-point highlights over a dark wash.", 27, .52,
     shape=lambda x, y: sqrt(abs(x)) + sqrt(abs(y)) < 1,
     sizeJitter=.76, scatter=.96, rotationJitter=22, count=3, flow=1)
mark("Tea Leaves", "A spray of pointed leaves with cut-out veins. Try a saturated green.", 26, .42,
     shape=lambda x, y: abs(y) < .44*(1-x*x) and (abs(y) > .052 or abs(x) > .66),
     rotationJitter=68, followDirection=True, scatter=.76, count=2,
     sizeJitter=.45, hueJitter=.065, saturationJitter=.32, flow=.95)
mark("Confetti", "Small paper strips tumble through related hues. Start with a bright color.", 15, .55,
     shape=lambda x, y: abs(x) < .76 and abs(y) < .26,
     scatter=1.55, count=3, rotationJitter=180, sizeJitter=.51,
     hueJitter=.29, saturationJitter=.26, flow=.95)

pack = dict(format="tipstroke-brush-pack", version=1, name="Experimental", brushes=tips)
(assets / "Experimental.tipbrushpack").write_text(dumps(pack, separators=(",", ":")) + "\n")
