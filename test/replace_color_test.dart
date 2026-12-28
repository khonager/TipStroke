import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:ink_lab/color_tools.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/hsv_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/replace_color_panel.dart';
import 'support/editor_document.dart';
import 'support/canvas_snapshot.dart';

const skin = 0xffc08060, blue = 0xff3080cf;
const replace = ColorReplacement(source: skin, target: blue);
Uint32List paint() =>
    Uint32List(Sketch.tilePixels)
      ..setAll(0, [skin, skin, skin, 0x80c08060, 0xffc18161]);

void main() {
  test(
    'RGB offsets preserve texture at equal lightness and clamp each channel',
    () {
      const shift = ColorReplacement(
        source: 0xffff0033,
        target: 0xff883c4f,
        tolerance: 16,
      );
      expect(shift.map(0xffff0033), 0xff883c4f);
      expect(shift.map(0xffff1033), 0xff884c4f);
      expect(shift.map(0x7aff1033), 0x7a884c4f);
      expect(shift.map(0xffff1133), 0xffff1133);
      const clipped = ColorReplacement(
        source: 0xff808080,
        target: 0xff00fe01,
        tolerance: 16,
      );
      expect(clipped.map(0x80709070), 0x8000ff00);
    },
  );

  test('match straight RGB exactly or transfer nearby shades and coverage', () {
    expect(replace.map(0x80c08060), 0x803080cf);
    expect(replace.map(0xffc18161), 0xffc18161);
    const shift = ColorReplacement(source: skin, target: blue, tolerance: 10);
    expect(shift.map(0x40b67656), 0x402676c5);
    expect(shift.map(0xffcb8060), 0xffcb8060);
    expect(shift.map(0), 0);
    const redToBlue = ColorReplacement(
      source: 0xffff0000,
      target: 0xff0000ff,
      tolerance: 128,
      shading: ShadeTransfer.lightness,
    );
    expect(redToBlue.map(0xff800000), 0xff000080);
    expect(redToBlue.map(0xffff8080), 0xff8080ff);
    expect(
      const ColorReplacement(
        source: skin,
        target: blue,
        tolerance: 10,
        shading: ShadeTransfer.flat,
      ).map(0x40b67656),
      0x403080cf,
    );
  });

  test(
    'moving selection protects the shield, duplicated cels and saved snapshots undo together',
    () async {
      final doc = Sketch(width: 8, height: 8)
        ..addImportedTiles(0, {0: paint()})
        ..addFrame(duplicate: true)
        ..addFrame(duplicate: true);
      final history = doc.undoCount;
      final previous = doc.snapshotForDisk();
      final left = PixelSelection.rectangle(const Rect.fromLTWH(0, 0, 3, 1))
          .combined(
            PixelSelection.rectangle(const Rect.fromLTWH(1, 0, 2, 1)),
            SelectionOperation.subtract,
          );
      final right = PixelSelection.rectangle(const Rect.fromLTWH(2, 0, 1, 1));
      doc.region = left;
      expect(
        await doc.replacePaint(
          replace,
          layers: {0},
          first: 0,
          last: 1,
          area: left,
          overrides: {1: right},
        ),
        2,
      );
      expect(doc.undoCount, history + 1);
      expect(doc.selectedFrame, 2);
      expect(doc.read(2, 0), skin);
      expect(previous.layers.single.cels[doc.frameId(0)]![0]![0], skin);
      final copy = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      copy.selectFrame(0);
      expect([for (var x = 0; x < 3; x++) copy.read(x, 0)], [blue, skin, skin]);
      copy.selectFrame(1);
      expect([for (var x = 0; x < 3; x++) copy.read(x, 0)], [skin, skin, blue]);
      doc.undo();
      expect(doc.region, left);
      for (var f = 0; f < 3; f++) {
        doc.selectFrame(f);
        expect(doc.read(0, 0), skin);
        expect(doc.read(2, 0), skin);
      }
      doc.redo();
      doc.selectFrame(1);
      expect(doc.read(2, 0), blue);
      doc.selectFrame(0);
      expect(doc.read(0, 0), blue);
    },
  );

  test(
    'locked and linked layers stay intact, shared backgrounds only change once',
    () async {
      final doc = Sketch(width: 8, height: 8)
        ..addImportedTiles(0, {0: paint()})
        ..setTimelineBackground(0, true)
        ..addLayer()
        ..addImportedTiles(1, {0: paint()})
        ..setLayerLocked(1, true)
        ..addLinkedColorLayer(skin)
        ..addFrame(duplicate: true);
      final history = doc.undoCount;
      expect(doc.canReplacePaint(2), false);
      expect(
        await doc.replacePaint(replace, layers: {0, 1, 2}, first: 1, last: 1),
        0,
      );
      expect(doc.undoCount, history);
      expect(
        await doc.replacePaint(replace, layers: {0, 1, 2}, first: 0, last: 1),
        4,
      );
      doc.selectLayer(1);
      expect(doc.read(0, 0), skin);
      doc.selectLayer(0);
      expect(doc.read(3, 0), 0x803080cf);
      expect(doc.samplePaint(0, 3, 0, {0}), blue);
      doc.undo();
      expect(doc.read(0, 0), skin);
    },
  );

  test(
    'cancelled multi-layer replacement is atomic and leaves no undo',
    () async {
      final doc = Sketch(width: 8, height: 8)
        ..addImportedTiles(0, {0: paint()})
        ..addLayer()
        ..addImportedTiles(1, {0: paint()});
      final history = doc.undoCount;
      expect(
        await doc.replacePaint(
          replace,
          layers: {0, 1},
          first: 0,
          last: 0,
          cancelled: () => true,
        ),
        0,
      );
      expect(doc.undoCount, history);
      expect(doc.read(0, 0), skin);
      expect(
        await doc.replacePaint(replace, layers: {0, 1}, first: 0, last: 0),
        8,
      );
      expect(doc.undoCount, history + 1);
      doc.undo();
      expect(doc.read(0, 0), skin);
      doc.selectLayer(0);
      expect(doc.read(0, 0), skin);
    },
  );

  test('an oversized animation leaves the entire document unchanged', () async {
    final doc = Sketch(width: 8, height: 8)..addImportedTiles(0, {0: paint()});
    for (int i = 0; i < doc.undoBudgetTiles; i++) {
      doc.addFrame(duplicate: true);
    }
    final before = doc.undoToken;
    await expectLater(
      doc.replacePaint(
        replace,
        layers: {0},
        first: 0,
        last: doc.frameCount - 1,
      ),
      throwsFormatException,
    );
    expect(doc.undoToken, same(before));
    expect(doc.read(0, 0), skin);
    doc.selectFrame(0);
    expect(doc.read(0, 0), skin);
  });

  testWidgets('live target wheel shows the latest ink before lift on phones', (
    t,
  ) async {
    final canvas = CanvasSnapshot(t);
    final doc = Sketch(width: 320, height: 320)
      ..addImportedTiles(0, {0: paint()})
      ..color = skin;
    await t.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        theme: tipStrokeTheme(),
        home: Scaffold(body: ReplaceColorPanel(
          onFinish: (_) {},
          camera: (
            scale: 1, rotation: 0, origin: Offset.zero, logical: (p) => p,
            navigate: (_, _, _, _) {}, interrupt: () {}, finish: () {}, fit: () {},
          ),
          doc: doc,
          colors: ArtistColors(),
          drawn: const [],
        )),
      ),
    );
    final raw = find.byType(RawImage);
    final wheel = find.byType(HsvSurface);
    Future<void> waitForPreview(int edge, int expected) async {
      for (var i = 0; i < 150; i++) {
        await canvas.cycle();
        if (raw.evaluate().isEmpty) continue;
        final image = t.widget<RawImage>(raw).image!;
        if (image.width != edge) continue;
        final data = await t.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
        );
        if (data!.getUint32(0) == ((expected << 8) | 255) & 0xffffffff) return;
      }
      fail('Preview did not reach ${expected.toRadixString(16)} at $edge');
    }

    await waitForPreview(320, 0xffed6a5a);
    for (final size in [const Size(320, 568), const Size(480, 320), const Size(1024, 768)]) {
      await t.binding.setSurfaceSize(size);
      await t.pumpAndSettle();
      expect(find.byTooltip('Frames'), findsNothing);
      await t.tap(find.byTooltip('Replace with'));
      await t.pumpAndSettle();
      await t.ensureVisible(wheel);
      await t.pumpAndSettle();
      final box = t.getRect(wheel);
      expect(box.width, greaterThanOrEqualTo(112));
      expect(t.getSize(raw).shortestSide, greaterThanOrEqualTo(200));
      final popup = find.ancestor(of: wheel, matching: find.byType(ChromeIsland));
      final drag = await t.startGesture(box.centerRight - const Offset(10, 0));
      await t.pump();
      int target() => t.widget<HsvSurface>(wheel).color.toColor().toARGB32();
      expect(t.widget<ChromeIsland>(popup).transparent, isTrue);
      expect(t.getRect(wheel), box);
      final red = target();
      await waitForPreview(224, red);
      for (var step = 1; step <= 16; step++) {
        await drag.moveTo(
          Offset.lerp(box.centerRight, box.bottomCenter, step / 16)!,
        );
        await t.pump();
      }
      expect(target(), isNot(red));
      await waitForPreview(224, target());
      expect(doc.read(0, 0), skin);
      await drag.up();
      await waitForPreview(320, target());
      expect(t.widget<ChromeIsland>(popup).transparent, isFalse);
      await t.tap(find.byTooltip('Close colors'));
      await t.pumpAndSettle();
      await waitForPreview(320, 0xffed6a5a);
      expect(find.byTooltip('Apply').hitTestable(), findsOneWidget);
    }

    await t.tap(find.byTooltip('Replace with'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Values'));
    await t.pumpAndSettle();
    final slider = find.descendant(of: find.byKey(const ValueKey('color-palette')), matching: find.byType(Slider)).first;
    await t.ensureVisible(slider);
    await t.pumpAndSettle();
    final position = t.getCenter(slider);
    final slide = await t.startGesture(position);
    await slide.moveBy(const Offset(40, 0));
    await t.pump();
    final popup = find.ancestor(of: slider, matching: find.byType(ChromeIsland));
    expect(t.widget<ChromeIsland>(popup).transparent, isTrue);
    expect(t.getCenter(slider), position);
    await slide.cancel();
    await t.pump();
    expect(t.widget<ChromeIsland>(popup).transparent, isFalse);
    await t.tap(find.byTooltip('Close colors'));
    await t.pumpAndSettle();
    expect(doc.read(0, 0), skin);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Replace color hides inactive controls and restores them on cancel or Back', (t) async {
    final canvas = CanvasSnapshot(t);
    await canvas.open(Sketch(width: 128, height: 128)..addImportedTiles(0, {0: paint()}));
    await t.binding.setSurfaceSize(const Size(1152, 720));
    await t.pumpAndSettle();
    final doc = editorDocument(t);
    final tools = find.byKey(const ValueKey('dock-tools'));
    final before = doc.undoCount;
    final position = canvas.screen(64, 64);
    for (final back in [false, true]) {
      await t.tap(tools);
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Replace color'));
      await t.tap(find.text('Replace color'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      final preview = find.descendant(
        of: find.byType(ReplaceColorPanel),
        matching: find.byType(RawImage),
      );
      for (var i = 0; i < 100 && preview.evaluate().isEmpty; i++) {
        await canvas.cycle();
      }
      expect(preview, findsOneWidget);
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(CanvasHeader), findsNothing);
      expect(find.byType(CanvasDock), findsNothing);
      expect(find.byTooltip('Canvas actions'), findsNothing);
      expect(find.bySemanticsIdentifier('editor-layers'), findsNothing);
      final hidden = find.byKey(const ValueKey('dock-tools'), skipOffstage: false);
      expect(hidden.hitTestable(), findsNothing);
      final buttonFocus = find.descendant(
        of: hidden,
        matching: find.byType(Focus, skipOffstage: false),
        skipOffstage: false,
      );
      expect(buttonFocus, findsWidgets);
      for (final node in buttonFocus.evaluate()) {
        expect(Focus.of(node, scopeOk: true, createDependency: false).canRequestFocus, isFalse);
      }
      expect(canvas.screen(64, 64), position);
      expect(find.byTooltip('Cancel').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Replace with').hitTestable(), findsOneWidget);
      await t.tapAt(const Offset(18, 18));
      await t.pump();
      expect(find.byType(ReplaceColorPanel), findsOneWidget);
      if (back) {
        await t.binding.handlePopRoute();
      } else {
        await t.tap(find.byTooltip('Cancel'));
      }
      await t.pumpAndSettle();
      expect(find.byType(ReplaceColorPanel), findsNothing);
      expect(tools.hitTestable(), findsOneWidget);
      expect(find.byTooltip('Canvas actions').hitTestable(), findsOneWidget);
      expect(doc.undoCount, before);
      expect(doc.read(0, 0), skin);
      expect(canvas.screen(64, 64), position);
    }
    await canvas.close();
  });

  testWidgets(
    'open from Tools, sample actual ink, preview and apply across frames',
    (t) async {
      final canvas = CanvasSnapshot(t);
      await canvas.open(
        Sketch(width: 64, height: 64)
          ..addImportedTiles(0, {
            0: Uint32List(Sketch.tilePixels)
              ..fillRange(0, Sketch.tilePixels, skin),
          })
          ..addFrame(duplicate: true),
      );
      final doc = editorDocument(t)..color = blue;
      await t.tap(find.byKey(const ValueKey('dock-tools')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Replace color'));
      await t.tap(find.text('Replace color'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.binding.setSurfaceSize(const Size(360, 740));
      await t.pump();
      final raw = find.descendant(
        of: find.byType(ReplaceColorPanel),
        matching: find.byType(RawImage),
      );
      for (var i = 0; i < 100 && raw.evaluate().isEmpty; i++) {
        await canvas.cycle();
      }
      expect(raw, findsOneWidget);
      expect(doc.read(0, 0), skin);
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(CanvasHeader), findsNothing);
      expect(find.byKey(const ValueKey('dock-tools')), findsNothing);
      final playhead = doc.selectedFrame;
      await t.tap(find.byTooltip('Frames'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Previous frame'));
      await t.pumpAndSettle();
      expect(doc.selectedFrame, playhead);
      await t.tap(find.text('This frame'));
      await t.pumpAndSettle();
      expect(find.text('Frames 1 – 1'), findsOneWidget);
      await t.tap(find.text('All frames'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Frames'));
      await t.pumpAndSettle();
      final picker = await t.startGesture(t.getCenter(raw));
      await t.pump();
      expect(
        find.byKey(const ValueKey('finger-color-preview')),
        findsOneWidget,
      );
      await picker.moveBy(const Offset(15, 5));
      await picker.up();
      await t.pump();
      expect(find.byKey(const ValueKey('finger-color-preview')), findsNothing);
      final center = t.getCenter(raw);
      final a = await t.startGesture(center - const Offset(30, 0));
      final b = await t.startGesture(center + const Offset(30, 0));
      await a.moveBy(const Offset(-35, 0));
      await b.moveBy(const Offset(35, 0));
      await a.up();
      await b.up();
      await t.pump();
      expect(canvas.paper.zoom, greaterThan(1));
      final fixed = await t.startGesture(center - const Offset(90, 0));
      final moving = await t.startGesture(center + const Offset(90, 0));
      await moving.moveBy(const Offset(-110, 0), timeStamp: const Duration(milliseconds: 60));
      await moving.up(timeStamp: const Duration(milliseconds: 80));
      await fixed.up(timeStamp: const Duration(milliseconds: 90));
      await t.pumpAndSettle();
      expect(canvas.paper.zoom, 1);
      expect(canvas.paper.pan, Offset.zero);
      await t.tap(find.byTooltip('Replacement settings'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Fit'));
      await t.tap(find.text('Fit'));
      await t.pumpAndSettle();
      expect(canvas.paper.zoom, 1);
      await t.tap(find.byTooltip('Lasso'));
      await canvas.cycle();
      final bounds = t.getRect(raw);
      final pen = await t.startGesture(bounds.topLeft + const Offset(4, 4));
      await pen.moveTo(bounds.topCenter + const Offset(0, 4));
      await pen.moveTo(bounds.bottomCenter - const Offset(0, 4));
      await pen.moveTo(bounds.bottomLeft + const Offset(4, -4));
      await pen.up();
      await canvas.cycle();
      expect(doc.read(10, 10), skin);
      await t.tap(find.byTooltip('Replace with'));
      await t.pumpAndSettle();
      final wheel = find.byType(HsvSurface);
      await t.tapAt(t.getRect(wheel).centerLeft + const Offset(10, 0));
      await t.pump();
      final target = t.widget<HsvSurface>(wheel).color.toColor().toARGB32();
      await t.tap(find.byTooltip('Use color'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Apply'));
      await t.pumpAndSettle();
      expect(find.byType(ReplaceColorPanel), findsNothing);
      expect(find.byTooltip('Canvas actions').hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('dock-tools')).hitTestable(), findsOneWidget);
      final result = doc.read(10, 10);
      expect(result, target);
      expect(result, isNot(skin));
      doc.selectFrame(0);
      expect(doc.read(10, 10), result);
      expect(doc.read(50, 10), skin);
      doc.undo();
      expect(doc.read(10, 10), skin);
      await t.pumpWidget(const SizedBox());
      await canvas.cycle();
    },
  );
}
