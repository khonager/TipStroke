import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'brush_catalog.dart';
import 'brush_source.dart';
import 'paint_presets.dart';
import 'sketch.dart';
import 'stamp_dynamics.dart';

/// A scratch pen and a fixed input packet in a tile-aligned document. A case
/// is shared across modes. No installed tip or gallery layer is a target.
class InkCase {
  const InkCase({
    required this.id,
    required this.brush,
    required this.size,
    required this.points,
    this.packet = 2,
    this.width = 384,
    this.height = 256,
    this.zoom = 1,
    this.rotation = 0,
    this.seed = 0x54a13,
    this.color = 0xff19c95b,
  });

  final String id;
  final LibraryBrush brush;
  final int size, seed, color, packet, width, height;
  final double zoom, rotation;
  final List<RevealPoint> points;
}

// Equal timestamps across schedulers, independent of measured frame delays.
// The short arc accelerates and decelerates. The longer sweep crosses itself.
List<RevealPoint> _path(bool sweep, {Offset center = const Offset(192, 128)}) {
  final count = sweep ? 16 : 8;
  final result = <RevealPoint>[];
  for (int i = 0; i <= count; i++) {
    final phase = math.pi * i / count;
    final point =
        center +
        (sweep
            ? Offset(68 * math.sin(2 * phase), 26 * math.sin(4 * phase))
            : Offset(-58 * math.cos(phase), 14 * math.sin(2 * phase)));
    final micros = (i * 1000000 / 120).round();
    final delta = i == 0 ? Offset.zero : point - result.last.point;
    result.add((
      point: point,
      pressure: .69 + .27 * math.cos(2 * phase - .9),
      tilt: .18 + .62 * i / count,
      direction: delta.direction,
      speed: i == 0
          ? 0
          : delta.distance * 1000000 / (micros - result.last.micros),
      micros: micros,
    ));
  }
  return List.unmodifiable(result);
}

// A radial nib with fine parallel ridges and canvas grain. It deliberately
// stays axis aligned so Row cache has real work on an empty installation.
LibraryBrush _texture(LibraryBrush template) {
  final tip =
      LibraryBrush.fromPackage(
          template.package()
            ..['id'] = 'test-ridged-nib'
            ..['name'] = 'Ridged nib',
        )
        ..dynamics = StampDynamics({
          'sizeJitter': .1,
          'spacingJitter': .14,
          'grainOffset': 1,
        })
        ..hardness = 1
        ..spacing = .08
        ..transfer = 'Standard'
        ..smoothShape = true
        ..grainType = 'PAPER'
        ..grainDepth = .52
        ..grainScale = 52;
  const side = 64;
  final coverage = Uint8List(side * side);
  for (int y = 0; y < side; y++) {
    final v = (y + .5) / 32 - 1;
    final ridge = .8 + .2 * math.cos(12 * math.pi * v);
    for (int x = 0; x < side; x++) {
      final u = (x + .5) / 32 - 1;
      final weight = (1 - u * u - v * v).clamp(0.0, 1.0);
      coverage[y * side + x] = (255 * ridge * weight).round();
    }
  }
  setBrushSource(tip, (
    width: side,
    height: side,
    coverage: coverage,
  ), grain: false);
  return tip;
}

List<LibraryBrush> _select(List<LibraryBrush> installed, LibraryBrush? active) {
  bool stamp(LibraryBrush b) => b.usesStamps && b.dynamics != null;
  bool imported(LibraryBrush b) =>
      b.source.containsKey('shapeOrigin') ||
      b.source.containsKey('grainOrigin') ||
      b.source.containsKey('importedSet') ||
      b.id.startsWith('procreate-') ||
      b.id.startsWith('user-');
  final candidates = [
    if (active != null && stamp(active)) active,
    ...installed.where(stamp),
  ];
  final chosen = <String, LibraryBrush>{};
  void take(bool Function(LibraryBrush) match) {
    for (final b in candidates) {
      if (!chosen.containsKey(b.id) && match(b)) {
        chosen[b.id] = b;
        return;
      }
    }
  }

  // These names select existing local examples only. Each uses the same
  // size and gesture as any other imported tip. No settings are retuned.
  final spaces = RegExp(r'[\s_-]+');
  for (final name in ['lightpen', 'wheatgrass', 'paperdaisy']) {
    take((b) => b.name.toLowerCase().replaceAll(spaces, '') == name);
  }
  if (active != null && stamp(active)) chosen[active.id] = active;
  take((b) => b.secondary != null);
  take((b) => imported(b) && b.dynamics!.wetPaint);
  for (final b in candidates) {
    if (chosen.length >= 6) break;
    if (imported(b)) chosen.putIfAbsent(b.id, () => b);
  }
  return chosen.values.toList();
}

List<InkCase> inkCases(
  List<LibraryBrush> installed, {
  required bool stress,
  LibraryBrush? active,
}) {
  final paint = paintPresets();
  final oil = paint.first;
  final texture = _texture(oil);
  final pair =
      LibraryBrush.fromPackage(
          oil.package()
            ..['name'] = 'Oil and ridged nib'
            ..['id'] = 'test-wet-pair',
        )
        ..independentMask = true
        ..secondary = (LibraryBrush.fromPackage(texture.package())
          ..size = 24
          ..spacing = .29);
  final selected = _select(installed, active);
  final arc = _path(false);
  final sweep = stress ? _path(true) : arc;
  final cases = <InkCase>[];
  void add(
    String id,
    LibraryBrush brush,
    int size, {
    bool zoomed = false,
    bool long = false,
    bool burst = false,
  }) {
    cases.add(
      InkCase(
        id: '$id-$size',
        brush: LibraryBrush.fromPackage(brush.package()),
        size: size,
        zoom: zoomed ? 1.6 : 1,
        rotation: zoomed ? .27 : 0,
        width: burst ? 896 : 384,
        height: burst ? 640 : 256,
        points: burst
            ? _path(false, center: const Offset(448, 320))
            : long
            ? sweep
            : arc,
        packet: burst ? arc.length : 2,
      ),
    );
  }

  add('oil', oil, 16);
  add('texture', texture, 512);
  add('dual', pair, 96, zoomed: true);
  add('texture', texture, 65536);
  // A dense platform packet followed by a quick lift exercises the gap
  // between a visible prediction and the eventual wet, masked result.
  add('burst', pair, 65536, zoomed: true, burst: true);
  if (selected.isEmpty) add('bristle', paint[1], 96);
  for (final (i, b) in selected.take(3).indexed) {
    add('installed-$i', b, 96);
  }
  if (stress) {
    for (final size in [16, 96, 1024]) {
      add('texture', texture, size, long: true);
    }
    add('wash', paint[2], 96, long: true);
    add('bristle', paint[1], 512, long: true, zoomed: true);
    add('dual', pair, 65536, long: true);
    for (final (i, b) in selected.indexed) {
      if (i >= 3) add('installed-$i', b, 96);
      add('installed-$i', b, 512, zoomed: true, long: true);
    }
  }
  return List.unmodifiable(cases);
}

/// The phase trial uses the same 30 stylus samples plus one lift on all
/// schedulers. The path lies inside the paper even on a narrow viewport.
List<InkCase> inkPhaseCases(List<LibraryBrush> shelf) {
  final paint = paintPresets();
  final wet = shelf
      .where(
        (b) =>
            b.usesStamps &&
            b.dynamics?.wetPaint == true &&
            b.name
                .toLowerCase()
                .replaceAll(RegExp('[^a-z]'), '')
                .contains('wetmix'),
      )
      .firstOrNull;
  const width = 768, height = 512;
  final path = List<RevealPoint>.unmodifiable([
    for (int stroke = 0; stroke < 8; stroke++)
      for (int i = 0; i < 30; i++)
        (
          point: Offset(
            width / 2 + height * (i / 50 - .30),
            height / 2 +
                height * ((stroke - 3.5) / 18 + .08 * math.sin(i * .55)),
          ),
          pressure: .85,
          tilt: 0.0,
          direction: 0.0,
          speed: 0.0,
          micros: (stroke * 31 + i) * 16000,
        ),
  ]);
  InkCase job(String id, LibraryBrush tip, int size) => InkCase(
    id: id,
    brush: LibraryBrush.fromPackage(tip.package()),
    size: size,
    width: width,
    height: height,
    points: path,
    packet: 5,
  );
  return [
    job('flat-bristle', paint[1], 512),
    if (wet != null)
      job('installed-wet', wet, 512)
    else
      job('native-oil', paint.first, 512),
    job('large-texture', _texture(paint.first), 2048),
  ];
}

String phaseLabel(String id) => switch (id) {
  'flat-bristle' => 'Flat Bristle',
  '4k-trial-dual' => 'Synthetic wet dual (fallback)',
  '4k-installed-wet' => 'Installed Wet Mix',
  'trial-dual' => 'Synthetic wet dual',
  'installed-wet' => 'Installed Wet Mix',
  'native-oil' => 'Loaded Round (Wet Mix fallback)',
  _ => 'Ridged nib',
};


/// Only scratch paper uses this recipe. Never edit the installed preset.
InkCase maskTrialCase(List<LibraryBrush> shelf) {
  final wet = inkPhaseCases(shelf.where((b) =>
      b.independentMask && b.secondary != null && b.combineMode == 20 &&
      b.hardness == 1 && b.shape == 'ROUND').toList())[1];
  if (wet.id == 'installed-wet') return wet;
  final tip = wet.brush
    ..hardness = 1
    ..minWidth = .93
    ..secondary = paintPresets().first
    ..independentMask = true
    ..combineMode = 20;
  return InkCase(id: 'trial-dual', brush: tip, size: wet.size,
      width: wet.width, height: wet.height, points: wet.points, packet: wet.packet);
}

/// Four matched large contacts on disposable paper. Never edit a shelf tip.
InkCase expandedLeaseTrialCase(List<LibraryBrush> shelf) {
  final wet = inkPhaseCases(shelf)[1];
  final selected = wet.id == 'installed-wet' ? wet : maskTrialCase([]);
  return InkCase(
    id: '4k-${selected.id}',
    brush: selected.brush, size: selected.id == 'trial-dual' ? 1280 : 1536, width: 4096, height: 4096, packet: 5,
    points: List<RevealPoint>.unmodifiable([
      for (int stroke = 0; stroke < 4; stroke++)
        for (int i = 0; i < 30; i++)
          (
            point: Offset(
              1856 + 400 * ((stroke.isEven ? i : 29 - i) / 29),
              1984 + stroke * 26 + 28 * math.sin(i * .55),
            ),
            pressure: 1.0, tilt: 0.0, direction: 0.0, speed: 0.0,
            micros: (stroke * 31 + i) * 16000,
          ),
    ]),
  );
}
