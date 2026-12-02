import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  testWidgets('the touch mode switches between drawing and navigation', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('tipstroke-touch');
    addTearDown(() => directory.deleteSync(recursive: true));
    await tester.pumpWidget(
      MaterialApp(
        theme: tipStrokeTheme(),
        home: DrawingPage(
          sketchFile: File('${directory.path}/sketch'),
          brushDirectory: directory,
        ),
      ),
    );
    final surface = find.byKey(const ValueKey('drawing-surface'));
    Finder icon(String label) =>
        find.byWidgetPredicate((w) => w is IconButton && w.tooltip == label);
    final draws = icon('Touch draws; switch to navigation');
    final navigates = icon('Touch navigates; switch to drawing');
    final undo = icon('Undo');
    for (var i = 0; i < 100; i++) {
      if (surface.evaluate().isNotEmpty &&
          draws.evaluate().isNotEmpty &&
          tester.widget<IconButton>(draws).onPressed != null) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await tester.pump();
    }
    expect(
      find.bySemanticsLabel(RegExp(r'Canvas zoom \d+ percent')),
      findsOneWidget,
    );
    await tester.tap(draws);
    await tester.pump();
    await tester.tapAt(tester.getCenter(surface));
    await tester.pump();
    expect(tester.widget<IconButton>(undo).onPressed, isNull);
    await tester.tap(navigates);
    await tester.pump();
    await tester.tapAt(tester.getCenter(surface));
    await tester.pump();
    expect(tester.widget<IconButton>(undo).onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  for (final size in [
    const Size(320, 568),
    const Size(360, 700),
    const Size(640, 320),
    const Size(736, 360),
    const Size(768, 1024),
    const Size(1024, 768),
  ]) {
    testWidgets('canvas controls stay reachable and anchored at $size', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final directory = Directory.systemTemp.createTempSync('tipstroke-chrome');
      addTearDown(() => directory.deleteSync(recursive: true));
      final file = File('${directory.path}/sketch');
      const dim = 1024;
      await tester.runAsync(
        () => SketchStore(file).save(Sketch(width: dim, height: dim)),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          initialRoute: '/drawing',
          routes: {
            '/': (_) => const SizedBox.shrink(),
            '/drawing': (_) => DrawingPage(
              sketchFile: file,
              brushDirectory: directory,
              title: 'The orchard',
            ),
          },
        ),
      );
      final surface = find.byKey(const ValueKey('drawing-surface'));
      for (int i = 0; i < 100 && surface.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump();
      }
      expect(surface, findsOneWidget);
      expect(tester.takeException(), isNull);
      final exit = tester.getCenter(find.byTooltip('Back'));
      final export = tester.getCenter(
        find.bySemanticsIdentifier('editor-export'),
      );
      final undo = tester.getCenter(find.byTooltip('Undo'));
      final redo = tester.getCenter(find.byTooltip('Redo'));
      expect((exit - export).distance, lessThan((export - undo).distance));
      expect((undo - redo).distance, lessThan((export - undo).distance));
      final layers = find.bySemanticsIdentifier('editor-layers');
      expect(layers.hitTestable(), findsOneWidget);
      expect(find.text('Layers').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Colors').hitTestable(), findsOneWidget);
      expect(find.text('Tools').hitTestable(), findsOneWidget);
      if (size.shortestSide >= 600) {
        expect(tester.getCenter(find.text('Pencil')).dx, lessThan(80));
      }
      final dockPen = find.byKey(const ValueKey('dock-pen'));
      final penPosition = tester.getCenter(dockPen);
      final paperRect = tester.getRect(surface);
      expect(paperRect.height, greaterThan(size.height * .45));
      final landscapePhone =
          size.width > size.height && size.shortestSide < 600;
      if (landscapePhone) {
        double fittedSquare() {
          final dynamic painter = tester
              .widget<CustomPaint>(
                find
                    .descendant(of: surface, matching: find.byType(CustomPaint))
                    .first,
              )
              .painter;
          return (painter.scale as double) * dim;
        }

        expect(fittedSquare(), greaterThan(size.height * .73));
        expect(
          tester.getRect(find.byKey(const ValueKey('dock-tools'))).right,
          lessThan(paperRect.left),
        );
        expect(
          tester.getRect(find.byTooltip('Colors')).left,
          greaterThan(paperRect.right),
        );
        expect(find.byTooltip('Pen brushes').hitTestable(), findsOneWidget);
        expect(find.byTooltip('Adjust tip').hitTestable(), findsOneWidget);
        await tester.tap(find.byTooltip('Canvas actions'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Animation timeline'));
        await tester.tap(find.text('Animation timeline'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Play animation'), findsOneWidget);
        expect(fittedSquare(), greaterThan(size.height * .55));
        for (final name in [
          'Pencil',
          'Pen',
          'Eraser',
          'Smudge',
          'Select',
          'Tools',
        ]) {
          expect(find.text(name).hitTestable(), findsOneWidget);
        }
        await tester.tap(find.byTooltip('Timeline options'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Close timeline'));
        await tester.pumpAndSettle();
      } else {
        expect(paperRect.width, greaterThan(size.width * .9));
      }
      expect(paperRect.contains(size.center(Offset.zero)), true);
      await tester.tap(find.text('Pencil'));
      await tester.pumpAndSettle();
      expect(tester.getCenter(dockPen), penPosition);
      await tester.tap(find.byTooltip('Export'));
      await tester.pumpAndSettle();
      expect(find.text('Export artwork'), findsOneWidget);
      expect(find.text('Export editable project'), findsOneWidget);
      await tester.tapAt(Offset(size.width - 2, size.height - 2));
      await tester.pumpAndSettle();
      await tester.tap(layers);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close layers'), findsOneWidget);
      await tester.tap(find.byTooltip('Close layers'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(BackButton));
      for (int i = 0; i < 80 && surface.evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(surface, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
    });
  }
}
