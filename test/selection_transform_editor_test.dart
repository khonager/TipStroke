import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/selection_transform_editor.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets('Transform stays on paper and commits only once', (t) async {
    final seed = Sketch(width: 120, height: 120)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..size = 6;
    seed.start(const Offset(32, 40), 1, 0, 0);
    seed.finish();
    final view = CanvasSnapshot(t);
    await view.open(seed);
    final paper = view.paper;
    final s = paper.widget.doc as Sketch;
    final color = s.read(32, 40);
    final count = s.undoCount;
    final tools = find.byKey(const ValueKey('dock-tools'));
    Future<void> tap(Finder item) async {
      await t.tap(item);
      await t.pumpAndSettle();
    }

    Future<void> open() async {
      await tap(tools);
      await tap(find.text('Transform').last);
      expect(view.paper, same(paper));
      expect(find.byType(TransformControls), findsOneWidget);
      expect(find.byTooltip('Drawing tools · Transform'), findsOneWidget);
    }

    Future<void> option(String label) async {
      await tap(find.byTooltip('Transform options'));
      await tap(find.text(label));
    }

    await open();
    final transform = t.widget<TransformControls>(find.byType(TransformControls)).tool;
    for (final smooth in [false, true]) {
      await tap(find.byTooltip('Transform options'));
      final action = find.text(smooth ? 'Use nearest neighbor' : 'Use bilinear filtering');
      expect(t.getTopLeft(action).dx, t.getTopLeft(find.text('Reset transform')).dx);
      await tap(action);
      expect(transform.smooth, !smooth);
      expect(s.undoCount, count);
    }
    expect(s.region!.bounds.width, lessThan(12));
    final finger = await t.startGesture(view.screen(32, 40));
    for (var i = 1; i <= 10; i++) {
      await finger.moveTo(view.screen(32 + i * 2, 40));
      await t.pump();
      expect(s.read(32, 40), color);
      expect(s.undoCount, count);
    }
    await finger.up();
    await view.waitForSelectionPreview();
    final image = await view.pixels();
    final dest = view.screen(52, 40);
    expect(
      image(dest.dx.round(), dest.dy.round()),
      ((color & 0xffffff) << 8) | (color >>> 24),
    );
    await tap(find.byTooltip('Apply transform'));
    expect(s.undoCount, count + 1);
    expect(s.read(52, 40), color);
    expect(s.region, isNull);
    s.undo();
    expect(s.read(32, 40), color);
    s.selection = const Rect.fromLTWH(20, 25, 40, 30);
    await tap(find.byKey(const ValueKey('dock-select')));
    await tap(find.byTooltip('Transform selection'));
    expect(view.paper, same(paper));
    final corner = await t.startGesture(view.screen(60, 55));
    await corner.moveTo(view.screen(80, 70));
    await t.pump();
    final tool = t
        .widget<TransformControls>(find.byType(TransformControls))
        .tool;
    expect(tool.sx, closeTo(1.5, .001));
    expect(
      (tool.transform.forward(const Offset(20, 25)) - const Offset(20, 25))
          .distance,
      lessThan(.001),
    );
    await corner.cancel();
    await t.pump();
    expect(tool.changed, isFalse);
    await tap(find.byTooltip('Exact size and rotation'));
    final fields = find.byType(TextField);
    await t.enterText(fields.first, '900');
    await t.pump();
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'))
          .onPressed,
      isNull,
    );
    await t.enterText(fields.last, '150');
    await t.pump();
    expect(t.widget<TextField>(fields.first).controller!.text, '150');
    await tap(find.text('Cancel'));
    await tap(find.byTooltip('Transform tool'));
    await tap(
      find.widgetWithText(CheckedPopupMenuItem<SelectionTransformMode>, 'Warp'),
    );
    expect(find.text('4 × 4'), findsOneWidget);
    await t.dragFrom(view.screen(40, 40), const Offset(18, 8));
    await view.cycle();
    await option('Flip horizontally');
    await tap(find.byTooltip('Cancel transform'));
    expect(s.undoCount, count);
    expect(s.read(32, 40), color);
    await open();
    await option('Flip horizontally');
    await tap(find.byTooltip('Apply transform'));
    expect(s.read(48, 40), color);
    expect(s.undoCount, count + 1);
    s.undo();
    await open();
    await option('Fit selection to canvas');
    await tap(find.byKey(const ValueKey('dock-eraser')));
    expect(s.tool, DrawingTool.eraser);
    expect(s.read(36, 60), color);
    expect(s.undoCount, count + 1);
    await view.close();
  });
}
