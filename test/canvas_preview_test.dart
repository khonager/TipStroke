import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/canvas_preview.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'support/canvas_snapshot.dart';

class _CountingSketch extends Sketch {
  _CountingSketch() : super(width: 16, height: 16);
  int captures = 0;

  @override
  SketchDiskImage snapshotForCanvasPreview() {
    captures++;
    return super.snapshotForCanvasPreview();
  }
}

void main() {
  testWidgets('hidden edits refresh on first pull and reuse the clean thumbnail', (t) async {
    final doc = _CountingSketch()..setBackground(0xffff0000,1);
    final changes=ValueNotifier(0);
    addTearDown(changes.dispose);
    await t.pumpWidget(MaterialApp(home:Scaffold(body:CanvasPreview(
      doc:doc,changes:changes,onRemove:(){}))));
    final window=find.byKey(const ValueKey('canvas-preview-window'));
    Future<void> checkBlue([int channel=2]) async {
      final image=find.descendant(of:window,matching:find.byType(RawImage));
      final finder=find.byType(RawImage);
      for(int i=0;i<200 && finder.evaluate().isEmpty;i++){
        await t.runAsync(()=>Future<void>.delayed(const Duration(milliseconds:3)));
        await t.pump(const Duration(milliseconds:10));
      }
      final raw=t.widget<RawImage>(image.evaluate().isEmpty?finder.first:image.first).image!;
      final bytes=await t.runAsync(()=>raw.toByteData());
      final offset = (8 * 16 + 8) * 4;
      expect(bytes!.getUint8(offset+channel),255);
      expect(bytes.getUint8(offset),0);
      expect(bytes.getUint8(0),255);
    }
    await t.drag(window,const Offset(820,0));
    await t.pumpAndSettle();
    final captures=doc.captures;
    doc
      ..tool=DrawingTool.pen
      ..color=0xff0000ff
      ..size=8
      ..start(const Offset(2,8),1,0,0)
      ..extend(const Offset(14,8),1,0,0)
      ..finish();
    changes.value++;
    changes.value++;
    await t.pump(const Duration(milliseconds:350));
    expect(doc.captures,captures);
    final center=t.getCenter(window);
    final pull=await t.startGesture(center);
    await t.pump();
    await pull.moveTo(center-const Offset(55,0));
    await t.pumpAndSettle();
    await checkBlue();
    expect(doc.captures,captures+1);
    await pull.cancel();
    await t.pumpAndSettle();
    await t.tap(window);
    await t.pumpAndSettle();
    await checkBlue();
    expect(doc.captures,captures+1);
    await t.drag(window,const Offset(820,0));
    await t.pumpAndSettle();
    doc.undo();
    changes.value++;
    final stale=await t.startGesture(t.getCenter(window));
    await t.pump();
    await stale.cancel();
    doc..color=0xff00ff00..start(const Offset(2,8),1,0,0)..extend(const Offset(14,8),1,0,0)..finish();
    changes.value++;
    final green=await t.startGesture(t.getCenter(window));
    await green.moveTo(t.getCenter(window)-const Offset(55,0));
    await t.pumpAndSettle();
    await checkBlue(1);
    await green.moveTo(center-const Offset(80,0));
    await green.up();
    await t.pumpAndSettle();
    await checkBlue(1);
  });

  testWidgets('canvas preview shows wet ink before lift and removes cancelled ink', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 512, height: 512)..setBackground(0xffffffff, 1));
    await t.tap(find.byTooltip('Canvas actions'));
    await t.pumpAndSettle();
    final item = find.text('Canvas preview');
    await t.ensureVisible(item);
    await t.tap(item);
    await t.pumpAndSettle();
    final doc = view.paper.widget.doc as Sketch;
    doc
      ..tool = DrawingTool.pen
      ..color = 0xffc93722
      ..size = 50;
    final center = t.getCenter(find.byKey(const ValueKey('canvas-preview-artwork')));
    Future<int> sample() async {
      await t.pump(const Duration(milliseconds: 60));
      final pixels = await view.pixels();
      return pixels(center.dx.floor(), center.dy.floor());
    }
    expect(await sample(), 0xffffffff);
    final stroke = await t.startGesture(view.screen(180, 256), kind: ui.PointerDeviceKind.stylus);
    // The default Round brush stabilizes by elapsed input time. A move at
    // the same timestamp as pen-down would leave the nib at the start.
    await stroke.moveTo(
      view.screen(320, 256),
      timeStamp: const Duration(milliseconds: 16),
    );
    await t.pump();
    for (var i = 0; i < 6; i++) {
      await view.cycle();
      await t.pump(const Duration(milliseconds: 55));
    }
    expect(doc.wetStroke, isTrue);
    expect(doc.read(256, 256), 0xffc93722);
    expect(await sample(), 0xc93722ff);
    expect(doc.snapshotForDisk().layers.first.tiles, isEmpty);
    await stroke.cancel();
    await t.pump();
    expect(await sample(), 0xffffffff);
    await view.close();
  });

  test(
    'clip placement captures paint at the key time without changing the open cel',
    () {
      final doc = Sketch(width: 32, height: 32);
      doc.addLayer();
      doc.addImportedTiles(1, {
        0: Uint32List(Sketch.tilePixels)..[0] = 0xffaa3322,
      });
      doc.addFrame();
      doc.addImportedTiles(1, {
        0: Uint32List(Sketch.tilePixels)..[0] = 0xff1166cc,
      });
      doc.setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 10);
      doc.setFrameMediaTiming(1, sourceTimeUs: 20, durationUs: 10);
      final first = doc.snapshotForMediaPreview(5);
      expect(doc.snapshotForMediaPreview(15).layers[1].tiles, isEmpty);
      expect(
        doc.snapshotForMediaPreview(25).layers[1].tiles[0]![0],
        0xff1166cc,
      );
      expect(first.layers[1].tiles[0]![0], 0xffaa3322);
      expect(doc.selectedFrame, 1);
    },
  );
  test(
    'timeline thumbnails and canvas previews skip hidden paint but keep clipping alpha',
    () {
      final doc = Sketch(width: 32, height: 32);
      final mask = Uint32List(Sketch.tilePixels)..[0] = 0xff334455;
      final paint = Uint32List(Sketch.tilePixels)
        ..[0] = 0xffff6622
        ..[1] = 0xffff6622;
      doc.addImportedTiles(0, {0: mask});
      doc.addLayer();
      doc.addImportedTiles(1, {0: paint});
      doc.setLayerClip(1, 0);
      doc.setLayerVisible(0, false);
      doc.addLayer();
      doc.addImportedTiles(2, {0: paint});
      doc.setLayerOpacity(2, 0);
      doc.addFrame();
      final thumbnail = doc.snapshotForFramePreview(0);
      doc.selectFrame(0);
      doc.previewLayerAppearance(2, .5, LayerBlendMode.normal);
      final shown = doc.snapshotForCanvasPreview();
      expect(shown.layers[2].tiles, isNotEmpty);
      doc.clearLayerAppearancePreview();
      for (final preview in [thumbnail, doc.snapshotForCanvasPreview()]) {
        expect(preview.layers[0].tiles, isNotEmpty);
        expect(preview.layers[2].tiles, isEmpty);
        final rendered = Sketch()..restoreFromDisk(preview);
        expect(rendered.compositePixel(0, 0), 0xffff6622);
        expect(rendered.compositePixel(1, 0), doc.effectiveBackground);
      }
      expect(doc.snapshotForDisk().layers[2].tiles, isNotEmpty);
    },
  );
  testWidgets('canvas preview resizes, tucks, restores, and drops on trash', (
    tester,
  ) async {
    final doc = Sketch(width: 128, height: 128);
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, refresh) => changes.value < 2
                ? CanvasPreview(
                    doc: doc,
                    changes: changes,
                    onRemove: () => refresh(() => changes.value = 2),
                  )
                : const SizedBox(),
          ),
        ),
      ),
    );
    final preview = find.byKey(const ValueKey('canvas-preview-window'));
    final first = tester.getRect(preview);
    expect(first.width, 180);
    await tester.dragFrom(
      first.bottomRight - const Offset(4, 4),
      const Offset(56, 56),
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(preview).width, greaterThan(first.width + 30));

    final artwork = find.byKey(const ValueKey('canvas-preview-artwork'));
    await tester.drag(preview, const Offset(-90, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(artwork, findsOneWidget);
    await tester.pumpAndSettle();
    expect(artwork, findsNothing);
    expect(tester.getRect(preview).width, 44);
    expect(find.bySemanticsLabel('Tucked canvas preview'), findsOneWidget);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(tester.getRect(preview).width, greaterThan(first.width + 30));

    final center = tester.getCenter(preview);
    await tester.dragFrom(center, const Offset(400, 564) - center);
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
    expect(doc.undoCount, 0);
  });

  testWidgets('preview tab stretches on either edge, settles and pulls free', (t) async {
    final doc = Sketch(width: 128, height: 128);
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    await t.pumpWidget(MaterialApp(home: Scaffold(body:
      CanvasPreview(doc: doc, changes: changes, onRemove: () => fail('removed')),
    )));
    final window = find.byKey(const ValueKey('canvas-preview-window'));
    final bead = find.byKey(const ValueKey('canvas-preview-paint'));
    for (final sign in [-1.0, 1.0]) {
      await t.drag(window, Offset(sign * 820, 0));
      await t.pumpAndSettle();
      expect(bead, findsOneWidget);
      expect(t.getSize(window), const Size(44, 48));
      expect(t.getCenter(window).dx, sign < 0 ? 22 : 778);
      final pull = await t.startGesture(t.getCenter(window));
      await pull.moveBy(Offset(-sign * 25, 0));
      await t.pump();
      expect(bead, findsOneWidget);
      await pull.cancel();
      await t.pumpAndSettle();
      expect(bead, findsOneWidget);
      expect(t.binding.hasScheduledFrame, isFalse);
      final forming = find.byKey(const ValueKey('canvas-preview-forming'));
      final start = t.getCenter(window);
      final drag = await t.startGesture(start);
      await drag.moveTo(start + Offset(-sign * 44, 0));
      await t.pumpAndSettle();
      expect(bead, findsOneWidget);
      expect(t.getSize(forming).width, inExclusiveRange(30, 150));
      await drag.moveTo(start + Offset(-sign * 55, 0));
      await t.pumpAndSettle();
      final almost = t.getRect(forming);
      expect(almost.width, closeTo(64, 1));
      await drag.moveTo(start + Offset(-sign * 57, 0));
      await t.pump();
      expect(forming, findsNothing);
      await t.pumpAndSettle();
      expect((t.getCenter(window) - almost.center).distance, lessThan(3));
      await drag.moveTo(start + Offset(-sign * 240, 0));
      await t.pumpAndSettle();
      final large = t.getRect(window);
      expect(large.width, greaterThan(200));
      await drag.moveTo(start + Offset(-sign * 130, 0));
      await t.pumpAndSettle();
      final chosen = t.getRect(window);
      expect(chosen.width, inExclusiveRange(100, large.width));
      await drag.moveTo(start);
      await t.pumpAndSettle();
      expect(bead, findsOneWidget);
      await drag.up();
      await t.pumpAndSettle();
      expect(t.getSize(window), const Size(44, 48));
      final reopen = await t.startGesture(start);
      await reopen.moveTo(start + Offset(-sign * 130, 0));
      await t.pumpAndSettle();
      expect(t.getRect(window), chosen);
      await reopen.up();
      await t.pump();
      expect(t.getRect(window), chosen);
      await t.pumpAndSettle();
      expect(bead, findsNothing);
      expect(t.getRect(window), chosen);
    }
    expect(doc.undoCount, 0);
  });

  testWidgets('tucked tab has one continuous color and follows the palette without captures', (t) async {
    final doc = _CountingSketch();
    final changes = ValueNotifier(0);
    final palette = ValueNotifier([0xfff01010]);
    addTearDown(changes.dispose);
    addTearDown(palette.dispose);
    Rect? reserved;
    await t.pumpWidget(MaterialApp(home: Scaffold(body:
      CanvasPreview(doc: doc, changes: changes, palette: palette,
        onHandleBounds: (rect) => reserved = rect, onRemove: () {}),
    )));
    final window = find.byKey(const ValueKey('canvas-preview-window'));
    final bead = find.byKey(const ValueKey('canvas-preview-paint'));
    Future<Color> sample(bool right) async {
      final painter = t.widget<CustomPaint>(find.descendant(
        of: bead, matching: find.byType(CustomPaint),
      )).painter!;
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), const Size(64, 60));
      final picture = recorder.endRecording();
      final data = await t.runAsync(() async {
        final image = await picture.toImage(64, 60);
        final bytes = await image.toByteData();
        image.dispose();
        return bytes!;
      });
      picture.dispose();
      final i = (30 * 64 + (right ? 44 : 20)) * 4;
      for (var x = 0; x < 30; x++) {
        final pixel = (30 * 64 + (right ? 63 - x : x)) * 4;
        expect(data!.getUint32(pixel), data.getUint32(i));
        expect(data.getUint8(pixel + 3), 255);
      }
      return Color.fromARGB(data!.getUint8(i + 3), data.getUint8(i),
          data.getUint8(i + 1), data.getUint8(i + 2));
    }

    for (final right in [false, true]) {
      await t.drag(window, Offset(right ? 820 : -820, 0));
      await t.pumpAndSettle();
      final rect = t.getRect(window);
      expect(rect.size, const Size(64, 60));
      final ratio = t.view.devicePixelRatio;
      expect(reserved, Rect.fromPoints(rect.topLeft * ratio, rect.bottomRight * ratio));
      final captures = doc.captures;
      palette.value = [0xfff01010];
      await t.pumpAndSettle();
      final red = await sample(right);
      expect(red.r, greaterThan(red.b));
      palette.value = [0xff1010f0];
      changes.value++;
      await t.pump();
      await t.pump(const Duration(milliseconds: 150));
      final mid = await sample(right);
      await t.pumpAndSettle();
      final blue = await sample(right);
      expect(blue.b, greaterThan(blue.r));
      expect(mid.b, inExclusiveRange(red.b, blue.b));
      expect(doc.captures, captures);
      expect(t.binding.hasScheduledFrame, isFalse);
      await t.tap(window);
      await t.pumpAndSettle();
      expect(reserved, isNull);
    }
  });

  testWidgets('trash pulls the preview in but only release closes it', (t) async {
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    var removed = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: CanvasPreview(
      doc: Sketch(width: 128, height: 128), changes: changes, onRemove: () => removed++,
    ))));
    final window = find.byKey(const ValueKey('canvas-preview-window'));
    final art = find.byKey(const ValueKey('canvas-preview-artwork'));
    const target = Offset(400, 564);
    final drag = await t.startGesture(t.getCenter(window));
    await drag.moveTo(target);
    await t.pumpAndSettle();
    final circle = find.byKey(const ValueKey('canvas-preview-trash'));
    expect(t.getRect(art), t.getRect(circle));
    expect(t.getCenter(art), target);
    await t.pump(const Duration(seconds: 1));
    expect(removed, 0);
    await drag.moveTo(const Offset(290, 300));
    await t.pumpAndSettle();
    expect(t.getRect(art).width, closeTo(180, .1));
    await drag.up();
    expect(removed, 0);
    await t.pumpAndSettle();
    final cancelled = await t.startGesture(t.getCenter(window));
    await cancelled.moveTo(target);
    await t.pumpAndSettle();
    await cancelled.cancel();
    await t.pumpAndSettle();
    expect(removed, 0);
    await t.dragFrom(t.getCenter(window), target - t.getCenter(window));
    expect(removed, 1);
  });

  testWidgets('canvas preview updates on artwork changes', (tester) async {
    final doc = _CountingSketch();
    final changes = ValueNotifier(0);
    addTearDown(changes.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CanvasPreview(doc: doc, changes: changes, onRemove: () {}),
        ),
      ),
    );
    final bitmap = find.byType(RawImage);
    Future<ui.Image> waitForImage([ui.Image? previous]) async {
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)),
        );
        await tester.pump(const Duration(milliseconds: 16));
        if (bitmap.evaluate().isNotEmpty) {
          final image = tester.widget<RawImage>(bitmap).image!;
          if (image != previous) return image;
        }
      }
      throw StateError('Expected an updated canvas preview');
    }

    final first = await waitForImage();
    doc
      ..tool = DrawingTool.pen
      ..size = 4
      ..start(const Offset(8, 8), 1, 0, 0)
      ..finish();
    final previousCaptures = doc.captures;
    for (var i = 0; i < 10; i++) {
      changes.value++;
    }
    expect(doc.captures, previousCaptures);
    await tester.pump(const Duration(milliseconds: 8));
    expect(doc.captures, previousCaptures + 1);
    final updated = await waitForImage(first);
    final bytes = await tester.runAsync(
      () => updated.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
    );
    expect(bytes!.getUint8((8 * 16 + 8) * 4), lessThan(220));
  });

  testWidgets('hiding controls leaves ink input active and Back shows them', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(736, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final directory = Directory.systemTemp.createTempSync('tipstroke-hide');
    addTearDown(() => directory.deleteSync(recursive: true));
    await tester.pumpWidget(
      MaterialApp(
        home: DrawingPage(
          sketchFile: File('${directory.path}/sketch'),
          brushDirectory: directory,
        ),
      ),
    );
    final surface = find.byKey(const ValueKey('drawing-surface'));
    for (var i = 0; i < 80 && surface.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await tester.pump();
    }
    final toolbar = find.byTooltip('Canvas actions');
    final handle = find.byTooltip('Show drawing controls');
    final visibleSize = tester.getSize(surface);
    Future<void> hide() async {
      await tester.tap(toolbar);
      await tester.pumpAndSettle();
      final item = find.text('Hide controls');
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await hide();
    expect(toolbar, findsNothing);
    expect(handle, findsOneWidget);
    expect(visibleSize, const Size(736, 360));
    expect(tester.getSize(surface), visibleSize);
    await tester.tapAt(tester.getCenter(surface));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(toolbar, findsOneWidget);
    expect(handle, findsNothing);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) => widget is IconButton && widget.tooltip == 'Undo',
            ),
          )
          .onPressed,
      isNotNull,
    );
    await hide();
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(toolbar, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
