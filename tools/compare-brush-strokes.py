"""Measure registered, equal-size transparent sRGB stroke exports. Requires Pillow."""
import argparse
import json

from PIL import Image, ImageChops, ImageStat


def read(path):
    with Image.open(path) as image:
        if image.format != 'PNG' or image.mode != 'RGBA':
            raise ValueError(f'{path} must be an RGBA PNG')
        if image.width * image.height > 16777216:
            raise ValueError('Use a smaller reference canvas')
        return image.convert('RGBa')  # Premultiply to ignore RGB in transparent pixels.


def compare(reference, candidate):
    if reference.size != candidate.size:
        raise ValueError('Export equal-sized canvases without resizing or cropping')
    a, b = reference.getchannel(3), candidate.getchannel(3)
    union = ImageChops.lighter(a, b).point(lambda v: 255 if v else 0)
    if not a.getbbox():
        raise ValueError('Reference is empty')
    error = ImageChops.difference(reference, candidate)
    stats = ImageStat.Stat(error, union)
    return {
        'bounds_reference': a.getbbox(),
        'bounds_candidate': b.getbbox(),
        'alpha_mass_ratio': ImageStat.Stat(b).sum[0] / ImageStat.Stat(a).sum[0],
        'mean_absolute_premultiplied_rgba_8bit': stats.mean,
        'max_absolute_premultiplied_rgba_8bit': [pair[1] for pair in stats.extrema],
        'exact_premultiplied_match': not any(stats.sum),
    }


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('reference')
    parser.add_argument('candidate')
    args = parser.parse_args()
    print(json.dumps(compare(read(args.reference), read(args.candidate)), indent=2))
