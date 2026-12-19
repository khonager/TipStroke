import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_configurations.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_library_panel.dart';
import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pack = decodeBrushFile(
    File('assets/brushes/Experimental.tipbrushpack').readAsBytesSync(),
  );
  for (final id in ['experimental-fire-v2', 'experimental-glass-v1']) {
    final brush = pack.brushes.singleWhere((b) => b.id == id);
    test('$id recipes and imported tints follow the picker', () {
      for (final recipe in configurations(brush).values) {
        final tip = LibraryBrush.fromPackage(brush.package())
          ..restore({...brush.preferences(), ...recipe});
        final doc = Sketch(width: 128, height: 128)
          ..tool = DrawingTool.pen
          ..libraryBrush = tip
          ..size = 56;
        List<int> paint(int color) {
          doc.color = color;
          doc.start(const Offset(64, 86), 1, 0, 0);
          doc.finish();
          final pixels = doc.tiles.expand((t) => t).toList();
          doc.undo();
          return pixels;
        }

        final green = paint(0xff00ff00);
        expect(paint(0xffff00ff), isNot(equals(green)));
        if (tip.plume != null) {
          tip.plume!.tint = 0xff956b73;
        } else {
          tip.finish!.tint = 0xff956b73;
        }
        expect(suggestedInks(tip), contains(0xff956b73));
        expect(paint(0xff00ff00), green);
      }
    });
    testWidgets('$id previews ink and applies only on Done', (tester) async {
      tester.view.physicalSize = Size(id.contains('fire') ? 360 : 1000, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final selected = <int>[];
      final swatch = suggestedInks(brush).entries.first;
      for (final action in ['Cancel', 'Done']) {
        final done = tuneLibraryBrush(
          tester.element(find.byType(Scaffold)),
          brush,
          true,
          (_) {},
          () {},
          color: 0xff00ff00,
          onInkSelected: selected.add,
        );
        await tester.pumpAndSettle();
        final chip = find.widgetWithText(ChoiceChip, swatch.value);
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(
          tester.widget<BrushTestPad>(find.byType(BrushTestPad)).color,
          swatch.key,
        );
        expect(selected, isEmpty);
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
        expect(await done, action == 'Done');
      }
      expect(selected, [swatch.key]);
    });
  }
}
