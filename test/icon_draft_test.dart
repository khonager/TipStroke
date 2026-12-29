import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/icon_legend.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_icon.dart';

void main() {
  test('each numbered icon has its own draft and replacement', () {
    final ids = legendIcons.map((e) => e.$2.iconId).toList();
    expect(ids.toSet(), hasLength(ids.length));
  });

  testWidgets(
    'draw, preview, apply and restore a saved icon without losing the draft',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('tipstroke-icons');
      addTearDown(() => dir.deleteSync(recursive: true));
      final library = IconLibrary(dir);
      final entry = legendIcons[7];
      final id = entry.$2.iconId;
      await t.binding.setSurfaceSize(const Size(390, 800));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        IconScope(
          notifier: library,
          child: MaterialApp(
            theme: tipStrokeTheme(),
            home: DrawingPage(
              sketchFile: File('${dir.path}/original'),
              brushDirectory: dir,
            ),
          ),
        ),
      );
      Future<void> waitFor(bool Function() check) async {
        for (var i = 0; i < 350; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump(const Duration(milliseconds: 30));
          if (check()) return;
        }
        fail(
          'Timed out. Visible labels: ${t.widgetList<Text>(find.byType(Text)).map((w) => w.data)}',
        );
      }

      final surface = find.byKey(const ValueKey('drawing-surface'));
      await waitFor(() => surface.evaluate().isNotEmpty);
      final dynamic parent = t.state(find.byType(DrawingPage));
      await t.tap(find.byTooltip('Canvas actions'));
      await t.pumpAndSettle();
      await t.tap(find.text('Icon legend'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '#8');
      await t.pump();
      await t.tap(find.text(entry.$3));
      await waitFor(
        () =>
            find.byType(LinearProgressIndicator).evaluate().isEmpty &&
            find.text('Draw icon').hitTestable().evaluate().isNotEmpty,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Draw icon'));
      await waitFor(
        () =>
            find
                .byWidgetPredicate((w) => w is DrawingPage && w.iconDraft)
                .evaluate()
                .isNotEmpty &&
            find.byType(DrawingPage).evaluate().length == 1 &&
            surface.evaluate().length == 1 &&
            find
                .byKey(const ValueKey('tip-button-category:Pens & Pencils'))
                .evaluate()
                .isNotEmpty,
      );
      await t.pumpAndSettle();
      final dynamic editor = t.state(find.byType(DrawingPage));
      final doc = editor.doc as Sketch;
      expect(
        (doc.width, doc.height, doc.nib, doc.size),
        (240, 240, InkNib.stabilized, 20),
      );
      await t.dragFrom(t.getCenter(surface), const Offset(64, 0));
      await t.pump();
      await t.tap(find.byTooltip('Back'));
      await waitFor(() => find.text('Draft preview').evaluate().isNotEmpty);
      expect(library[id], isNull);
      await t.tap(find.text('Apply icon'));
      await waitFor(() => library[id] != null);
      await t.pumpAndSettle();
      expect(find.text('Custom icon'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byWidget(entry.$2),
          matching: find.byType(Image),
        ),
        findsOneWidget,
      );
      final saved = IconLibrary(dir);
      await t.runAsync(saved.load);
      final mask = img.decodePng(saved[id]!)!;
      expect(mask.getPixel(0, 0).a, 0);
      expect(mask.getPixel(120, 120).a, 255);
      await t.tap(find.text(entry.$3));
      await waitFor(() => find.text('Draft preview').evaluate().isNotEmpty);
      await t.pumpAndSettle();
      await t.tap(find.text('Restore original'));
      await waitFor(() => library[id] == null);
      await t.pumpAndSettle();
      expect(library.draft(id).existsSync(), isTrue);
      expect(find.text('Custom icon'), findsNothing);
      await t.tap(find.byTooltip('Close icon legend'));
      await t.pumpAndSettle();
      expect(t.state(find.byType(DrawingPage)), same(parent));
      expect((parent.doc as Sketch).canUndo, isFalse);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
