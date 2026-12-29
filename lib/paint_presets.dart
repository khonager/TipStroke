import 'dart:convert';

import 'brush_catalog.dart';
import 'stamp_dynamics.dart';

/// Original TipStroke recipes. No image library or special renderer required.
List<LibraryBrush> paintPresets() => [
  _paint(
    'round-oil',
    'Loaded Round',
    'Press for opaque color. Lift to reload the brush.',
    size: 32,
    spacing: .16,
    hardness: .78,
    flow: .68,
    width: .32,
    charge: .98,
    attack: .62,
    dilution: .06,
    pull: .32,
    grade: .48,
  ),
  _paint(
    'flat-bristle',
    'Flat Bristle',
    'Turn the stroke to steer the bristles. Light pressure leaves broken tracks.',
    size: 40,
    spacing: .115,
    hardness: 1,
    flow: .61,
    width: .6,
    charge: .68,
    attack: .44,
    dilution: .12,
    pull: .42,
    grade: .74,
    bristles: true,
    paper: .26,
  ),
  _paint(
    'wash',
    'Watercolor Wash',
    'Build transparent layers with a broad, soft edge and a little paper texture.',
    size: 54,
    spacing: .18,
    hardness: .38,
    flow: .50,
    width: .54,
    charge: .66,
    attack: .28,
    dilution: .57,
    pull: .22,
    grade: -.38,
    edge: .36,
    variation: .065,
    paper: .28,
  ),
  _paint(
    'mixer',
    'Color Mixer',
    'Start on painted color and pull it into a new area on the same layer.',
    size: 36,
    spacing: .14,
    hardness: .37,
    flow: .38,
    width: .5,
    charge: .035,
    attack: .14,
    dilution: .23,
    pull: 1,
    grade: -.25,
  ),
];

LibraryBrush _paint(
  String id,
  String name,
  String description, {
  required double size,
  required double spacing,
  required double hardness,
  required double flow,
  required double width,
  required double charge,
  required double attack,
  required double dilution,
  required double pull,
  required double grade,
  double variation = 0,
  double paper = 0,
  double edge = 0,
  bool bristles = false,
}) => LibraryBrush.fromPackage({
  'format': 'tipstroke-brush',
  'schemaVersion': 4,
  'version': 2,
  'engine': 'INK',
  'id': 'paint-$id-v1',
  'name': name,
  'author': 'TipStroke',
  'description': description,
  'previewMode': 'Stroke',
  'size': size,
  'opacity': 1,
  'hardness': hardness,
  'spacing': spacing,
  'stabilization': .12,
  'pressureSizeStart': width,
  'pressureSizeEnd': 1,
  'pressureSizeExponent': 1,
  'pressureOpacityStart': .42,
  'pressureOpacityEnd': 1,
  'pressureOpacityExponent': 1,
  'speedTaper': 0,
  'pointSize': 1,
  'tiltSensitivity': 1,
  'shadeSize': 0,
  'shadeOpacity': 1,
  'grain': 0,
  'shadeStart': .5,
  'shadeTransition': .4,
  'stamp': <String, dynamic>{
    ...StampDynamics({
      'wetPaint': true,
      'charge': charge,
      'attack': attack,
      'pull': pull,
      'dilution': dilution,
      'grade': grade,
      'wetVariation': variation,
      'wetEdge': edge,
      'followDirection': bristles,
    }).package,
    'transfer': 'Intense blending',
    'shape': bristles ? 'IMAGE' : 'ROUND',
    if (bristles) ...{
      'smoothShape': true,
      'shapeTexture': <String, dynamic>{
        'width': 32,
        'height': 32,
        'coverage': _bristleCoverage,
      },
    },
    'rotationDegrees': bristles ? 90 : 0,
    'aspectRatio': bristles ? .38 : 1,
    'grain': paper > 0 ? 'PAPER' : 'NONE',
    'grainDepth': paper,
    'grainScale': 64,
    'grainPlacement': 'CANVAS',
    'flow': flow,
    'tiltSize': 0,
  },
});

// Uneven tufts in local nib coordinates. Encode once as an ordinary editable
// 1 KiB shape so copies and exported tips need no special runtime behavior.
final _bristleCoverage = base64Encode([
  for (int y = 0; y < 32; y++)
    for (int x = 0; x < 32; x++)
      if (y < (x * 7) % 6 || y > 31 - (x * 3) % 7)
        0
      else if (const {2, 6, 7, 11, 14, 20, 24, 25, 29}.contains(x))
        18
      else
        160 + (x * 39) % 96,
]);
