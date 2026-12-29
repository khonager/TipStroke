import 'plume.dart';
import 'brush_catalog.dart';
import 'glass_finish.dart';

// Keep the tint field for older saved tips and shared packs. It is a
// suggestion in Tip Studio and never overrides the drawing ink.
Map<int, String> suggestedInks(LibraryBrush brush) {
  final saved = brush.plume?.tint ?? brush.finish?.tint;
  final colors = <int, String>{
    if (brush.plume?.fire == true) ...{
      0xffff5110: 'Orange',
      0xff167aff: 'Blue',
      0xfff52908: 'Scarlet',
    },
    if (brush.finish != null) ...{
      0xff6497cc: 'Sky',
      0xff3789be: 'Ocean',
      0xff697583: 'Steel',
    },
  };
  if (saved != null) colors.putIfAbsent(saved, () => 'Saved tint');
  return colors;
}

// A recipe changes just the controls relevant to that family. Preserve the
// artist's textures and dynamics when switching between recipes.
Map<String, Map<String, dynamic>> configurations(LibraryBrush brush) {
  if (brush.plume case final p?) {
    final variants = p.fire ? Plume.fireRecipes : Plume.furRecipes;
    return {
      for (final entry in variants.entries)
        entry.key: {
          'plume': {...entry.value.fields, ...p.accents},
          'spacing': p.fire ? .16 : (.22 * entry.value.length).clamp(.085, .24),
        },
    };
  }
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
    };
    return {
      for (final entry in finishes.entries)
        entry.key: {
          'material': {...entry.value.fields, ...?brush.finish?.accents},
          'minWidth': .54,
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

// Presentation only. Keep the individual IDs available for search, pins,
// saved tuning, exchange and historical playback.
const tipFamilies = {
  'pencil-v1': [
    'jetpack-graphite-v1',
    'experimental-graphite-block-v1',
    'experimental-carbon-dust-v1',
  ],
  'ink-v1': ['jetpack-round-v1', 'experimental-needle-flex-v1'],
  'airbrush-v1': [
    'hard-airbrush-v1',
    'jetpack-soft-v1',
    'experimental-vellum-v1',
  ],
  'calligraphy-v1': [
    'experimental-poster-nib-v1',
    'experimental-split-reed-v1',
  ],
  'manga-dots-10-v1': ['manga-dots-30-v1', 'manga-dots-50-v1'],
  'manga-hatch-v1': ['manga-crosshatch-v1', 'manga-lines-v1'],
  'experimental-glass-v1': ['experimental-liquid-glass-v1'],
  'experimental-fire-v2': ['experimental-fire-v1', 'experimental-embers-v1'],
};

List<LibraryBrush> familyShelf(List<LibraryBrush> tips, Set<String> custom, {String? activeId}) {
  final ids = tips.map((b) => b.id).toSet();
  final grouped = {
    for (final family in tipFamilies.entries)
      if (ids.contains(family.key) && !custom.contains(family.key))
        ...family.value,
  };
  return [
    for (final b in tips)
      if (b.id == activeId || !grouped.contains(b.id) || custom.contains(b.id)) b,
  ];
}
