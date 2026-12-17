"""Rebuild the bundled Experimental and optional Fluids packs with the standard Tip Studio fields."""
from base64 import b64encode
from json import dumps, loads
from math import atan2, cos, hypot, pi, sin, sqrt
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


# Keep the original stamp ID available for previously saved Fire settings.
line = {key: value for key, value in stamp.items() if key != "stamp"}
for name, description, spacing, plume in [
    ("Fur", "Follow the coat with overlapping tufts.", .22,
     dict(length=.95, density=.8, bend=.42, width=.48, variation=.56, kind="fur")),
    ("Fire", "Drag across the base to build a glowing flame.", .16,
     dict(length=1.12, density=.66, bend=.54, width=.67, variation=.68,
          kind="fire", tint=0xffff5110)),
]:
    preset = tip(name, description, 76, line, spacing=spacing, stabilization=.18,
                 pressureSizeStart=.28, pressureOpacityStart=.38, plume=plume)
    preset["id"] = f"experimental-{name.lower()}-v2"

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

# Effects use opacity masks so artists can choose their own palette.
def clamp(v):
    return min(1, max(0, v))


def ripple(x, y):
    r = hypot(x, 3.4*y)
    return max(clamp(1-abs(r-.88)*10), .72*clamp(1-abs(r-.5)*9))


def water(x, y):
    # Periodic distortion keeps the highlights continuous across tile edges.
    u = pi*x + .48*sin(2*pi*y) + .21*sin(pi*(2*x+y))
    v = pi*y + .36*cos(2*pi*x) + .29*sin(pi*(x-y))
    return clamp(1-abs(sin(2*u)+sin(2*v)+.55*cos(u-v))*2.5)**2


def foam(x, y):
    beads = [(-.42, .12, .28), (.14, -.28, .36), (.51, .29, .21),
             (-.36, -.54, .12), (.04, .48, .16), (.68, -.42, .09)]
    return max(clamp(1-abs(hypot(x-a, y-b)-r)*12) for a, b, r in beads)


mark("Water Light", "Paint pale blue over deep water for a net of rippling reflections.",
     84, .19, paper=water, grainScale=102, flow=.74, pressure=.65)
mark("Rain Ripples", "Tap once for concentric ripples or skim across a pond.", 56, .68,
     shape=ripple, scatter=.32, sizeJitter=.44, opacityJitter=.4, flow=1)
tip("Bubbles", "Tap for a soap bubble. Drag to stretch it, press to inflate it.",
    44, stock["ink-v1"], bubble="soap", pressureSizeStart=.64, speedTaper=0)
mark("Sea Foam", "Trace the crest of a wave in white or pale turquoise.", 32, .28,
     shape=foam, rotationJitter=180, sizeJitter=.51, scatter=.35, flow=.9)
mark("Driving Rain", "Sweep sideways to lay in slanted rain streaks.", 36, .34,
     shape=lambda x, y: clamp(1-abs(x+.34*y)*14)*clamp((.9-abs(y))*5),
     count=3, scatter=1.1, sizeJitter=.53, opacityJitter=.57, rotationJitter=4)


def fire(x, y):
    # Each tongue has a broad base and a curved, narrowing tip.
    def tongue(center, top, width, lean):
        t = (y-top)/(.77-top)
        if not 0 < t < 1:
            return 0
        axis = center + lean*(1-t)*cos(6*t)
        radius = width*t**.9*sqrt(1-t)
        return clamp((1-abs(x-axis)/radius)*3)*(.5+.5*t)
    return max(tongue(0, -.96, .91, .21), tongue(-.36, -.45, .62, -.16),
               tongue(.4, -.31, .56, .15))


def smoke(x, y):
    warp = sin(6*x + 2*sin(4*y)) * cos(5*y - 3*x)
    return clamp(1-hypot(x, y)*1.23 + .2*warp)**1.5


legacy_fire = mark("Fire", "Draw sideways in orange, then layer a thinner yellow stroke along the base.",
     63, .22, shape=fire, sizeJitter=.53, rotationJitter=15, hueJitter=.06,
     pressure=.62, flow=.94, scatter=.065)
legacy_fire["name"] = "Fire stamp"
mark("Embers", "Scatter hot flecks above a flame using a bright amber color.", 14, .74,
     shape=lambda x, y: clamp(1-hypot(x*3, y*1.25)**2),
     rotationJitter=39, count=4, scatter=2, sizeJitter=.67, hueJitter=.08, flow=1)
mark("Smoke", "Build translucent billows in several slow passes.", 66, .22,
     shape=smoke, rotationJitter=180, sizeJitter=.38, scatter=.21,
     opacityJitter=.46, flow=.41, pressure=.73)


def snow(x, y):
    # Fold six identical branches into one sector.
    a = (atan2(y, x)+pi/6) % (pi/3) - pi/6
    r = hypot(x, y)
    u, v = r*cos(a), r*abs(sin(a))
    return (u < .92 and v < .048 or
            v < .205 and min(abs(u-v-.32), abs(u-v-.57)) < .056)


def bolt(x, y):
    # Two tapered halves meet at a jagged step.
    if y < 0:
        x, y = -x, -y
    return y < .94 and abs(x - (.19-.64*y)) < .29*(1-y/.94)


mark("Snowflakes", "Scatter six-point crystals at different sizes and angles.", 32, .65,
     shape=snow, scatter=.92, rotationJitter=30, sizeJitter=.57, flow=1)
mark("Lightning", "Stamp sharp zigzag bolts in a contrasting color.", 37, .88,
     shape=bolt, scatter=.24, rotationJitter=12, sizeJitter=.38, flow=1)
mark("Aurora", "Sweep a curtain of shifting light across a dark sky.", 78, .063,
     shape=lambda x, y: clamp(1-abs(x)*4)*clamp(1-abs(y-.32)*(.88 if y < .32 else 4))**2,
     hueJitter=.14, sizeJitter=.36, rotationJitter=6, pressure=.77, flow=.55)
mark("Star Trail", "Draw a glowing trail with a soft halo and a bright center.", 25, .17,
     shape=lambda x, y: clamp(1-hypot(x, y))**3, hueJitter=.065,
     flow=.91, sizeJitter=.3, scatter=.1)

tip("Liquid Glass", "Drag one glossy ribbon. Pressure changes its width. Tap for a round drop.",
    58, stock["ink-v1"], bubble="ribbon", pressureSizeStart=.54, speedTaper=0)

tip("Glass", "Shape glossy drops and ribbons. Tune the film, rim and reflections in Tip Studio.",
    58, stock["ink-v1"], bubble="ribbon", pressureSizeStart=.54, speedTaper=0,
    material=dict(body=.06, rim=.68, shine=.94, width=.32, angle=0, curve=.52))

pack = dict(format="tipstroke-brush-pack", version=1, name="Experimental", brushes=tips)
(assets / "Experimental.tipbrushpack").write_text(dumps(pack, separators=(",", ":")) + "\n")

# This file is distributed separately and is not a Flutter asset.
tips = []
for name, description, body, rim, shine, width, angle, curve, tint in [
    ("Blood", "Deep red drops and glossy trails.", .91, .82, .78, .26, 16, .6, 0xff950d25),
    ("Sweat", "Clear beads with a fine, cool trickle.", .035, .38, .98, .46, 344, .67, 0xff65879d),
    ("Urine", "Translucent golden liquid.", .34, .48, .7, .5, 20, .62, 0xffe6ae27),
    ("Semen", "Milky trails with broad reflections.", .78, .32, .96, .58, 355, .28, 0xffebe6d9),
]:
    tip(name, description, 58, stock["ink-v1"], bubble="ribbon",
        pressureSizeStart=.1 if name == "Sweat" else .54, speedTaper=0,
        material=dict(body=body, rim=rim, shine=shine, width=width, angle=angle,
                      curve=curve, tint=tint))

optional = assets.parents[1] / "packs"
optional.mkdir(exist_ok=True)
pack = dict(format="tipstroke-brush-pack", version=1, name="Fluids", brushes=tips)
(optional / "Fluids.tipbrushpack").write_text(dumps(pack, separators=(",", ":")) + "\n")
