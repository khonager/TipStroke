import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_source.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/studio_controls.dart';
import 'package:ink_lab/tip_studio_settings.dart';

LibraryBrush stock(String id) => LibraryBrush.parse(
  File('assets/brushes/android_presets.json').readAsStringSync(),
).singleWhere((b) => b.id == id);
Sketch paint(LibraryBrush brush, {double start = 18, bool vertical = false}) {
  final s = Sketch(width: 200, height: 160)
    ..tool = DrawingTool.pen
    ..libraryBrush = brush
    ..size = 26
    ..color = 0xff6060ee
    ..retainLastStroke = true;
  s.start(vertical ? Offset(90, start) : Offset(start, 70), 1, 0, 0);
  s.extend(vertical ? const Offset(90, 145) : const Offset(175, 70), 1, 0, 0);
  s.finish();
  return s;
}

List<int> pixels(Sketch s) => [
  for (int y = 0; y < s.height; y++)
    for (int x = 0; x < s.width; x++) s.read(x, y),
];
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final image = (
    width: 4,
    height: 4,
    coverage: Uint8List.fromList([
      for (var y = 0; y < 4; y++) ...[0, 255, 255, 0],
    ]),
  );
  for (final id in [
    'jetpack-round-v1',
    'pencil-v1',
    'airbrush-v1',
    'manga-dots-10-v1',
  ]) {
    test(
      '$id anchors the same texture to the paper or to the gesture and replays across tiles',
      () async {
        final b = stock(id)
          ..grainDepth = 1
          ..grainScale = 4
          ..opacity = 1
          ..minWidth = 1
          ..size = 26;
        setBrushSource(b, image, grain: true);
        for (final position in [
          TexturePosition.canvas,
          TexturePosition.start,
          TexturePosition.path,
        ]) {
          b.texturePosition = position;
          final decoded = decodeBrushFile(encodeBrushFile([b])).brushes.single;
          expect(decoded.texturePosition, position);
          final a = paint(b), c = paint(decoded, start: 19);
          final shifted = position == TexturePosition.canvas ? 0 : 1;
          for (int x = 61; x <= 144; x++) {
            expect(
              a.read(x, 70) != 0,
              c.read(x + shifted, 70) != 0,
              reason: '$position at $x',
            );
          }
          expect(
            [for (int x = 65; x < 82; x++) a.read(x, 70) != 0].toSet(),
            hasLength(2),
          );
          final before = pixels(a);
          final edit = a.editLastStroke()!;
          expect(await edit.preview(), isTrue);
          expect(pixels(a), before);
          edit.cancel();
        }
      },
    );
  }
  test('following a vertical stroke rotates the texture; the other two mappings keep it level', () {
    final b = stock('ink-v1')
      ..grainDepth = 1
      ..grainScale = 4;
    setBrushSource(b, image, grain: true);
    for (final position in [
      TexturePosition.canvas,
      TexturePosition.start,
      TexturePosition.path,
    ]) {
      b.texturePosition = position;
      final s = paint(b, vertical: true);
      final levels = {for (int y = 60; y < 74; y++) s.read(90, y)};
      expect(levels, hasLength(position == TexturePosition.path ? 2 : 1));
    }
  });
  test(
    'the starting cap follows the first segment and a tap still paints',
    () async {
      final b = stock('ink-v1')
        ..grainDepth = 1
        ..grainScale = 4
        ..texturePosition = TexturePosition.path;
      setBrushSource(b, image, grain: true);
      final vertical = paint(b, vertical: true);
      for (int y = 12; y <= 24; y++) {
        expect(
          vertical.read(90, y),
          vertical.read(90, y + 64),
          reason: 'row $y',
        );
      }
      final tap = Sketch(width: 50, height: 50)
        ..tool = DrawingTool.pen
        ..libraryBrush = b
        ..size = 26
        ..retainLastStroke = true;
      tap.start(const Offset(25, 25), 1, 0, 0);
      tap.finish();
      final before = pixels(tap);
      expect(before.any((p) => p != 0), isTrue);
      final edit = tap.editLastStroke()!;
      expect(await edit.preview(), isTrue);
      expect(pixels(tap), before);
      edit.cancel();
    },
  );
  test('existing layouts gain the opacity switch only on upgrade', () async {
    final dir = Directory.systemTemp.createTempSync('tip-studio-upgrade');
    addTearDown(() => dir.deleteSync(recursive: true));
    final shelf = await BrushPreferences.load(dir);
    await shelf.save();
    final prefs = jsonDecode(shelf.file.readAsStringSync()) as Map;
    prefs.remove('studioControlsVersion');
    prefs['studioControls'] = ['opacity', 'size'];
    shelf.file.writeAsStringSync(jsonEncode(prefs));

    final upgraded = await BrushPreferences.load(dir);
    expect(upgraded.studioControls, {'opacity', 'size', 'acrossStrokes'});
    upgraded.studioControls!.remove('acrossStrokes');
    await upgraded.save();
    final custom = await BrushPreferences.load(dir);
    expect(custom.studioControls, {'opacity', 'size'});
  });
  test('custom masks, link endpoints, layout and pins persist independently of eraser and source tip', () async {
    final dir = Directory.systemTemp.createTempSync('tip-studio');
    addTearDown(() => dir.deleteSync(recursive: true));
    final shelf = await BrushPreferences.load(dir);
    final b = shelf.create('Stipple', stock('pencil-v1'));
    final erase = shelf.eraserForPen(b)!;
    shelf.studioControls = {'size', 'linked', 'depth'};
    shelf.studioTextures['Weave'] = image;
    setBrushSource(b, image, grain: true);
    b.texturePosition = TexturePosition.start;
    b.studio
      ..pins = {'linked', 'depth'}
      ..link = SliderLink(
        'Dryness',
        {'opacity': 1, 'depth': .1},
        {'opacity': .2, 'depth': .9},
        0,
      )
      ..mix = .55
      ..input = MixInput.travel;
    studioSliders(b)['linked']!.set(.5);
    expect(erase.mask, isNull);
    await shelf.save();
    final saved = await BrushPreferences.load(dir);
    expect(saved.studioTextures['Weave']!.coverage, image.coverage);
    expect(saved.studioControls, shelf.studioControls);
    final restored = saved.brushes.singleWhere((tip) => tip.id == b.id);
    for (final brush in [
      restored,
      decodeBrushFile(encodeBrushFile([b])).brushes.single,
    ]) {
      expect(brush.mask, image.coverage);
      expect(brush.texturePosition, TexturePosition.start);
      expect(quickPins(brush), {'linked', 'depth'});
      expect(brush.grainDepth, .5);
      expect(brush.opacity, .6);
      expect(brush.studio.input, MixInput.travel);
      studioSliders(brush)['linked']!.set(1);
      expect(brush.grainDepth, .9);
      expect(brush.opacity, .2);
    }
    expect(saved.eraserForPen(restored)!.mask, isNull);
  });
  test('every factory tip paints after a portable round trip', () async {
    final dir = Directory.systemTemp.createTempSync('tip-catalog');
    addTearDown(() => dir.deleteSync(recursive: true));
    final list = (await BrushPreferences.load(dir)).brushes;
    // Bubble outline is created in Studio and has no separate stock preset.
    expect(
      list.map((b) => b.style).toSet(),
      containsAll(TipStyle.values.where((v) => v != TipStyle.bubble)),
    );
    for (final brush in list) {
      final decoded = decodeBrushFile(encodeBrushFile([brush])).brushes.single;
      final a = paint(brush), b = paint(decoded);
      expect(pixels(a).any((v) => v != 0), isTrue, reason: brush.id);
      expect(pixels(b), pixels(a), reason: brush.id);
    }
    print('Verified ${list.length} factory tips');
  });
}
