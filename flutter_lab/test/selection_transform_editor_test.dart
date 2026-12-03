import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/selection_transform_editor.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  testWidgets(
    'warp controls preserve the original on close and save an applied edit',
    (tester) async {
      final s = Sketch(width: 120, height: 120)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 6;
      s.start(const Offset(32, 40), 1, 0, 0);
      s.finish();
      s.selection = const Rect.fromLTWH(20, 25, 40, 30);
      final original = s.encode();
      final count = s.undoCount;
      bool? applied;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  applied = await editSelectionTransform(context, s, () {});
                },
                child: const Text('Transform'),
              ),
            ),
          ),
        ),
      );
      Future<void> open() async {
        await tester.tap(find.text('Transform'));
        await tester.pumpAndSettle();
      }

      await open();
      await tester.tap(find.byTooltip('Exact size and rotation'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.first, '900');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'))
            .onPressed,
        isNull,
      );
      await tester.enterText(fields.last, '150');
      await tester.pump();
      expect(tester.widget<TextField>(fields.first).controller!.text, '150');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Apply'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Uniform'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Warp').last);
      await tester.pumpAndSettle();
      expect(find.text('4 × 4'), findsOneWidget);
      await tester.tap(find.byTooltip('Flip horizontally'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fit selection to canvas'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(applied, isFalse);
      expect(s.encode(), original);
      expect(s.undoCount, count);
      await open();
      await tester.tap(find.byTooltip('Flip horizontally'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(applied, isTrue);
      expect(s.undoCount, count + 1);
      expect(s.read(48, 40), s.color);
      s.undo();
      await open();
      await tester.tap(find.byTooltip('Fit selection to canvas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      // The selection grows 3× and its center moves from (40,40) to (60,60).
      expect(s.read(36, 60), s.color);
      expect(s.undoCount, count + 1);
      s.undo();
      expect(s.read(32, 40), s.color);
    },
  );
}
