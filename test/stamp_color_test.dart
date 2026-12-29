import 'dart:io';

import 'package:flutter/material.dart';
import 'package:ink_lab/brush_library_panel.dart';

import 'support/studio.dart';

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/stamp_dynamics.dart';

Future<LibraryBrush> spectrum() async {
  final imported = await convertProcreate(
    'Spectrum.brush',
    File('test/fixtures/procreate/Spectrum.brush').readAsBytesSync(),
  );
  return imported.pack.brushes.single;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'secondary, stroke, pressure and tilt fields survive tip exchange',
    () async {
      final b = await spectrum();
      b.studio.accent = 0xff0070ff;
      final copy = decodeBrushFile(encodeBrushFile([b])).brushes.single;
      expect(copy.studio.accent, 0xff0070ff);
      expect(copy.dynamics!.package, containsPair('accentJitter', .5));
      expect(copy.dynamics!.package, containsPair('strokeAccent', .75));
      expect(copy.dynamics!.package, containsPair('strokeHue', .12));
      expect(copy.dynamics!.package, containsPair('pressureHue', .6));
      expect(copy.dynamics!.package, containsPair('pressureSaturation', .4));
      expect(copy.dynamics!.package, containsPair('tiltHue', -.2));
      expect(copy.dynamics!.package, containsPair('pressureAccent', 1.0));
      expect(copy.dynamics!.package, containsPair('tiltAccent', 1.0));
      copy.dynamics = StampDynamics({});
      for (final key in StampDynamics.colorInputs) {
        expect(copy.package()['stamp'], isNot(contains(key)));
      }
    },
  );

  test(
    'accent affects actual paint, stroke variation survives editing and undo',
    () async {
      final b = await spectrum();
      b.studio.accent = 0xff0000ff;
      final s = Sketch(width: 300, height: 220)
        ..retainLastStroke = true
        ..tool = DrawingTool.pen
        ..libraryBrush = b
        ..size = 20
        ..color = 0xffff0000;
      int paint(int y, double p, double t) {
        s.start(Offset(30, y.toDouble()), p, t, 0);
        s.extend(Offset(270, y.toDouble()), p, t, 0);
        expect(s.finish(), isTrue);
        return s.read(60, y);
      }

      b.dynamics = StampDynamics({'pressureAccent': 1});
      expect(paint(20, 0, 0), 0xffff0000);
      expect(paint(50, 1, 0), 0xff0000ff);
      b.dynamics = StampDynamics({'tiltAccent': 1});
      expect(paint(80, 1, math.pi / 2), 0xff0000ff);
      b.dynamics = StampDynamics({'accentJitter': 1});
      paint(110, 1, 0);
      Set<int> row(int y) => {for (int i = 40; i < 255; i++) s.read(i, y)};
      expect(row(110).length, greaterThan(4));
      b.dynamics = StampDynamics({'strokeAccent': 1});
      final first = paint(140, 1, 0), second = paint(170, 1, 0);
      expect(first, isNot(second));
      expect(row(170), {second});
      final edit = s.editLastStroke()!;
      expect(await edit.preview(), isTrue);
      expect(row(170), {second});
      edit.cancel();
      s.undo();
      expect(s.read(60, 170), 0);
      s.redo();
      expect(s.read(60, 170), second);
    },
  );
  testWidgets(
    'choosing an accent in Studio activates and saves the stamp response',
    (tester) async {
      final b = (await tester.runAsync(spectrum))!
        ..dynamics = StampDynamics({});
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final done = tuneLibraryBrush(
        tester.element(find.byType(Scaffold)),
        b,
        true,
        (_) {},
        () {},
        color: 0xffff3030,
        onInkSelected: (_) {},
      );
      await tester.pumpAndSettle();
      final accent = find.text('Accent');
      await revealStudio(tester, accent);
      await tester.tap(accent);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Hex'), '0066FF');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(b.studio.accent, 0xff0066ff);
      expect(b.dynamics!.value('accentJitter'), .5);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await done;
      final restored = decodeBrushFile(encodeBrushFile([b])).brushes.single;
      expect(restored.studio.accent, 0xff0066ff);
      expect(restored.dynamics!.value('accentJitter'), .5);
    },
  );
  test('pressure can rotate a full hue circle and drive saturation', () {
    final m = StampDynamics({'pressureHue': 1});
    int ink(double p) => m.dab(3, 20, 0, 0, 0xffff0000, pressure: p).color;
    expect(ink(0), 0xffff0000);
    expect(ink(1 / 3), 0xff00ff00);
    expect(ink(1), ink(0));
    m.values['pressureSaturation'] = 1;
    expect(ink(0), 0xffffffff);
    expect(ink(1), 0xffff0000);
  });
}
