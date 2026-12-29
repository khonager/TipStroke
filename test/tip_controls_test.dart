import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_controls.dart';
import 'package:ink_lab/tip_adjustment_stamp.dart';
import 'support/canvas_snapshot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final name in ['Smudge', 'Color push', 'Eraser']) {
    testWidgets('$name previews the actual stroke on existing ink', (t) async {
      final doc = Sketch(width: 128, height: 128);
      final tile = Uint32List(Sketch.tilePixels);
      for (int i = 0; i < tile.length; i++) {
        tile[i] = i % 128 < 64 ? 0xff2444ac : 0xffdb4732;
      }
      doc.addImportedTiles(0, {0: tile});
      doc.color = 0xff00ff00;
      doc.size = 40;
      doc.tool = name == 'Eraser' ? DrawingTool.eraser : DrawingTool.smudge;
      doc.colorPushTip = name == 'Color push';
      doc.smudgeStrength = .32;
      if (name == 'Eraser') {
        final catalog = await t.runAsync(
          () => rootBundle.loadString('assets/brushes/android_presets.json'),
        );
        doc.eraserBrush = LibraryBrush.parse(
          catalog!,
        ).singleWhere((b) => b.id == 'ink-v1');
      }
      final view = CanvasSnapshot(t);
      final before = doc.undoCount;
      for (final strength in [.25, .72]) {
        doc.tipOpacity = strength;
        final real = Sketch(width: 128, height: 128)
          ..addImportedTiles(0, {0: Uint32List.fromList(tile)})
          ..tool = doc.tool
          ..size = doc.size
          ..colorPushTip = doc.colorPushTip
          ..smudgeStrength = doc.smudgeStrength
          ..eraserBrush = doc.eraserBrush
          ..tipOpacity = strength;
        const end = Offset(64, 64);
        if (doc.colorPushTip) {
          real.beginColorPush(const Offset(54, 64));
          real.updateColorPush(
            end,
            diameter: real.size,
            strength: real.tipOpacity,
          );
        } else if (name == 'Smudge') {
          real.start(const Offset(58, 64), 1, 0, 0);
          real.extend(end, 1, 0, 0);
        } else {
          real.start(end, 1, 0, 0);
          real.extend(const Offset(70, 64), 1, 0, 0);
          real.extend(end, 1, 0, 0);
        }
        real.finish();
        final color = real.compositePixel(64, 64);
        expect(color, isNot(doc.compositePixel(64, 64)));
        final expected = ((color & 0xffffff) << 8) | 255;
        await t.pumpWidget(
          MaterialApp(
            home: Center(
              child: RepaintBoundary(
                key: view.boundaryKey,
                child: SizedBox.square(
                  dimension: 128,
                  child: ColoredBox(
                    color: const Color(0xffdb4732),
                    child: TipAdjustmentStamp(
                      doc: doc,
                      canvasScale: 1,
                      viewport: const Size.square(128),
                      angle: 0,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        int? actual;
        for (var i = 0; i < 12 && actual != expected; i++) {
          await t.pump(const Duration(milliseconds: 16));
          final read = await view.pixels();
          actual = read(64, 64);
        }
        expect(actual, expected, reason: '$name at $strength');
        expect(doc.read(64, 64), 0xffdb4732);
        expect(doc.undoCount, before);
      }
    });
  }
  void draw(Sketch doc) {
    doc.start(const Offset(15, 20), .8, .7, 0);
    doc.extend(const Offset(70, 20), .8, .7, 0);
    doc.extend(const Offset(15, 20), .8, .7, 0);
    doc.finish();
  }

  testWidgets(
    'a tip adjustment stamps the viewport center without changing saved ink',
    (t) async {
      addTearDown(
        () => rootBundle.evict('assets/brushes/android_presets.json'),
      );
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 128, height: 128));
      final Sketch doc = view.paper.widget.doc;
      doc
        ..tool = DrawingTool.pen
        ..libraryBrush = null
        ..nib = InkNib.direct
        ..color = 0xffee1010
        ..size = 10
        ..tipOpacity = 1;
      final history = doc.undoCount;
      final center = t.getCenter(view.canvas);
      final before = (await view.pixels())(
        center.dx.floor(),
        center.dy.floor(),
      );
      await t.longPress(find.bySemanticsIdentifier('editor-current-tip'));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('tip-Size')).first);
      await t.pump();
      expect(find.byType(TipAdjustmentStamp), findsOneWidget);
      final tip = find.bySemanticsIdentifier('editor-current-tip');
      Finder dockReadout(String value) =>
          find.descendant(of: tip, matching: find.text(value));
      // Only the imprint paints over the canvas. No separate aiming marks.
      expect(
        find.descendant(
          of: find.byType(TipAdjustmentPreview),
          matching: find.byType(CustomPaint),
        ),
        findsOneWidget,
      );
      final sizeReadout = '${doc.size.round()} px';
      expect(dockReadout(sizeReadout), findsOneWidget);
      expect(find.text(sizeReadout), findsOneWidget);
      expect(t.getCenter(dockReadout(sizeReadout)), t.getCenter(tip));
      final pixels = await view.pixels();
      expect([
        for (var y = -24; y <= 24; y++)
          for (var x = -24; x <= 24; x++)
            pixels(center.dx.floor() + x, center.dy.floor() + y),
      ], contains(0xee1010ff));
      expect(doc.read(64, 64), 0);
      expect(doc.undoCount, history);
      await t.pump(const Duration(milliseconds: 301));
      expect(find.byType(TipAdjustmentStamp), findsNothing);
      expect(dockReadout(sizeReadout), findsNothing);
      expect(
        (await view.pixels())(center.dx.floor(), center.dy.floor()),
        before,
      );
      doc.changeTipSize(1);
      doc.color = 0x40808080;
      await t.tap(find.byKey(const ValueKey('tip-Opacity')).first);
      await t.pump();
      final readout = '${(doc.tipOpacity * 100).round()}%';
      expect(find.byType(TipAdjustmentStamp), findsOneWidget);
      expect(dockReadout(readout), findsOneWidget);
      expect(find.text(readout), findsOneWidget);
      await t.pump(const Duration(milliseconds: 301));
      await t.pumpWidget(const SizedBox.shrink());
      await view.cycle();
    },
  );
  testWidgets('eraser stamp reveals lower paint without modifying the layer', (
    t,
  ) async {
    final doc = Sketch(width: 128, height: 128);
    void fill(int layer, int color) => doc.addImportedTiles(layer, {
      0: Uint32List(Sketch.tilePixels)..fillRange(0, Sketch.tilePixels, color),
    });
    fill(0, 0xff1166cc);
    doc.addLayer();
    fill(1, 0xffcc3388);
    doc
      ..tool = DrawingTool.eraser
      ..color = 0xff00ff00
      ..size = 32
      ..tipOpacity = 1;
    final history = doc.undoCount;
    final view = CanvasSnapshot(t);
    await t.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: view.boundaryKey,
            child: SizedBox.square(
              dimension: 128,
              child: ColoredBox(
                color: const Color(0xffcc3388),
                child: TipAdjustmentStamp(
                  doc: doc,
                  canvasScale: 1,
                  viewport: const Size.square(128),
                  angle: 0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (var attempt = 0; attempt < 6; attempt++) {
      await t.pump(const Duration(milliseconds: 16));
      final pixels = await view.pixels();
      expect(pixels(12, 12), 0xcc3388ff);
      if (pixels(64, 64) == 0x1166ccff) break;
      if (attempt == 5) fail('Expected lower blue layer through the eraser');
    }
    expect(doc.compositePixel(64, 64), 0xffcc3388);
    expect(doc.undoCount, history);
    expect(
      doc.compositePixel(64, 64, previewErase: .5),
      Sketch.blend(0xff1166cc, 0xffcc3388, .5),
    );
    doc.setLayerLocked(1, true);
    expect(doc.compositePixel(64, 64, previewErase: 1), 0xffcc3388);
  });

  testWidgets('resizing a Manga stamp preserves the actual screentone pixels', (
    t,
  ) async {
    final catalog = await t.runAsync(
      () => rootBundle.loadString('assets/brushes/android_presets.json'),
    );
    final brush = LibraryBrush.parse(
      catalog!,
    ).singleWhere((brush) => brush.id == 'manga-dots-50-v1');
    final doc = Sketch()
      ..tool = DrawingTool.pen
      ..libraryBrush = brush
      ..color = 0xff000000;
    const viewport = Size(400, 352);
    final view = CanvasSnapshot(t);
    final size = ValueNotifier(64.0);
    addTearDown(size.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: view.boundaryKey,
            child: SizedBox.fromSize(
              size: viewport,
              child: ColoredBox(
                color: Colors.white,
                child: ValueListenableBuilder<double>(
                  valueListenable: size,
                  builder: (_, diameter, _) {
                    doc.changeTipSize(diameter);
                    return TipAdjustmentStamp(
                      doc: doc,
                      canvasScale: 1,
                      viewport: viewport,
                      angle: 0,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    const referenceCenter = Offset(192, 176);
    for (final diameter in [64.0, 300.0, 1200.0]) {
      size.value = diameter;
      await t.pump();
      final reference = Sketch(width: 384, height: 352)
        ..tool = doc.tool
        ..libraryBrush = brush
        ..color = doc.color
        ..size = diameter;
      reference.start(referenceCenter, 1, 0, 0);
      reference.finish();
      final expected = [
        for (final y in [-17, -5, 0])
          for (var x = -160; x <= 160; x++)
            255 - (reference.read(192 + x, 176 + y) >>> 24),
      ];
      expect(expected, containsAll([0, 255]));
      final firstInk = expected.indexWhere((pixel) => pixel < 255);
      List<int> preview = [];
      for (var attempt = 0; attempt < 5; attempt++) {
        final pixels = await view.pixels();
        preview = [
          for (final y in [-17, -5, 0])
            for (var x = -160; x <= 160; x++) pixels(200 + x, 176 + y) >>> 24,
        ];
        // Wait for coverage beyond the previous rim while the worker paints.
        if (preview[firstInk] < 255) break;
      }
      expect(preview, expected, reason: 'preview at ${diameter.round()} px');
    }
    expect(doc.undoCount, 0);
  });
  test(
    'a partial pen pass holds opacity across repeated samples, with pencil and tilt grain',
    () {
      for (final (tool, nib) in [
        (DrawingTool.pencil, InkNib.direct),
        ...InkNib.values.map((n) => (DrawingTool.pen, n)),
      ]) {
        int alphaAt(double opacity) {
          final doc = Sketch(width: 100, height: 64)
            ..tool = tool
            ..nib = nib
            ..tipOpacity = opacity;
          draw(doc);
          return doc.read(41, 20) >>> 24;
        }

        expect(alphaAt(.3), inInclusiveRange(1, 77), reason: '$tool $nib');
        expect(alphaAt(1), greaterThan(alphaAt(.3)));
      }
      final doc = Sketch(width: 100, height: 64)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct;
      draw(doc);
      doc.tool = DrawingTool.eraser;
      doc.tipOpacity = .25;
      draw(doc);
      expect(doc.read(41, 20) >>> 24, 191);
      draw(doc);
      expect(doc.read(41, 20) >>> 24, 143);
      doc.undo();
      expect(doc.read(41, 20) >>> 24, 191);
    },
  );
  test(
    'smudge opacity controls pigment transport independently of its strength',
    () {
      int carriedAlpha(double opacity) {
        final doc = Sketch(width: 90, height: 50)
          ..tool = DrawingTool.pen
          ..nib = InkNib.direct
          ..size = 10;
        doc.start(const Offset(20, 20), 1, 0, 0);
        doc.finish();
        doc.tool = DrawingTool.smudge;
        doc.size = 18;
        doc.tipOpacity = opacity;
        doc.start(const Offset(20, 20), 1, 0, 0);
        doc.extend(const Offset(40, 20), 1, 0, 0);
        doc.finish();
        return doc.read(28, 20) >>> 24;
      }

      expect(carriedAlpha(.2), lessThan(carriedAlpha(1)));
    },
  );
  test(
    'each nib, tool and library tip retains size and opacity in the brush preferences',
    () async {
      final dir = Directory.systemTemp.createTempSync('tip-adjustments');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/brushes.json').writeAsStringSync('{"finger":true}');
      final prefs = await BrushPreferences.load(dir);
      final doc = Sketch()
        ..tips = prefs.tips
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..tipOpacity = .25
        ..changeTipSize(75);
      doc.nib = InkNib.tiltShading;
      expect(doc.tipOpacity, 1);
      expect(doc.preferredSize, 10);
      doc.tool = DrawingTool.eraser;
      doc.tipOpacity = .6;
      doc.changeTipSize(19);
      doc.tool = DrawingTool.pen;
      doc.libraryBrush = prefs.brushes.firstWhere((b) => b.id == 'ink-v1');
      doc.tipOpacity = .5;
      doc.changeTipSize(88);
      doc.start(const Offset(20, 20), 1, 0, 0);
      doc.finish();
      expect(doc.read(20, 20) >>> 24, 128);
      await prefs.save();
      final stored = await BrushPreferences.load(dir);
      doc.tips = stored.tips;
      doc.libraryBrush = null;
      doc.nib = InkNib.direct;
      expect((doc.preferredSize, doc.tipOpacity), (75, .25));
      doc.tool = DrawingTool.eraser;
      expect((doc.preferredSize, doc.tipOpacity), (19, .6));
      final tip = stored.brushes.firstWhere((b) => b.id == 'ink-v1');
      expect((tip.size, tip.opacity), (88, .5));
    },
  );
  test(
    'progressive cels retain the chosen stroke opacity across a tile boundary',
    () {
      final s = Sketch(width: 300, height: 64)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..tipOpacity = .25;
      s.addFrame();
      s.addFrame();
      s.selectFrame(0);
      final points = [
        for (final (x, time) in [(10.0, 0), (265.0, 600000)])
          (
            point: Offset(x, 20),
            pressure: 1.0,
            tilt: 0.0,
            direction: 0.0,
            micros: time,
            speed: 0.0,
          ),
      ];
      expect(
        s.recordStrokeReveal(points, 0, 2, RecordingTiming.fitRange),
        isTrue,
      );
      for (var i = 0; i < 3; i++) {
        s.selectFrame(i);
        expect(s.read(15, 20) >>> 24, 64);
      }
      expect(s.read(261, 20) >>> 24, 64);
    },
  );
  testWidgets('canvas menu and settings share the brush size unit', (t) async {
    addTearDown(() => rootBundle.evict('assets/brushes/android_presets.json'));
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 128, height: 128));
    final Sketch doc = view.paper.widget.doc;
    await t.tap(find.byTooltip('Canvas actions'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tip size unit'));
    await t.pumpAndSettle();
    await t.tap(find.text('Screen size (dp)'));
    await t.pumpAndSettle();
    expect(doc.tips.useScreenSize, isTrue);
    await t.tap(find.byTooltip('Canvas actions'));
    await t.pumpAndSettle();
    await t.tap(find.text('Gestures and pen'));
    await t.pumpAndSettle();
    expect(find.text('One-finger drag'), findsOneWidget);
    expect(find.text('Tip size unit'),findsNothing);
    await t.tap(find.byTooltip('All settings'));
    await t.pumpAndSettle();
    await t.tap(find.text('Drawing'));
    await t.pumpAndSettle();
    expect(find.text('Screen size (dp)'), findsOneWidget);
    await t.tap(find.text('Tip size unit'));
    await t.pumpAndSettle();
    await t.tap(find.text('Canvas pixels (px)'));
    await t.pumpAndSettle();
    expect(doc.tips.useScreenSize, isFalse);
    await t.pumpWidget(const SizedBox.shrink());
    await view.cycle();
  });

  for (final tablet in [true, false]) {
    testWidgets(
      'size and opacity adjust on ${tablet ? 'the docked rail' : 'the pop-up edge rail'}',
      (tester) async {
        final doc = Sketch()
          ..tool = DrawingTool.pen
          ..nib = InkNib.direct;
        var finished = 0;
        String? preview;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (_, refresh) => TipControls(
                  doc: doc,
                  vertical: tablet,
                  onPreview: (value) => preview = value,
                  onChanged: () => refresh(() {}),
                  onFinished: () => finished++,
                ),
              ),
            ),
          ),
        );
        if (!tablet) {
          expect(find.byType(Slider), findsNothing);
          await tester.tap(find.byTooltip('Adjust tip'));
          await tester.pumpAndSettle();
        }
        expect(find.text('px'), findsNothing);
        final size = find.byKey(const ValueKey('tip-Size'));
        final opacity = find.byKey(const ValueKey('tip-Opacity'));
        final sizeRect = tester.getRect(size),
            opacityRect = tester.getRect(opacity);
        expect(sizeRect.height, closeTo(opacityRect.height, .001));
        expect(sizeRect.bottom, lessThanOrEqualTo(opacityRect.top));
        expect(sizeRect.center.dx, closeTo(opacityRect.center.dx, .01));
        expect(sizeRect.width, lessThanOrEqualTo(56));
        expect(sizeRect.height, greaterThan(sizeRect.width));
        final opacityTrack = find.descendant(
          of: opacity,
          matching: find.byType(Slider),
        );
        await tester.tapAt(tester.getCenter(opacityTrack));
        await tester.pump();
        expect(doc.tipOpacity, inInclusiveRange(.51, .54));
        await tester.tapAt(sizeRect.center);
        await tester.pump();
        expect(doc.size, greaterThan(20));
        final firstSize = doc.size, firstOpacity = doc.tipOpacity;
        expect(find.textContaining('Size\n'), findsNothing);
        final hover = await tester.createGesture(
          kind: PointerDeviceKind.stylus,
        );
        await hover.addPointer(location: sizeRect.center);
        await hover.moveTo(sizeRect.center);
        await tester.pump();
        expect(preview, '${doc.size.round()} px');
        await hover.moveTo(Offset(sizeRect.left - 100, sizeRect.top));
        await hover.removePointer();
        await tester.pump();
        expect(find.textContaining('Size\n'), findsNothing);
        final drag = await tester.startGesture(sizeRect.center);
        await tester.pump();
        expect(preview, '${doc.size.round()} px');
        await drag.moveBy(const Offset(-180, 0));
        await drag.moveBy(const Offset(0, -6));
        await tester.pump();
        expect(doc.size, firstSize + 1);
        await drag.up();
        await tester.pump();
        expect(find.textContaining('Size\n'), findsNothing);
        final fade = await tester.startGesture(opacityRect.center);
        await fade.moveBy(const Offset(-180, 0));
        await fade.moveBy(const Offset(0, 6));
        await fade.up();
        await tester.pump();
        expect(doc.tipOpacity, closeTo(firstOpacity - .01, 1e-8));
        expect(finished, 4);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
