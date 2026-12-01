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
      await tester.tap(find.text('Uniform'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Warp').last);
      await tester.pumpAndSettle();
      expect(find.text('4 × 4'), findsOneWidget);
      await tester.tap(find.byTooltip('Flip horizontally'));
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
    },
  );
}
