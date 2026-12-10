import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_controls.dart';
import 'package:ink_lab/tool_dock.dart';

void main() {
  for (final alignment in [
    Alignment.bottomCenter,
    Alignment.centerLeft,
    Alignment.centerRight,
  ]) {
    testWidgets('hold Eraser and slide into a tool at $alignment', (
      tester,
    ) async {
      final choices = <String>[];
      final taps = <DrawingTool>[];
      final vertical = alignment != Alignment.bottomCenter;
      Future<void> build({bool enabled = true}) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: alignment,
              child: SizedBox(
                width: vertical ? 56 : 320,
                height: vertical ? 320 : 48,
                child: ToolDock(
                  vertical: vertical,
                  currentTool: DrawingTool.pen,
                  action: null,
                  onSelect: taps.add,
                  onTools: () {},
                  onHeldTool: enabled ? choices.add : null,
                ),
              ),
            ),
          ),
        ),
      );
      await build();
      final eraser = find.byKey(const ValueKey('dock-eraser'));
      final cell = find.byWidgetPredicate(
        (w) => w is Icon && w.semanticLabel == 'Color push',
      );
      Future<TestGesture> hold() async {
        final hand = await tester.startGesture(tester.getCenter(eraser));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        return hand;
      }

      final first = await hold();
      expect(cell, findsOneWidget);
      await first.moveTo(tester.getCenter(cell));
      await tester.pump();
      expect(find.text('Color push'), findsOneWidget);
      await first.up();
      await tester.pump();
      expect(choices, ['colorPush']);
      expect(cell, findsNothing);
      final outside = await hold();
      await outside.moveTo(const Offset(8, 8));
      await outside.up();
      await tester.pump();
      final interrupted = await hold();
      await interrupted.moveTo(tester.getCenter(cell));
      final second = await tester.startGesture(const Offset(8, 8));
      await tester.pump();
      expect(cell, findsNothing);
      await second.up();
      await interrupted.up();
      await tester.pump();
      expect(choices, ['colorPush']);
      expect(taps, isEmpty);
      await build(enabled: false);
      final disabled = await hold();
      expect(cell, findsNothing);
      await disabled.cancel();
      await tester.tap(eraser);
      expect(taps, [DrawingTool.eraser]);
    });
  }
  testWidgets(
    'secondary modes never replace the eraser or hide the tools button',
    (tester) async {
      DrawingTool current = DrawingTool.pen;
      DrawingAction? action;
      final pixels = ValueNotifier(false);
      addTearDown(pixels.dispose);
      final pressed = <DrawingTool>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, refresh) => Center(
                child: SizedBox(
                  width: 264,
                  height: 48,
                  child: ToolDock(
                    currentTool: current,
                    action: action,
                    showPixelShortcut: pixels,
                    onSelectPixelTip: (_) {},
                    onSelect: (tool) => refresh(() {
                      pressed.add(tool);
                      action = null;
                      current = tool;
                    }),
                    onTools: () async {
                      final choice = await showDrawingToolsTray(
                        context,
                        action: action,
                        showPixelTips: !pixels.value,
                      );
                      if (choice != null)
                        refresh(
                          () => action = DrawingAction.values.byName(choice),
                        );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final keys = [
        for (final tool in DrawingTool.values) ValueKey('dock-${tool.name}'),
        const ValueKey('dock-tools'),
      ];
      final before = {
        for (final key in keys) key: tester.getRect(find.byKey(key)),
      };
      await tester.tap(find.text('Tools'));
      await tester.pumpAndSettle();
      expect(find.text('Brush aids'), findsOneWidget);
      for (final tip in PixelTip.values)
        expect(find.text(tip.label), findsOneWidget);
      await tester.tap(find.text('Lasso fill'));
      await tester.pumpAndSettle();
      expect(action, DrawingAction.lassoFill);
      expect(find.byTooltip('Drawing tools · Lasso fill'), findsOneWidget);
      for (final key in keys)
        expect(tester.getRect(find.byKey(key)), before[key]);
      await tester.tap(find.byKey(const ValueKey('dock-eraser')));
      await tester.pumpAndSettle();
      expect(current, DrawingTool.eraser);
      expect(action, isNull);
      expect(find.text('Drawing tools'), findsNothing);
      pixels.value = true;
      await tester.pump();
      expect(find.byTooltip('Pixel tips'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('dock-tools')));
      await tester.pumpAndSettle();
      for (final tip in PixelTip.values) {
        expect(find.text(tip.label), findsNothing);
      }
      await tester.tap(find.byTooltip('Close drawing tools'));
      await tester.pumpAndSettle();
      final dock = tester.getRect(find.byType(ToolDock));
      for (final key in keys) {
        final center = tester.getCenter(find.byKey(key));
        expect(dock.contains(center), isTrue);
      }
      await tester.tap(find.byTooltip('Pixel tips'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pixel line'));
      await tester.pumpAndSettle();
      expect(pressed, [DrawingTool.eraser]);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'tablet adjustments collapse to a right-hand handle and keep the values',
    (tester) async {
      final doc = Sketch()
        ..tool = DrawingTool.smudge
        ..changeTipSize(80);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: 104,
                height: 250,
                child: TipControls(
                  doc: doc,
                  vertical: true,
                  colorPush: true,
                  onChanged: () {},
                  onFinished: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('tip-Strength')), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(2));
      await tester.tap(find.byTooltip('Hide tip sliders'));
      await tester.pump();
      expect(find.byType(Slider), findsNothing);
      expect(
        tester.getSize(find.byTooltip('Show tip sliders')).width,
        lessThan(56),
      );
      await tester.tap(find.byTooltip('Show tip sliders'));
      await tester.pump();
      expect(find.textContaining('80 px'), findsNothing);
      expect(doc.size, 80);
      expect(tester.takeException(), isNull);
    },
  );
}
