import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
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
