import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart' show DrawingPage;
import 'package:ink_lab/pixel_tip_preview.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets('the dock and chooser reflect pixel slider adjustments', (
    tester,
  ) async {
    final view = CanvasSnapshot(tester);
    await view.open(Sketch(width: 32, height: 32));
    // The canvas and tip groups load independently.
    final dynamic editor = tester.state(find.byType(DrawingPage));
    for (var i = 0; i < 100 && editor.brushPrefs == null; i++) {
      await view.cycle();
    }
    expect(editor.brushPrefs, isNotNull);
    final button = find.bySemanticsIdentifier('editor-current-tip');
    final dock = find.descendant(
      of: button,
      matching: find.byType(PixelTipPreview),
    );
    expect(tester.widget<PixelTipPreview>(dock).settings, (
      size: 1.0,
      opacity: 1.0,
    ));
    await tester.longPress(button);
    await tester.pump();
    for (final name in ['Size', 'Opacity']) {
      await tester.tap(find.byKey(ValueKey('tip-$name')));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 350));
    final adjusted = tester.widget<PixelTipPreview>(dock).settings;
    expect(adjusted.size, greaterThan(1));
    expect(adjusted.opacity, lessThan(1));
    await tester.tap(find.byKey(const ValueKey('tip-adjust')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick-tip-adjustments')), findsOneWidget);
    final open = find.text('Open Tip Studio');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('Tip Engine'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Pixel pencil'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open tip library'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Collapse library'), findsOneWidget);
    await tester.tap(find.byTooltip('Search tips'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'dither');
    await tester.pump();
    final tile = find.byKey(const ValueKey('expanded-Digital-pixel-dither-v1'));
    final sample = find.descendant(
      of: tile,
      matching: find.byType(PixelTipPreview),
    );
    expect(tester.widget<PixelTipPreview>(sample).settings, adjusted);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<PixelTipPreview>(dock).tip, PixelTip.dither);
    expect(tester.widget<PixelTipPreview>(dock).settings, adjusted);
    await view.close();
  });

  test(
    'preview uses shared pixel settings independently of eraser changes',
    () {
      final doc = Sketch(width: 32, height: 32)
        ..choosePixelTip(PixelTip.line)
        ..changeTipSize(12)
        ..tipOpacity = .35
        ..choosePixelTip(PixelTip.dither);
      final drawing = doc.pixelPreviewSettings();
      expect(drawing, (size: 12.0, opacity: .35));
      doc
        ..tool = DrawingTool.eraser
        ..changeTipSize(4)
        ..tipOpacity = .8;
      expect(doc.pixelPreviewSettings(), drawing);
      expect(doc.pixelPreviewSettings(erasing: true), (size: 4.0, opacity: .8));
      doc.pixelTip = null;
      expect(doc.pixelPreviewSettings(), (size: 12.0, opacity: 1.0));
    },
  );

  testWidgets('pixel samples have crisp, distinct marks that grow and fade', (
    tester,
  ) async {
    final key = GlobalKey();
    Future<List<int>> render(
      PixelTip tip,
      double diameter,
      double opacity,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 96,
                child: PixelTipPreview(
                  tip,
                  height: 42,
                  color: 0xffff0000,
                  settings: (size: diameter, opacity: opacity),
                ),
              ),
            ),
          ),
        ),
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!.buffer.asUint8List();
        image.dispose();
        return [for (int i = 0; i < bytes.length; i += 4) bytes[i]];
      }))!;
    }

    final shapes = <int>{};
    for (final tip in PixelTip.values) {
      final small = await render(tip, 1, 1);
      final large = await render(tip, 32, 1);
      final faint = await render(tip, 32, .5);
      final count = small.where((v) => v == 255).length;
      expect(count, greaterThan(0));
      expect(large.where((v) => v == 255).length, greaterThan(count));
      expect(faint, isNot(contains(255)));
      final interior = [
        for (int i = 0; i < large.length; i++)
          if (large[i] == 255) faint[i],
      ];
      expect(interior.toSet(), hasLength(1));
      expect(interior.first, closeTo(148, 1));
      shapes.add(Object.hashAll(small));
    }
    expect(shapes, hasLength(3));
  });
}
