import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_controls.dart';
import 'package:ink_lab/tool_dock.dart';

void main() {
  testWidgets(
    'secondary modes never replace the eraser or hide the tools button',
    (tester) async {
      DrawingTool current = DrawingTool.pen;
      DrawingAction? action;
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
                    onSelect: (tool) => refresh(() {
                      pressed.add(tool);
                      action = null;
                      current = tool;
                    }),
                    onTools: () async {
                      final choice = await showDrawingToolsTray(
                        context,
                        action: action,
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
        for (final tool in [DrawingTool.pen, DrawingTool.eraser, DrawingTool.select]) ValueKey('dock-${tool.name}'),
        const ValueKey('dock-tools'),
      ];
      final before = {
        for (final key in keys) key: tester.getRect(find.byKey(key)),
      };
      await tester.longPress(find.byKey(const ValueKey('dock-eraser')));
      await tester.pumpAndSettle();
      expect(find.text('Lasso fill'), findsNothing);
      await tester.tap(find.text('Tools'));
      await tester.pumpAndSettle();
      expect(find.text('Brush aids'), findsOneWidget);
      for (final tip in PixelTip.values)
        expect(find.text(tip.label), findsNothing);
      expect(find.text('Smudge'), findsOneWidget);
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
      expect(pressed, [DrawingTool.eraser]);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'tablet adjustments use the shared tool bubble and stay expanded',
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
                  onPreview: (_) {},
                  onChanged: () {},
                  onFinished: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('tip-Strength')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ChromeIsland),
          matching: find.byType(Slider),
        ),
        findsNWidgets(2),
      );
      expect(find.byIcon(Icons.chevron_right), findsNothing);
      expect(doc.size, 80);
      expect(tester.takeException(), isNull);
    },
  );
}
