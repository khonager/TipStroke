import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<LibraryBrush> brushes;
  setUp(() {
    brushes = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    );
  });
  LibraryBrush brush(String id) => brushes.singleWhere((b) => b.id == id);
  test(
    'edited pressure exponents control marks and survive save and exchange',
    () async {
      final dir = Directory.systemTemp.createTempSync('tip-pressure-curve');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), brushes);
      final ink = brush('ink-v1')
        ..minWidth = .2
        ..minOpacity = .2
        ..widthExponent = 2
        ..opacityExponent = .5;
      expect(ink.widthAt(.25), closeTo(.25, 1e-8));
      expect(ink.opacityAt(.25), closeTo(.6 * ink.opacity, 1e-8));
      final packed = LibraryBrush.fromPackage(ink.package());
      await prefs.save();
      final reopened = (await BrushPreferences.load(
        dir,
      )).brushes.firstWhere((b) => b.id == ink.id);
      for (final tip in [packed, reopened]) {
        expect(tip.widthAt(.25), ink.widthAt(.25));
        expect(tip.opacityAt(.25), ink.opacityAt(.25));
      }
    },
  );
  test(
    'the library previews draw pressure samples for every stock tip',
    () async {
      for (final brush in brushes) {
        final rgba = await renderBrushSample(brush);
        expect(rgba.length, 216 * 60 * 4, reason: brush.name);
        var painted = 0;
        for (var i = 3; i < rgba.length; i += 4) {
          if (rgba[i] > 0) painted++;
        }
        expect(painted, greaterThan(0), reason: brush.name);
      }
    },
  );
  test(
    'deleting a custom tip restores its pin and clears library references',
    () async {
      final dir = Directory.systemTemp.createTempSync('brush-delete');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), brushes);
      final original = prefs.pinnedTips.first;
      final copy = prefs.create('Imported nib', original);
      expect(prefs.assignPin(0, copy.id), isTrue);
      prefs.penId = prefs.eraserId = copy.id;
      expect(prefs.eraserTip?.id, copy.id);
      prefs.favorites.add(copy.id);
      prefs.category('Sketching');
      prefs.categories['Sketching']!.add(copy.id);
      prefs.moveInShelf(null, copy.id, original.id);
      expect(prefs.deleteCustom(original.id), isFalse);
      expect(prefs.deleteCustom(copy.id), isTrue);
      expect(prefs.pinnedTips.first.id, original.id);
      await prefs.save();
      final reopened = await BrushPreferences.load(dir);
      expect(reopened.penTip, isNull);
      expect(reopened.eraserTip, isNull);
      expect(reopened.pinnedTips.first.id, original.id);
      expect(reopened.favorites, isNot(contains(copy.id)));
      expect(reopened.categories['Sketching'], isEmpty);
      expect(reopened.brushes.any((b) => b.id == copy.id), isFalse);
    },
  );
  test('pinning restores the last available tip in the former slot', () async {
    final directory = Directory.systemTemp.createTempSync('tipstroke-pins');
    addTearDown(() => directory.deleteSync(recursive: true));
    final prefs = BrushPreferences(
      File('${directory.path}/brushes.json'),
      brushes,
    );
    final pencil = brush('pencil-v1');
    final custom = prefs.create('Pencil copy', pencil);
    expect(prefs.assignPin(0, custom.id), true);
    expect(prefs.assignPin(1, custom.id), true);
    expect(prefs.pinnedTips[0].id, 'ink-v1');
    expect(prefs.pinnedTips[1].id, custom.id);
    expect(prefs.favorites, isEmpty);
    await prefs.save();
    final restored = await BrushPreferences.load(directory);
    expect(restored.pinnedTips[1].id, custom.id);
    expect(restored.assignPin(0, custom.id), isTrue);
    expect(restored.pinnedTips[0].id, custom.id);
    expect(restored.pinnedTips[1].id, pencil.id);
    expect(restored.movePin(custom.id, 1), isTrue);
    expect(restored.pinnedTips[1].id, custom.id);
  });
  test('Pencil tilt calibration survives preferences and brush exchange', () {
    final pencil = brush('pencil-v1');
    final defaultStart = pencil.shadeStart;
    pencil.calibrateTilt(.48);
    expect(pencil.shadeAt(.47), 0);
    expect(pencil.shadeAt(.55), greaterThan(0));
    final transferred = LibraryBrush.fromPackage(pencil.package());
    expect(transferred.shadeStart, .48);
    pencil
      ..gradualTilt = true
      ..calibrateTilt(.6);
    expect(pencil.fullShadeAngle, closeTo(.6, 1e-10));
    expect(pencil.shadeAt(.6), closeTo(1, 1e-10));
    transferred.restore(pencil.preferences());
    expect(transferred.gradualTilt, isTrue);
    expect(transferred.fullShadeAngle, closeTo(.6, 1e-10));
    transferred.reset();
    expect(transferred.shadeStart, .48);
    pencil.reset();
    expect(pencil.shadeStart, defaultStart);
  });
  test(
    'the native preset packages cover all engines and all bundled manga masks',
    () {
      expect(brushes.length, 15);
      final stamp = brush('calligraphy-v1');
      expect(stamp.aspect, closeTo(.16, .0001));
      expect(stamp.angle, closeTo(-35 * math.pi / 180, .0001));
      expect(brush('jetpack-stamp-v1').size, 180);
      final hatch = brush('manga-hatch-v1');
      expect(hatch.textureAt(8, 0), 1);
      expect(hatch.textureAt(10, 0), 0);
      expect(hatch.textureAt(136, 128), hatch.textureAt(8, 0));
    },
  );
  test(
    'Manga opacity comes from the native mask and remains aligned across a tile boundary',
    () {
      final hatch = brush('manga-lines-v1');
      final s = Sketch()
        ..tool = DrawingTool.pen
        ..libraryBrush = hatch
        ..size = 48;
      s.start(const Offset(108, 130), 1, 0, 0);
      s.extend(const Offset(150, 130), 1, 0, 0);
      s.finish();
      for (final x in [118, 128, 135]) {
        expect(s.read(x, 128), s.color);
        expect(s.read(x, 131), 0);
      }
    },
  );
  test(
    'brush pressure, width, settings and reset reach the shared painter',
    () {
      final ink = brush('ink-v1');
      int geometry(double p) {
        final s = Sketch()
          ..tool = DrawingTool.pen
          ..libraryBrush = ink
          ..size = 40;
        s.start(const Offset(64, 64), p, 0, 0);
        s.finish();
        return s.tiles.expand((t) => t).where((v) => v != 0).length;
      }

      expect(geometry(.1), lessThan(geometry(1)));
      ink.minWidth = 1;
      expect(geometry(.1), geometry(1));
      ink.opacity = .5;
      final other = brushes.firstWhere((b) => b.id == 'ink-v1')
        ..restore(ink.preferences());
      expect(other.minWidth, 1);
      expect(other.opacity, .5);
      other.reset();
      expect(other.minWidth, closeTo(.09, .0001));
      expect(other.opacity, 1);
    },
  );
}
