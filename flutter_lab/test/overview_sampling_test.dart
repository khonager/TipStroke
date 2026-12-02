import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  testWidgets(
    'an 8K fitted tablet overview keeps subpixel-width strokes visible',
    (t) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(768, 1024);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final dir = Directory.systemTemp.createTempSync('tipstroke-overview');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/sketch');
      final doc = Sketch(width: 8192, height: 8192)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 6
        ..color = 0xff000000;
      // A six-document-pixel nib is narrower than one physical pixel at fit. A
      // horizontal line on a screen-row boundary still contributes to both rows.
      doc.start(const Offset(1250, 4096), 1, 0, 0);
      doc.extend(const Offset(5300, 4096), 1, 0, 0);
      doc.finish();
      await t.runAsync(() => SketchStore(file).save(doc));
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            home: DrawingPage(sketchFile: file, brushDirectory: dir),
          ),
        ),
      );
      final surface = find.byKey(const ValueKey('drawing-surface'));
      for (int i = 0; i < 200 && surface.evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump();
      }
      expect(surface, findsOneWidget);
      final box = t.getRect(surface), mid = box.center;
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      int dark = 0;
      for (int i = 0; i < 60 && dark < 70; i++) {
        await t.runAsync(
          () => Future.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump();
        dark =
            await t.runAsync(() async {
              final image = await boundary.toImage();
              try {
                final bytes = (await image.toByteData(
                  format: ui.ImageByteFormat.rawRgba,
                ))!;
                var count = 0;
                for (int y = mid.dy.round() - 3; y <= mid.dy.round() + 3; y++) {
                  for (
                    int x = mid.dx.round() - 100;
                    x < mid.dx.round() + 45;
                    x++
                  ) {
                    if (bytes.getUint8((y * image.width + x) * 4) < 242)
                      count++;
                  }
                }
                return count;
              } finally {
                image.dispose();
              }
            }) ??
            0;
      }
      expect(
        dark,
        greaterThan(70),
        reason: 'The 8K ink disappeared from the fitted overview',
      );
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );
}
