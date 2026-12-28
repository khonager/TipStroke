import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/color_tools.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';
import 'support/pending_io.dart';

void main() {
  final picker = find.byTooltip('Colors');
  final first = find.byTooltip('Quick color 1');
  final accept = find.byTooltip('Use color');
  final close = find.byTooltip('Close colors');
  final hex = find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == 'Hex',
  );

  testWidgets(
    'editor discards X, Escape and Back drafts, accepts once and never paints a dismissal',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 128, height: 128));
      await t.binding.setSurfaceSize(const Size(1180, 840));
      await t.pumpAndSettle();
      final Sketch doc = view.paper.widget.doc;
      final colors = t
          .widget<QuickColorShelf>(find.byType(QuickColorShelf))
          .colors;
      final start = doc.color;
      final pixel = doc.read(64, 64);
      const older = 0xff663355;
      colors.record(older);
      colors.previousPickerColor = older;
      await t.tap(find.byTooltip('Average'));
      await t.pumpAndSettle();

      Future<void> edit(String value) async {
        await t.tap(picker);
        await t.pumpAndSettle();
        await t.enterText(hex, value);
        t.testTextInput.hide();
        await t.pump();
      }

      for (final action in ['X', 'Escape', 'Back']) {
        await edit('DA5030');
        switch (action) {
          case 'X':
            await t.ensureVisible(find.byTooltip('Clear history'));
            await t.tap(find.byTooltip('Clear history'));
            await t.pump();
            expect(find.text('Draw to add colors'), findsOneWidget);
            await t.tap(close);
          case 'Escape':
            await t.sendKeyEvent(LogicalKeyboardKey.escape);
          case 'Back':
            await t.binding.handlePopRoute();
        }
        await t.pumpAndSettle();
        expect(hex, findsNothing, reason: action);
        expect(doc.color, start);
        expect(colors.recent, [older]);
        expect(colors.previousPickerColor, older);
      }
      await edit('bad');
      expect(
        t
            .widget<IconButton>(
              find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == 'Use color',
              ),
            )
            .onPressed,
        isNull,
      );
      await t.enterText(hex, 'DA5030');
      await t.pump();
      await t.tap(accept);
      await t.pumpAndSettle();
      expect(doc.color, 0xffda5030);
      expect(colors.previousPickerColor, start);
      expect(colors.recent, [start, older]);
      await edit('DA5030');
      await t.tap(accept);
      await t.pumpAndSettle();
      expect(colors.recent, [start, older]);
      await t.tap(first);
      await t.pumpAndSettle();
      expect(doc.color, start);
      expect(colors.recent, [0xffda5030, start, older]);
      await edit('008855');
      await t.tapAt(view.screen(64, 64));
      await t.pumpAndSettle();
      expect(doc.color, 0xff008855);
      expect(colors.recent, [start, 0xffda5030, older]);
      expect(doc.canUndo, isFalse);
      expect(doc.read(64, 64), pixel);
      await edit('008855');
      await t.ensureVisible(find.byTooltip('Clear history'));
      await t.tap(find.byTooltip('Clear history'));
      await t.pump();
      await t.tap(accept);
      await t.pumpAndSettle();
      expect(colors.recent, isEmpty);
      await finishIO(t, colors.flush());
      await view.close();
    },
  );

  for (final direction in TextDirection.values) {
    testWidgets(
      'outgoing circle reaches the fitted slot, handles quick retaps, resize and reduced motion in ${direction.name}',
      (t) async {
        const red = 0xffee1010, blue = 0xff2255dd, green = 0xff00bb70;
        final colors = ArtistColors()
          ..switchSource()
          ..configureSlots(16)
          ..record(green)
          ..record(blue);
        var active = red;
        var width = 168.0;
        var reduced = false;
        late StateSetter refresh;
        final boundary = GlobalKey();
        void choose(int next) => refresh(() {
          if (next != active) colors.recordSelection(active);
          active = next;
        });
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, update) {
                  refresh = update;
                  return MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(disableAnimations: reduced),
                    child: Directionality(
                      textDirection: direction,
                      child: RepaintBoundary(
                        key: boundary,
                        child: Material(
                          color: const Color(0xff242424),
                          child: SizedBox(
                            width: width,
                            child: QuickColorShelf(
                              colors: colors,
                              drawn: const [],
                              selected: active,
                              openPicker: () {},
                              onSourceChanged: () {},
                              onSelected: choose,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        Future<int> sample(Offset position) async {
          final box =
              boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          final point = box.globalToLocal(position);
          return (await t.runAsync(() async {
            final image = await box.toImage();
            try {
              final data = (await image.toByteData(
                format: ui.ImageByteFormat.rawStraightRgba,
              ))!;
              final index =
                  4 * (point.dy.floor() * image.width + point.dx.floor());
              return data.getUint32(index) >> 8;
            } finally {
              image.dispose();
            }
          }))!;
        }

        await t.pumpAndSettle();
        final from = t.getCenter(picker);
        final to = t.getCenter(first);
        await t.tap(first);
        await t.pump();
        expect(active, blue);
        expect(await sample(from), red & 0xffffff);
        await t.pump(const Duration(milliseconds: 135));
        expect(await sample(from), blue & 0xffffff);
        // The first slot stays bare under the moving color, even during an
        // active tap. A Material splash would lighten its empty center.
        expect(await sample(to), 0x242424);
        expect(
          await sample(Offset.lerp(from, to, .5)! - const Offset(0, 5)),
          red & 0xffffff,
        );
        refresh(() => width = 214);
        await t.pumpAndSettle();
        expect(await sample(t.getCenter(first)), red & 0xffffff);
        await t.tap(first);
        await t.pump(const Duration(milliseconds: 25));
        choose(green);
        await t.pumpAndSettle();
        expect(colors.recent, [red, blue, green]);
        expect(await sample(t.getCenter(picker)), green & 0xffffff);
        expect(await sample(t.getCenter(first)), red & 0xffffff);
        refresh(() => reduced = true);
        await t.pump();
        choose(blue);
        await t.pump();
        expect(await sample(t.getCenter(picker)), blue & 0xffffff);
        expect(await sample(t.getCenter(first)), green & 0xffffff);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'average display blends from the visible shade but selects the latest actual sample',
    (t) async {
      final colors = ArtistColors();
      const red = 0xffee2200, blue = 0xff1133dd, green = 0xff339955;
      var current = red;
      int? picked;
      late StateSetter update;
      await t.pumpWidget(
        MaterialApp(
          home: Material(
            child: Center(
              child: StatefulBuilder(
                builder: (_, refresh) {
                  update = refresh;
                  return QuickColorShelf(
                    colors: colors,
                    drawn: [current],
                    selected: 0xff000000,
                    openPicker: () {},
                    onSourceChanged: () {},
                    onSelected: (c) => picked = c,
                  );
                },
              ),
            ),
          ),
        ),
      );
      Color shade() =>
          (t
                      .widget<DecoratedBox>(
                        find
                            .descendant(
                              of: first,
                              matching: find.byType(DecoratedBox),
                            )
                            .last,
                      )
                      .decoration
                  as BoxDecoration)
              .color!;
      expect(shade(), const Color(red));
      update(() => current = blue);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      final middle = shade();
      expect(middle, isNot(const Color(red)));
      expect(middle, isNot(const Color(blue)));
      update(() => current = green);
      await t.pump();
      expect(shade(), middle);
      await t.tap(first);
      expect(picked, green);
      await t.pumpAndSettle();
      expect(shade(), const Color(green));
      expect(colors.recent, isEmpty);
    },
  );
}
