import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_shelf.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

void main() {
  setUp(() => rootBundle.evict('assets/brushes/android_presets.json'));

  testWidgets('a tap equips an inactive pin and the next tap replaces it', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 128, height: 128));
    final doc = view.paper.widget.doc as Sketch;
    Finder tip(String id) => find.byKey(ValueKey('tip-button-$id'));
    final ink = tip('ink-v1'), pencil = tip('pencil-v1');
    for (var i = 0; i < 80 && pencil.hitTestable().evaluate().isEmpty; i++) {
      await view.cycle();
    }

    await t.tap(pencil);
    await t.pump();
    expect(doc.activeBrush?.id, 'pencil-v1');
    expect(find.byType(BrushShelf), findsNothing);
    expect(t.getSemantics(pencil), containsSemantics(isSelected: true));

    await t.tap(pencil);
    await t.pumpAndSettle();
    final library = t.widget<BrushShelf>(find.byType(BrushShelf));
    expect(library.forPin, isTrue);
    expect(library.active?.id, 'pencil-v1');
    await t.tap(find.widgetWithText(ChoiceChip, 'All'));
    await t.enterText(find.byType(TextField), 'dither');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('pixel-dither-v1')));
    await t.pumpAndSettle();
    expect(doc.activePixelTip?.id, 'pixel-dither-v1');
    expect(ink, findsOneWidget);
    expect(pencil, findsNothing);
    expect(tip('pixel-dither-v1'), findsOneWidget);

    await t.pumpWidget(const SizedBox.shrink());
    await view.cycle();
  });

  testWidgets('tip adjustments stay through ink and close on a desk tap', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 128, height: 128));
    await t.binding.setSurfaceSize(const Size(360, 780));
    await t.pump();
    final ink = find.byKey(const ValueKey('tip-button-ink-v1'));
    for (var i = 0; i < 80 && ink.hitTestable().evaluate().isEmpty; i++) {
      await view.cycle();
    }
    expect(ink.hitTestable(), findsOneWidget);
    final tip = find.byKey(const ValueKey('dock-pen'));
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
    final dock = t.getRect(find.byType(CanvasDock));
    final sizeTrack = t.getRect(size);
    final track = t.getRect(opacity);
    expect(sizeTrack.top, dock.top);
    expect(sizeTrack.left, dock.left);
    expect(track.right, dock.right);
    expect(sizeTrack.right, track.left);
    expect(sizeTrack.size, track.size);
    expect(find.text('Size'), findsNothing);
    expect(find.text('Opacity'), findsNothing);
    expect(
      t.getSemantics(find.bySemanticsLabel('Size')),
      containsSemantics(hasIncreaseAction: true, hasDecreaseAction: true),
    );
    expect(opacity, findsOneWidget);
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
    final inactive = await t.startGesture(t.getCenter(ink));
    await t.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await t.pump();
    final doc = view.paper.widget.doc as Sketch;
    expect(doc.activeBrush?.id, 'ink-v1');
    final opacityRect = t.getRect(opacity);
    await inactive.moveTo(
      opacityRect.centerLeft + Offset(opacityRect.width * .7, 0),
    );
    await inactive.up();
    await t.pump();
    expect(doc.tipOpacity, inInclusiveRange(.6, .9));
    await t.longPress(tip);
    await t.pump();
    expect(size, findsNothing);
    await t.tap(tip);
    await t.pumpAndSettle();
    expect(find.byType(BrushShelf), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    await view.cycle();
  });
}
