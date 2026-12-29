import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  testWidgets(
    'small canvas opens in 1 px Pixel pencil and pixel tips stay in the tip chooser at every zoom',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 600);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final dir = Directory.systemTemp.createTempSync('tipstroke-pixel-ui');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/sketch');
      File('${dir.path}/brushes.json').writeAsStringSync(
        '{"categories":{"Pixel art":["pixel-line-v1"]}}',
      );
      await tester.runAsync(
        () => SketchStore(file).save(Sketch(width: 32, height: 32)),
      );
      await tester.pumpWidget(MaterialApp(
        initialRoute: '/drawing',
        routes: {
          '/': (_) => const SizedBox.shrink(),
          '/drawing': (_) => DrawingPage(sketchFile: file),
        },
      ));
      final surface = find.byKey(const ValueKey('drawing-surface'));
      for (int i = 0; i < 80 && surface.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final library = find.bySemanticsIdentifier('editor-current-tip');
      expect(
        tester.getSemantics(find.bySemanticsIdentifier('editor-current-tip')).label,
        endsWith('Pixel pencil'),
      );
      expect(find.text('1 px'), findsNothing);
      expect(find.byKey(const ValueKey('tip-Size')), findsNothing);
      for (int i = 0; i < 80 && find.byKey(const ValueKey('tip-button-category:Pens & Pencils')).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump();
      }
      final group = find.byKey(const ValueKey('tip-button-category:Pixel art'));
      await tester.scrollUntilVisible(group, 120, scrollable: find.descendant(
        of: find.byKey(const ValueKey('brush-shortcuts')),
        matching: find.byType(Scrollable),
      ));
      await tester.pumpAndSettle();
      final tools = find.byKey(const ValueKey('dock-tools'));
      await tester.tap(tools);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blur'));
      await tester.pumpAndSettle();
      final dynamic editor = tester.state(find.byType(DrawingPage));
      expect(editor.doc.tool, DrawingTool.blur);
      await tester.tap(group);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Open tip library'), findsNothing);
      await tester.tap(group);
      await tester.pumpAndSettle();
      expect(find.text('Pixel art'), findsOneWidget);
      expect(find.byKey(const ValueKey('pixel-dither-v1')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('group-tip-pixel-line-v1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open tip library'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search tips'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'dither');
      await tester.pump();
      final dither = find.byKey(const ValueKey('expanded-Digital-pixel-dither-v1')).hitTestable();
      await tester.tap(dither);
      await tester.pumpAndSettle();
      await tester.tap(dither);
      await tester.pumpAndSettle();
      expect(find.text('Tip Studio'), findsOneWidget);
      expect(find.text('Tip Engine'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Pixel pencil'), findsOneWidget);
      expect(find.byKey(const ValueKey('tip-Size')), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Pixel line'));
      await tester.pumpAndSettle();
      expect(editor.doc.activePixelTip, PixelTip.line);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(dither, findsOneWidget);
      await tester.tap(library);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.bySemanticsIdentifier('editor-current-tip')).label,
        endsWith('Dither'),
      );
      expect(editor.doc.tool, DrawingTool.pen);
      expect(editor.doc.activePixelTip, PixelTip.dither);
      expect(editor.doc.activeBrush.id, 'pixel-dither-v1');
      await tester.tap(library);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open tip library'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Collapse library'), findsOneWidget);
      await tester.tap(library);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.bySemanticsIdentifier('editor-current-tip')).label,
        endsWith('Dither'),
      );
      final c = tester.getCenter(surface);
      // Trace document x=13..18 on row 16 at the fitted scale.
      final scale = tester.getSize(surface).shortestSide / 32;
      await tester.dragFrom(
        c + const Offset(-2.5, .5) * scale,
        Offset(5 * scale, 0),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo))
            .onPressed,
        isNotNull,
      );
      final first = await tester.startGesture(c - const Offset(60, 0));
      final second = await tester.startGesture(c + const Offset(60, 0));
      await tester.pump();
      await first.moveTo(c - const Offset(15, 0));
      await second.moveTo(c + const Offset(15, 0));
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Pixel tips'), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsIdentifier('editor-current-tip')).label,
        endsWith('Dither'),
      );
      await tester.tap(library);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open tip library'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Collapse library'), findsOneWidget);
      await tester.tap(find.byTooltip('Search tips'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'pixel pencil');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('expanded-Digital-pixel-pencil-v1')).hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(library);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.bySemanticsIdentifier('editor-current-tip')).label,
        endsWith('Pixel pencil'),
      );
      await tester.tap(find.byType(BackButton));
      for (int i = 0; i < 300 && surface.evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(surface, findsNothing);
      final saved = Sketch();
      await tester.runAsync(() => SketchStore(file).open(saved));
      for (int x = 13; x <= 18; x++) {
        expect(saved.read(x, 16) >>> 24, x.isEven ? 255 : 0);
        expect(saved.read(x, 15), 0);
      }
    },
  );
}
