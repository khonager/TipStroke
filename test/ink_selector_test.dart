import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';
import 'wet_paint_test.dart' show paintTip;
import 'studio_texture_test.dart' show pixels;

void main() {
  for (final size in [const Size(390, 844), const Size(1152, 720)]) {
    testWidgets(
      'Canvas actions switches real stamp gestures between modes at $size',
      (t) async {
        final view = CanvasSnapshot(t);
        final tip = (await t.runAsync(paintTip))!;
        await view.open(
          Sketch(width: 512, height: 384)
            ..setBackground(size.width < 600 ? 0xffffffff : 0xff222222, 1),
        );
        await t.binding.setSurfaceSize(size);
        await t.pumpAndSettle();
        final Sketch doc = view.paper.widget.doc;
        expect(doc.inkMode, InkMode.baseline);
        doc
          ..tool = DrawingTool.pen
          ..libraryBrush = tip
          ..size = 2048
          ..color = 0xff04dc38;
        Future<void> open() async {
          await t.tap(find.byTooltip('Canvas actions'));
          await t.pumpAndSettle();
          await t.ensureVisible(find.text('Brush rendering'));
          await t.pumpAndSettle();
          await t.tap(find.text('Brush rendering'));
          await t.pumpAndSettle();
          expect(find.text('Live preview'), findsOneWidget);
        }

        List<int>? reference;
        for (final mode in InkMode.values) {
          await open();
          expect(find.textContaining(' · Finish '), findsNWidgets(mode.index));
          await t.ensureVisible(find.text(mode.label));
          await t.pumpAndSettle();
          await t.tap(find.text(mode.label));
          await t.pumpAndSettle();
          expect(doc.inkMode, mode);
          expect(doc.undoCount, 0);
          final pen = await t.startGesture(
            view.screen(256, 192),
            kind: PointerDeviceKind.stylus,
          );
          await t.pump(const Duration(milliseconds: 16));
          await pen.up();
          for (int i = 0; i < 100 && doc.wetStroke; i++) {
            await t.pump(const Duration(milliseconds: 16));
          }
          await t.pumpAndSettle();
          expect(doc.wetStroke, false);
          expect(doc.undoCount, 1);
          expect(doc.read(256, 192), isNot(0));
          reference ??= pixels(doc);
          expect(pixels(doc), reference);
          doc.undo();
          await t.pumpAndSettle();
        }
        await open();
        expect(find.textContaining(' · Finish '), findsNWidgets(InkMode.values.length));
        expect(find.textContaining('Worker preview frames'), findsOneWidget);
        expect(find.textContaining('Sliced fallback'), findsOneWidget);
        await t.ensureVisible(find.text('Standard'));
        await t.tap(find.text('Standard'));
        await t.pumpAndSettle();
        expect(doc.inkMode, InkMode.baseline);
        expect(t.takeException(), isNull);
        await view.close();
      },
    );
  }
}
