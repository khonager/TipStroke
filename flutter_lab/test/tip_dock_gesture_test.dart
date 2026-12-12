import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_shelf.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets('tip adjustments stay through ink and close on a desk tap', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 128, height: 128));
    await t.binding.setSurfaceSize(const Size(360, 780));
    await t.pump();
    final tip = find
        .descendant(
          of: find.byKey(const ValueKey('brush-shortcuts')),
          matching: find.byWidgetPredicate(
            (w) => w is GestureDetector && w.onLongPressStart != null,
          ),
        )
        .first;
    final button = t.getSemantics(tip);
    expect(button.label, startsWith('Brushes · '));
    expect(
      button,
      containsSemantics(isButton: true, isImage: false, hasTapAction: true),
    );
    final size = find.byKey(const ValueKey('tip-Size'));
    final opacity = find.byKey(const ValueKey('tip-Opacity'));
    expect(size, findsNothing);
    expect(
      t.getCenter(tip).dy,
      closeTo(t.getCenter(find.byKey(const ValueKey('dock-eraser'))).dy, 2),
    );
    final held = await t.startGesture(t.getCenter(tip));
    await t.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await t.pump();
    expect(opacity, findsOneWidget);
    final track = t.getRect(opacity);
    await held.moveTo(track.centerLeft + Offset(track.width * .35, 0));
    await t.pump();
    await held.up();
    await t.pump();
    expect(view.paper.widget.doc.tipOpacity, inInclusiveRange(.2, .5));

    expect(size, findsOneWidget);
    expect(opacity, findsOneWidget);
    expect(find.byType(BrushShelf), findsNothing);

    final pen = await t.startGesture(
      view.screen(50, 50),
      kind: PointerDeviceKind.stylus,
    );
    await pen.moveTo(view.screen(75, 50));
    await pen.up();
    await t.pump();
    expect(view.paper.widget.doc.canUndo, isTrue);
    expect(size, findsOneWidget);
    await t.tapAt(view.screen(60, 60), kind: PointerDeviceKind.stylus);
    await t.pump();
    expect(size, findsOneWidget);

    final desk = view.screen(64, 0) - const Offset(0, 25);
    await t.dragFrom(desk, const Offset(30, 0));
    await t.pump();
    expect(size, findsOneWidget);
    await t.tapAt(desk);
    await t.pump();
    expect(size, findsNothing);
    await t.longPress(tip);
    await t.pump();
    await t.longPress(tip);
    await t.pump();
    expect(size, findsNothing);
    await t.tap(tip);
    await t.pumpAndSettle();
    expect(find.byType(BrushShelf), findsOneWidget);
  });
}
