import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart' show DrawingPage;
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_group_picker.dart';

import 'support/canvas_snapshot.dart';

void main() {
  setUp(() => rootBundle.evict('assets/brushes/android_presets.json'));
  for (final expanded in [false, true]) {
    testWidgets(
      'Windows dismisses only the ${expanded ? 'library' : 'compact picker'} before the adjustment rail',
      (t) async {
        const mouse = PointerDeviceKind.mouse;
        final view = CanvasSnapshot(t);
        await view.open(
          Sketch(width: 256, height: 256)
            ..tool = DrawingTool.pen
            ..nib = InkNib.direct,
        );
        try {
          await t.binding.setSurfaceSize(const Size(1480, 880));
          final dynamic editor = t.state(find.byType(DrawingPage));
          for (var i = 0; i < 150 && editor.brushPrefs == null; i++) {
            await view.cycle();
          }
          expect(editor.brushPrefs, isNotNull);
          await t.pumpAndSettle();
          final doc = view.paper.widget.doc as Sketch;
          final history = doc.undoToken;
          final tip = find.bySemanticsIdentifier('editor-current-tip');
          final picker = find.byType(TipGroupPicker);
          final size = find.byKey(const ValueKey('tip-Size'));
          final opacity = find.byKey(const ValueKey('tip-Opacity'));
          Future<void> openPicker() async {
            await t.tap(tip, kind: mouse);
            await t.pumpAndSettle();
            if (expanded) {
              await t.tap(find.byTooltip('Open tip library'), kind: mouse);
              await t.pumpAndSettle();
            }
            expect(t.widget<TipGroupPicker>(picker).expanded, expanded);
          }

          await t.longPress(tip, kind: mouse);
          await t.pumpAndSettle();
          await openPicker();
          final margin = view.screen(256, 128) + const Offset(36, 0);
          expect(t.getRect(view.canvas).contains(margin), isTrue);
          final panel = t.getRect(
            find.byKey(t.widget<TipGroupPicker>(picker).panel),
          );
          expect(panel.contains(margin), isFalse);
          // Cancelling is not a dismissal. Neither contact should reach ink.
          await (await t.startGesture(margin, kind: mouse)).cancel();
          await t.pumpAndSettle();
          expect(picker, findsOneWidget);
          await t.tapAt(margin, kind: mouse);
          await t.pumpAndSettle();
          expect(picker, findsNothing);
          expect(size, findsOneWidget);
          expect(opacity, findsOneWidget);
          await t.tapAt(margin, kind: mouse);
          await t.pumpAndSettle();
          expect(size, findsNothing);
          expect(opacity, findsNothing);
          expect(doc.undoToken, same(history));
          expect(doc.canUndo, isFalse);

          // An exposed part of the paper can also dismiss the picker.
          // The same point accepts ink normally on the next click.
          await openPicker();
          final point = view.screen(198, 128);
          await t.tapAt(point, kind: mouse);
          await view.settleInk();
          expect(picker, findsNothing);
          expect(doc.undoToken, same(history));
          expect(doc.read(198, 128), 0);
          await t.tapAt(point, kind: mouse);
          await view.settleInk();
          expect(doc.undoCount, 1);
          expect(doc.read(198, 128) >>> 24, greaterThan(0));
        } finally {
          await view.close();
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }
}
