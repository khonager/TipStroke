"""Generate original test data with Python 3. No Procreate assets required."""
import plistlib
import struct
import zlib
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED, ZipInfo

root = Path(__file__).parent
uid = plistlib.UID


def settings(name):
    fields = {
        '$class': uid(3), 'name': uid(2), 'author': 'Fixture',
        'plotSpacing': .22, 'plotSmoothing': .18, 'shapeRotation': 1.,
        'shapeCount': .125, 'shapeScatter': .25, 'shapeAngle': .5,
        'plotJitter': .1, 'dynamicsJitterSize': .14,
        'dynamicsPressureSize': .8, 'dynamicsPressureOpacityTransfer': .4,
        'dynamicsGlazedFlow': .7, 'dynamicsTiltSize': .3,
        'grainDepth': .85, 'textureScale': .25, 'textureApplication': 1,
        'dynamicsPressureOverall': uid(4), 'wetEdgesAmount': .2,
    }
    if name == 'Atomizer':
        fields = {'$class': uid(3), 'name': uid(2), 'plotSpacingVersion': 1,
                  'plotSpacing': .047, 'plotJitter': .044, 'plotJitterLongitudinal': .044,
                  'shapeScatter': 1., 'shapeFilter': True, 'textureFilter': True,
                  'paintOpacity': .87, 'dynamicsPressureSize': .13, 'dynamicsPressureOpacity': 1.,
                  'textureScale': 2., 'textureMovement': 1., 'grainDepth': 1.,
                  'bundledShapePath': 'Sample-Spray.jpg', 'bundledGrainPath': 'Sample-Clouds.png'}
    if name == 'Spectrum':
        fields = {'$class': uid(3), 'name': uid(2), 'plotSpacing': .25,
                  'jitterSecondary': .5, 'jitterStrokeSecondary': .75,
                  'dynamicsJitterStrokeHue': .12, 'dynamicsPressureHue': .6,
                  'dynamicsTiltHue': -.2, 'dynamicsPressureSaturation': .4,
                  'dynamicsPressureSecondaryColor': 1., 'dynamicsTiltSecondaryColor': 1.}
    if name == 'Emitter':
        fields = {'$class': uid(3), 'name': uid(2), 'plotSpacingVersion': 1,
                  'plotSpacing': .0004, 'blendMode': 1, 'extendedBlend2': 3,
                  'blendGammaCorrect': True, 'shapeFilter': True, 'textureFilter': True,
                  'renderingRecursiveMixing': True, 'dynamicsPressureSize': 1.,
                  'dynamicsPressureOpacity': .2, 'textureScale': 4., 'textureMovement': 1.,
                  'bundledShapePath': 'Sample-Glow.jpg', 'bundledGrainPath': 'Sample-Clouds.png'}
    if name == 'Vapor':
        fields.update(plotSpacingVersion=1, plotSpacing=.0634, plotJitter=.1132,
                      plotJitterLongitudinal=.1132, paintSize=.55, maxSize=8.,
                      bundledShapePath='Sample-Cloud.png', bundledGrainPath='Sample-Clouds.png')
    if name == 'Paired':
        fields.update(dynamicsPressureSizeCurve=uid(9),
                      dynamicsPressureTransferModulationCurve=uid(9),
                      bundledShapePath='Pair-Grain.png',
                      bundledGrainPath='Pair-Grain.png', blendMode=2)
    return plistlib.dumps({
        '$archiver': 'NSKeyedArchiver', '$version': 100000,
        '$top': {'root': uid(1)},
        '$objects': ['$null', fields, name, {'$classname': 'SilicaBrush'},
                     {'points': uid(5)}, {'NS.objects': [uid(6), uid(7), uid(8)]},
                     {'x': 0., 'y': 0.}, {'x': .5, 'y': .25}, {'x': 1., 'y': 1.}] +
                    ([{'points': uid(10)}, {'NS.objects': [uid(11), uid(12), uid(13)]},
                      '{0, 0}', '{1, 1}', '{0.25, 0.5}'] if name == 'Paired' else []),
    }, fmt=plistlib.FMT_BINARY)


def png(rows):
    def chunk(tag, data):
        return (struct.pack('>I', len(data)) + tag + data +
                struct.pack('>I', zlib.crc32(tag + data)))
    raw = b''.join(bytes([0, *row]) for row in rows)
    return (b'\x89PNG\r\n\x1a\n' +
            chunk(b'IHDR', struct.pack('>IIBBBBB', 2, 2, 8, 0, 0, 0, 0)) +
            chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))


for suffix, folder in [('brush', ''), ('brushset', 'A/')]:
    with ZipFile(root / ('Weave.' + suffix), 'w') as archive:
        def add(path, data):
            archive.writestr(ZipInfo(path), data, compress_type=ZIP_DEFLATED)
        add(folder + 'Brush.archive', settings('Weave 絹'))
        add(folder + 'Shape.png', png([[255, 0], [255, 0]]))
        add(folder + 'Grain.png', png([[255, 0], [0, 255]]))
        add(folder + 'Reset/Brush.archive', settings('Ignore'))
        if folder:
            add('B/Brush.archive', settings('Plain'))

with ZipFile(root / 'Paired.brush', 'w') as archive:
    add('Brush.archive', settings('Paired'))
    add('Pair-Shape.png', png([[0, 255], [0, 255]]))
    add('Pair-Grain.png', png([[255, 0], [0, 255]]))
    add('Sub01/Brush.archive', settings('Secondary'))
    add('Sub01/Shape.png', png([[255, 255], [255, 255]]))

with ZipFile(root / 'Vapor.brush', 'w') as archive:
    add('Brush.archive', settings('Vapor'))

with ZipFile(root / 'Atomizer.brush', 'w') as archive:
    add('Brush.archive', settings('Atomizer'))

with ZipFile(root / 'Emitter.brush', 'w') as archive:
    add('Brush.archive', settings('Emitter'))

with ZipFile(root / 'Spectrum.brush', 'w') as archive:
    add('Brush.archive', settings('Spectrum'))

# One round stamp and a two-column stripe, repeated every eight pixels.
with ZipFile(root / 'DepthModes.brushset', 'w') as archive:
    def depth_tip(folder, name, mode):
        fields = dict(name=name, plotSpacing=1., textureScale=1 / 64,
                      textureMovement=1., grainDepth=.8,
                      grainDepthJitter=1., grainDepthMinimum=.2)
        if mode is not None:
            fields['textureApplication'] = mode
        add(folder + '/Brush.archive', plistlib.dumps({
            '$archiver': 'NSKeyedArchiver', '$version': 100000,
            '$top': {'root': uid(1)}, '$objects': ['$null', fields],
        }, fmt=plistlib.FMT_BINARY))
        add(folder + '/Grain.png', png([[0, 255], [0, 255]]))

    for name, mode in [('Texturized', 1), ('Moving', 0), ('Absent', None),
                       ('Unknown', 7), ('Invalid', '1'), ('Pair', 0)]:
        depth_tip(name, name, mode)
    depth_tip('Pair/Sub01', 'Secondary', 1.)
