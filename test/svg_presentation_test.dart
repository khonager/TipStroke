import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

// Capture exactly the frame on screen. Waiting for texture decode here would
// mask the single frame that used to revert to the old path on placement.
// A selection tints its contents by 25/255. Identify the actual sample
// independently of the marquee, then assert the exact layer pixels below.
int pigment(int rgba) {
  for (final color in [0xda4150ff, 0x6843ccff, 0xffffffff]) {
    if ([24, 16, 8, 0].every(
      (shift) =>
          (((rgba >> shift) & 255) - ((color >> shift) & 255)).abs() <= 25,
    ))
      return color;
  }
  return rgba;
}

Future<List<int>> sampleFrame(CanvasSnapshot v, List<Offset> points) async {
  final surface =
      v.boundaryKey.currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
  return (await v.tester.runAsync(() async {
    final image = await surface.toImage();
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    final w = image.width;
    image.dispose();
    return [
      for (final p in points)
        pigment(bytes!.getUint32(4 * (p.dy.floor() * w + p.dx.floor()))),
    ];
  }))!;
}

void main() {
  for (final direct in [false, true]) {
    testWidgets(
      'rotated SVG ${direct ? 'placement' : 'transform'} stays in place through async tile publication',
      (t) async {
        final v = CanvasSnapshot(t);
        final seed = Sketch(width: 256, height: 256)
          ..tool = DrawingTool.pen
          ..size = 18
          ..color = 0xff6843cc
          ..nib = InkNib.direct;
        seed.start(const Offset(83, 110), 1, 0, 0);
        seed.finish();
        expect(
          await t.runAsync(
            () => seed.importSvg(
              '<svg viewBox="0 0 256 256"><rect x="66" y="92" width="42" height="39" fill="#da4150"/></svg>',
            ),
          ),
          isTrue,
        );
        await v.open(seed);
        v.paper.syncImagesSupported = false;
        v.paper.rotation = .29;
        v.paper.zoom = 1.16;
        await t.binding.setSurfaceSize(const Size(940, 744));
        await t.pumpAndSettle();
        final d = v.paper.widget.doc as Sketch;
        final undo = d.undoCount;
        const kind = ui.PointerDeviceKind.stylus;
        await t.tap(find.byKey(const ValueKey('dock-select')));
        await t.pumpAndSettle();
        final s = await t.startGesture(v.screen(55, 81), kind: kind);
        await s.moveTo(v.screen(118, 141));
        await s.up();
        await t.pumpAndSettle();
        if (!direct) {
          await t.tap(find.byTooltip('Transform selected paths'));
          await t.pumpAndSettle();
          await v.waitForSelectionPreview();
        }
        final old = v.screen(83, 110), target = v.screen(160, 138);
        final points = [old, target];
        await v.cycle();
        await v.cycle();
        final before = await sampleFrame(v, points);
        expect(before.first, 0xda4150ff);
        expect(before.last, isNot(0xda4150ff));
        Future<TestGesture> drag() async {
          final contact = await t.startGesture(old, kind: kind);
          await t.pump();
          expect(await sampleFrame(v, points), before);
          await contact.moveTo(target);
          await t.pump();
          if (direct) await v.waitForSelectionPreview();
          expect(await sampleFrame(v, points), [0x6843ccff, 0xda4150ff]);
          return contact;
        }

        if (direct) {
          await (await drag()).cancel();
          await t.pump();
          expect(await sampleFrame(v, points), before);
          expect(d.undoCount, undo);
        }
        await (await drag()).up();
        await t.pump();
        const moved = [0x6843ccff, 0xda4150ff];
        expect(await sampleFrame(v, points), moved);
        await t.tap(
          find.byTooltip(direct ? 'Place selection' : 'Apply transform'),
        );
        for (var i = 0; i < 15; i++) {
          await t.pump(const Duration(milliseconds: 12));
          expect(
            await sampleFrame(v, points),
            moved,
            reason: 'handoff frame $i',
          );
        }
        expect(d.undoCount, undo + 1);
        expect(d.layerPixel(1, 83, 110), 0);
        expect(d.layerPixel(1, 160, 138), 0xffda4150);
        for (final operation in ['Undo', 'Redo']) {
          await t.tap(find.byTooltip(operation));
          var changed = false;
          for (var i = 0; i < 10; i++) {
            await t.pump(const Duration(milliseconds: 12));
            final frame = await sampleFrame(v, points);
            final expected = operation == 'Undo' ? before : moved;
            if (frame.first == expected.first) changed = true;
            if (changed)
              expect(
                frame.first,
                expected.first,
                reason: '$operation frame $i',
              );
          }
          expect(changed, isTrue);
          expect(
            await sampleFrame(v, points),
            operation == 'Undo' ? before : moved,
          );
        }
        await v.close();
      },
    );
  }
  testWidgets(
    'a released SVG point keeps its new handle until projection finishes',
    (t) async {
      final v = CanvasSnapshot(t);
      final seed = Sketch(width: 256, height: 256);
      expect(
        await t.runAsync(
          () => seed.importSvg(
            '<svg viewBox="0 0 256 256"><rect x="86" y="92" width="62" height="67" fill="#2465a4"/></svg>',
          ),
        ),
        isTrue,
      );
      await v.open(seed);
      await t.binding.setSurfaceSize(const Size(960, 784));
      await t.pumpAndSettle();
      final doc = v.paper.widget.doc as Sketch;
      final count = doc.undoCount;
      await t.tap(find.byKey(const ValueKey('dock-select')));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Edit path points'));
      await t.pumpAndSettle();
      const kind = ui.PointerDeviceKind.mouse;
      await t.tapAt(v.screen(112, 122), kind: kind);
      await t.pumpAndSettle();
      final points = [v.screen(86, 92), v.screen(52, 73)];
      final before = await sampleFrame(v, points);
      expect(before.first, 0xed6a5aff);
      expect(before.last, 0xffffffff);
      final pen = await t.startGesture(points.first, kind: kind);
      await pen.moveTo(points.last);
      await t.pump();
      expect((await sampleFrame(v, points)).last, before.first);
      await pen.up();
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 12));
        final frame = await sampleFrame(v, points);
        expect(
          frame.first,
          isNot(before.first),
          reason: 'point origin frame $i',
        );
        expect(frame.last, before.first, reason: 'point destination frame $i');
      }
      expect(doc.undoCount, count + 1);
      expect(
        (doc.vectorSource(1)!.mark(0).points.first - const Offset(52, 73))
            .distance,
        lessThan(.01),
      );
      await v.close();
    },
  );
}
