import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  testWidgets(
    'small canvas opens in 1 px Pixel pencil and zoom only changes shortcut visibility',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 600);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final dir = Directory.systemTemp.createTempSync('tipstroke-pixel-ui');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/sketch');
      await tester.runAsync(
        () => SketchStore(file).save(Sketch(width: 32, height: 32)),
      );
      await tester.pumpWidget(MaterialApp(home: DrawingPage(sketchFile: file)));
      final surface = find.byKey(const ValueKey('drawing-surface'));
      for (int i = 0; i < 80 && surface.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('Pixel pencil'), findsOneWidget);
      expect(find.text('1 px'), findsOneWidget);
      expect(find.byTooltip('Pixel tips'), findsOneWidget);
      await tester.tap(find.byTooltip('Pixel tips'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pixel line'));
      await tester.pumpAndSettle();
      final library = find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == 'Brush library',
      );
      for (
        var i = 0;
        i < 80 && tester.widget<IconButton>(library).onPressed == null;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump();
      }
      await tester.tap(library);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'dither');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('pixel-dither-v1')));
      await tester.pumpAndSettle();
      expect(find.text('Dither'), findsOneWidget);
      await tester.tap(library);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back to canvas'));
      await tester.pumpAndSettle();
      expect(find.text('Dither'), findsOneWidget);
      final c = tester.getCenter(surface);
      // At the fitted 10x scale this covers document x=13..18 on row 16.
      await tester.dragFrom(c + const Offset(-25, 5), const Offset(50, 0));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo))
            .onPressed,
        isNotNull,
      );
      final saved = Sketch();
      var opened = false;
      final reading = SketchStore(file).open(saved).then((_) => opened = true);
      for (int i = 0; i < 80 && !opened; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(opened, true);
      await reading;
      for (int x = 13; x <= 18; x++) {
        expect(saved.read(x, 16) >>> 24, x.isEven ? 255 : 0);
        expect(saved.read(x, 15), 0);
      }
      final first = await tester.startGesture(c - const Offset(60, 0));
      final second = await tester.startGesture(c + const Offset(60, 0));
      await tester.pump();
      await first.moveTo(c - const Offset(15, 0));
      await second.moveTo(c + const Offset(15, 0));
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Pixel tips'), findsNothing);
      expect(find.text('Dither'), findsOneWidget);
      await tester.tap(find.byTooltip('Pen brushes'));
      await tester.pumpAndSettle();
      expect(find.text('Pixel line'), findsOneWidget);
      final line = find.widgetWithText(
        CheckedPopupMenuItem<Object>,
        'Pixel line',
      );
      await tester.ensureVisible(line);
      await tester.pumpAndSettle();
      await tester.tap(line);
      await tester.pumpAndSettle();
      expect(find.text('Pixel line'), findsOneWidget);
      await tester.tap(find.byTooltip('Canvas actions'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Drawing tools'));
      await tester.tap(find.text('Drawing tools'));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.text('Pixel pencil'),
        find.byType(ListView).last,
        const Offset(0, -100),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pixel pencil'));
      await tester.pumpAndSettle();
      expect(find.text('Pixel pencil'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    },
  );
}
