"""Inspect the sparse tiles emitted by the installed Android editors on a benchmark emulator."""
from functools import lru_cache
import io
import json
from pathlib import Path
import tempfile
import zlib

from PIL import Image, ImageChops


def layer_coverage(tiles, width, height, preview):
    """Count original alpha pixels without allocating a canvas-size bitmap."""
    count = strong = occupied = 0
    bounds = grid = None

    def union(a, b):
        if a is None:
            return b
        return [min(a[0], b[0]), min(a[1], b[1]), max(a[2], b[2]), max(a[3], b[3])]

    for tx, ty, alpha in tiles:
        sx, sy = tx * alpha.width, ty * alpha.height
        if not (0 <= sx < width and 0 <= sy < height):
            raise ValueError(f"Tile {tx},{ty} is outside {width}x{height}")
        clipped = alpha.crop((0, 0, min(alpha.width, width - sx), min(alpha.height, height - sy)))
        box = clipped.getbbox()
        if box is None:
            continue
        hist = clipped.histogram()
        occupied += 1
        count += sum(hist[1:])
        strong += sum(hist[25:])
        bounds = union(bounds, [sx + box[0], sy + box[1], sx + box[2], sy + box[3]])
        grid = union(grid, [tx, ty, tx + 1, ty + 1])
        area = tuple(round(v * scale) for v, scale in zip(
            (sx, sy, sx + clipped.width, sy + clipped.height),
            (preview.width / width, preview.height / height) * 2))
        if area[2] > area[0] and area[3] > area[1]:
            patch = clipped.resize((area[2] - area[0], area[3] - area[1]), Image.Resampling.BOX)
            preview.paste(ImageChops.lighter(preview.crop(area), patch), area)
    return dict(nontransparent_pixels=count, pixels_alpha_over_24=strong, nonempty_tiles=occupied,
                ink_bounds_exclusive=bounds, tile_grid_bounds_exclusive=grid)


def inspect_project(native, device, destination, editor):
    shell, adb, files = device
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        if native:
            paths = [p for p in shell("find", files + "/drawings", "-name", "manifest.json").splitlines()
                     if "/." not in p]
        else:
            paths = shell("find", files + "/flutter-ink-lab/projects", "-name", "sketch.bin").splitlines()
        if len(paths) != 1:
            raise ValueError(f"Expected one saved {editor} project, found {paths}")
        source = paths[0]
        manifest = json.loads(shell("cat", source))
        folder = source.rsplit("/", 1)[0]
        if native:
            width, height = manifest["widthPx"], manifest["heightPx"]
            name = manifest["name"]
        else:
            if manifest.get("format") != "tipstroke.tiles" or manifest["version"] != 1:
                raise ValueError("Unrecognized Flutter tile manifest")
            width, height = manifest["width"], manifest["height"]
            name = shell("cat", folder + "/name.txt")
            blobs = root / "blobs"
            adb("pull", source + ".tiles", str(blobs))
            # The shipped sketch uses 128 px tiles and a fixed 8192/128 row stride.
            @lru_cache(maxsize=32)
            def alpha_tile(blob):
                raw = zlib.decompress((blobs / blob).read_bytes())
                if len(raw) != 128 * 128 * 4:
                    raise ValueError(f"Invalid Flutter tile blob {blob}")
                return Image.frombytes("L", (128, 128), raw[3::4])

        scale = min(1.0, 640 / max(width, height))
        preview = Image.new("L", (max(1, round(width * scale)), max(1, round(height * scale))))
        records = []
        for i, layer in enumerate(manifest["layers"]):
            if native:
                directory = root / f"native-{i}"
                remote = f"{folder}/layers/{layer['id']}/tiles"
                if shell("sh", "-c", f"'test -d {remote} && echo yes || echo no'") == "yes":
                    adb("pull", remote, str(directory))
                def images():
                    for path in directory.glob("*.png"):
                        x, y = map(int, path.stem.split("_"))
                        with Image.open(path) as image:
                            yield x, y, image.convert("RGBA").getchannel("A")
                tiles = images()
                label = layer.get("name")
            else:
                tiles = ((int(k) % 64, int(k) // 64, alpha_tile(blob))
                         for k, blob in layer["tiles"].items())
                label = layer.get("metadata", {}).get("name")
            records.append(dict(name=label, **layer_coverage(tiles, width, height, preview)))
        # Save black coverage on white paper, area averaged from the original stored pixels.
        ImageChops.invert(preview).save(destination / f"{editor}-stored-coverage.png")
        return dict(width=width, height=height, name=name, layers=records)
