import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/canvas_preview.dart';

void main() {
  for (final android in [true, false]) {
    testWidgets(
      'full preview edges release overflow on rotation and resize (Android: $android)',
      (t) async {
        final dock = PreviewDock();
        final handles = <int, Rect>{};
        final tucked = <int>{};
        final height = android ? 60.0 : 48.0;
        final width = android ? 64.0 : 44.0;
        final portrait = Size(4 * height, 6 * height);
        final landscape = Size(portrait.height, portrait.width);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        Finder window(int i) => find.descendant(
          of: find.byKey(ValueKey(i)),
          matching: find.byKey(const ValueKey('canvas-preview-window')),
        );

        Future<void> show(Size size, int count) async {
          t.view.physicalSize = size;
          await t.pumpWidget(
            MaterialApp(
              home: Stack(
                fit: StackFit.expand,
                children: [
                  for (var i = 0; i < count; i++)
                    PreviewWindow(
                      key: ValueKey(i),
                      dock: dock,
                      aspectRatio: 1,
                      initialOrigin:
                          size.center(Offset.zero) - const Offset(30, 30),
                      artwork: const ColoredBox(color: Colors.blue),
                      ink: Colors.blue,
                      onRemove: () => fail('Unexpected removal'),
                      onTucked: (value) =>
                          value ? tucked.add(i) : tucked.remove(i),
                      onHandleBounds: !android
                          ? null
                          : (rect) {
                              if (rect == null) {
                                handles.remove(i);
                              } else {
                                handles[i] = rect;
                              }
                            },
                    ),
                ],
              ),
            ),
          );
          await t.pumpAndSettle();
        }

        void check(Size size, int expected) {
          expect(tucked, unorderedEquals(List.generate(expected, (i) => i)));
          if (android) expect(handles.keys, unorderedEquals(tucked));
          final reserved = <Rect>[];
          for (var i = 0; i < 13; i++) {
            final rect = t.getRect(window(i));
            expect(rect.intersect(Offset.zero & size), rect);
            if (!tucked.contains(i)) {
              expect(rect.size, isNot(Size(width, height)));
              continue;
            }
            if (android) expect(handles[i], rect);
            expect(rect.size, Size(width, height));
            expect(i.isEven ? rect.left : size.width - rect.right, 0);
            expect(reserved.any(rect.overlaps), isFalse);
            reserved.add(rect);
          }
        }

        for (var i = 0; i < 13; i++) {
          await show(portrait, i + 1);
          await t.drag(window(i), Offset(i.isEven ? -500 : 500, 0));
          await t.pumpAndSettle();
        }
        check(portrait, 12);
        await show(landscape, 13);
        check(landscape, 8);
        final narrow = Size(width * 2 - 1, height * 3 + 7);
        await show(narrow, 13);
        check(narrow, 3);
        await show(portrait, 13);
        check(portrait, 3);
        await t.tap(window(0));
        await t.pumpAndSettle();
        expect(tucked, {1, 2});
        await show(Size(160, height - 1), 13);
        expect(tucked, isEmpty);
        expect(handles, isEmpty);
        await show(landscape, 13);
        check(landscape, 0);
      },
    );
  }
}
