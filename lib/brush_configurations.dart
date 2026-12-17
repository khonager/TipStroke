import 'brush_catalog.dart';
import 'glass_finish.dart';

// A recipe changes just the controls relevant to that family. Preserve the
// artist's textures and dynamics when switching between recipes.
Map<String, Map<String, dynamic>> configurations(LibraryBrush brush) {
  if (brush.style == TipStyle.pixel) {
    return {
      'Pixel pencil': {'pixelMode': 'pencil'},
      'Pixel line': {'pixelMode': 'line'},
      'Dither': {'pixelMode': 'dither'},
    };
  }
  if (brush.style == TipStyle.glass) {
    final finishes = {
      'Clear glass': GlassFinish(.06, .68, .94, .32, 0, .52),
      'Soap': GlassFinish(.018, .45, 1, .21, 325, .85, 0xff6497cc),
      'Water': GlassFinish(.13, .5, .92, .4, 14, .32, 0xff3789be),
      'Chrome': GlassFinish(.99, 1, 1, .92, 52, .1, 0xff697583),
      'Gel': GlassFinish(.55, .53, .85, .67, 25, .48),
      'Blood': GlassFinish(.91, .82, .78, .26, 16, .6, 0xff950d25),
      'Sweat': GlassFinish(.035, .38, .98, .46, 344, .67, 0xff65879d),
      'Urine': GlassFinish(.34, .48, .7, .5, 20, .62, 0xffe6ae27),
      'Semen': GlassFinish(.78, .32, .96, .58, 355, .28, 0xffebe6d9),
    };
    return {
      for (final entry in finishes.entries)
        entry.key: {
          'material': entry.value.fields,
          'minWidth': entry.key == 'Sweat' ? .1 : .54,
        },
    };
  }
  if (brush.pencil)
    return {
      'Fine point': {
        'size': 7,
        'pointSize': .62,
        'grain': .44,
        'shadeSize': .75,
        'shadeOpacity': .42,
        'minWidth': .14,
      },
      'Sketch': {
        'size': 14,
        'pointSize': 1.0,
        'grain': .84,
        'shadeSize': 1.6,
        'shadeOpacity': .62,
        'minWidth': .24,
      },
      'Broad graphite': {
        'size': 32,
        'pointSize': 1.45,
        'grain': 1.0,
        'shadeSize': 3.3,
        'shadeOpacity': .76,
        'minWidth': .44,
      },
    };
  if (brush.style == TipStyle.airbrush)
    return {
      'Mist': {'size': 140, 'hardness': .05, 'opacity': .28},
      'Soft shadow': {'size': 96, 'hardness': .28, 'opacity': .6},
      'Hard edge': {'size': 48, 'hardness': .9, 'opacity': .95},
    };
  if (brush.style == TipStyle.stamp)
    return {
      'Trail': {'spacing': .18, 'opacity': .65},
      'Spaced': {'spacing': 1.15, 'opacity': 1.0},
    };
  if (brush.glassStroke) return {};
  return {
    'Fine': {
      'size': 6,
      'minWidth': .12,
      'widthExponent': 1.4,
      'stabilization': .15,
    },
    'Flex': {
      'size': 26,
      'minWidth': .08,
      'widthExponent': .72,
      'stabilization': .35,
    },
    'Even': {
      'size': 32,
      'minWidth': 1.0,
      'widthExponent': 1.0,
      'stabilization': .5,
    },
  };
}
