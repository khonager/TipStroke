import 'dart:ui';
import 'dart:io';

import 'package:ink_lab/sketch_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/fill_feedback.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  testWidgets('a small fill carries the drop into a region-sized reveal', (
    t,
  ) async {
    final doc = Sketch(width: 256, height: 256)
      ..selection = const Rect.fromLTWH(20, 20, 40, 40)
      ..color = 0xff5566aa;
    final feedback = FillFeedback(const TestVSync());
    addTearDown(feedback.dispose);
    feedback.begin(
      doc,
      const Offset(40, 40),
      doc.color,
      {},
      {},
      deferBackdrop: true,
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 120));
    final recorder = PictureRecorder();
    feedback.drawPreparation(Canvas(recorder), 2);
    recorder.endRecording().dispose();
    final fill = doc.beginEditableFill(40, 40)!;
    final changed = await t.runAsync(
      () => fill.finish(
        beforeCommit: () => feedback.captureBackdrop(doc, {}, {}),
      ),
    );
    expect(changed, isTrue);
    expect(fill.revealRadius, inInclusiveRange(28, 34));
    feedback.finish(doc, true, 500, reach: fill.revealRadius);
    expect(feedback.revealedCircle!.width, closeTo(12, .01));
    await t.pump();
    await t.pump(const Duration(milliseconds: 16));
    expect(feedback.revealedCircle!.width, inInclusiveRange(12.01, 12.6));
    await t.pump(const Duration(milliseconds: 234));
    expect(
      feedback.revealedCircle!.width,
      closeTo(6 + fill.revealRadius!, .01),
    );
    await t.pump(const Duration(milliseconds: 251));
    expect(feedback.revealedCircle, isNull);
  });
  test(
    'batched runs and pixel checks agree at gaps and partial tile edges',
    () async {
      for (final gap in [0, 1, 2, 4]) {
        Sketch fixture(bool slow) {
          final doc = Sketch(width: 385, height: 171)
            ..tool = DrawingTool.pen
            ..nib = InkNib.direct
            ..size = 6
            ..color = 0xff101010;
          doc.start(const Offset(128, 0), 1, 0, 0);
          doc.extend(const Offset(168, 171), 1, 0, 0);
          doc.finish();
          if (slow) doc.selection = const Rect.fromLTWH(0, 0, 385, 171);
          doc.color = 0xff336677;
          return doc;
        }

        final a = fixture(false), b = fixture(true);
        for (final doc in [a, b]) {
          expect(
            await doc.beginEditableFill(381, 159, gap: gap)!.finish(),
            isTrue,
          );
        }
        expect(a.read(0, 0), 0);
        expect(a.read(384, 170), a.color);
        for (var y = 0; y < 171; y++) {
          for (var x = 0; x < 385; x++) {
            if (a.read(x, y) != b.read(x, y))
              fail('mismatch at $x,$y gap $gap');
          }
        }
      }
    },
  );

  test(
    '8K blank fill shares one paint tile and detaches only the edited tile',
    () async {
      final s = Sketch(width: 8192, height: 8192)..color = 0x804587cd;
      expect(await s.fillAt(8191, 8191), isTrue);
      expect(s.tiles.toSet(), hasLength(1));
      expect(s.read(8191, 8191), 0x804587cd);
      s
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 4
        ..color = 0xff000000;
      s.start(const Offset(20, 20), 1, 0, 0);
      s.finish();
      expect(s.read(20, 20), 0xff000000);
      expect(s.read(148, 20), 0x804587cd);
      expect(s.tiles.toSet(), hasLength(2));
      s.undo();
      expect(s.read(20, 20), 0x804587cd);
      s.undo();
      expect(s.allocatedTileCount, 0);
      s.redo();
      expect(s.read(8191, 8191), 0x804587cd);
      final folder = Directory.systemTemp.createTempSync('shared-solid-fill');
      addTearDown(() => folder.deleteSync(recursive: true));
      final file = File('${folder.path}/artwork');
      await SketchStore(file).save(s);
      final reopened = Sketch();
      await SketchStore(file).open(reopened);
      expect(reopened.tiles.toSet(), hasLength(1));
      expect(reopened.read(8191, 8191), 0x804587cd);
      reopened.color = 0xff795599;
      expect(await reopened.fillAt(512, 600, gap: 3), isTrue);
      expect(reopened.tiles.toSet(), hasLength(1));
      expect(reopened.read(8191, 8191), reopened.color);
      reopened.undo();
      expect(reopened.read(8191, 8191), 0x804587cd);
      reopened.redo();
      expect(reopened.read(0, 0), 0xff795599);
      final partial = Sketch(width: 257, height: 255)..color = 0xff335577;
      await partial.fillAt(0, 0);
      partial.color = 0x80789abc;
      await partial.fillAt(256, 254);
      expect(partial.tiles.toSet(), hasLength(4));
      final image = partial.snapshotForDisk();
      final last = image.layers.single.tiles.values.last;
      expect(partial.read(256, 254), partial.color);
      expect(last[1], 0);
      expect(last[127 * Sketch.tileSize], 0);
    },
  );
  test(
    'a recolor preserves a single changed pixel in a repeated tile shape',
    () async {
      final s = Sketch(width: 512, height: 128)..color = 0xff112233;
      await s.fillAt(0, 0);
      s
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 4
        ..color = 0xff000000;
      s.start(const Offset(300, 20), 1, 0, 0);
      s.finish();
      s.color = 0xff778899;
      await s.fillAt(0, 0);
      expect(s.read(300, 20), 0xff000000);
      expect(s.read(511, 127), s.color);
    },
  );

  test(
    'an alpha-locked fill prepares without touching paint, preserves alpha and can cancel',
    () async {
      final doc = Sketch(width: 1024, height: 128)..color = 0x80556070;
      await doc.fillAt(0, 0);
      doc.setAlphaLocked(0, true);
      final old = doc.read(20, 20);
      final undo = doc.undoCount;
      doc.color = 0xd0204060;
      final preview = doc.prepareFill(20, 20, doc.color)!;
      await preview.warm();
      expect(doc.read(20, 20), old);
      expect(doc.undoCount, undo);
      preview.cancel();
      expect(preview.commit(), isFalse);
      final editable = doc.beginEditableFill(20, 20)!;
      expect(await editable.finish(), isTrue);
      expect(doc.read(20, 20), 0x80204060);
      expect(doc.undoCount, undo + 1);
      doc.undo();
      expect(doc.read(20, 20), old);
      final stale = doc.prepareFill(20, 20, doc.color)!;
      final abandoned = doc.beginEditableFill(20, 20)!;
      doc.setAlphaLocked(0, false);
      expect(await abandoned.finish(), isFalse);
      expect(stale.matches(doc, doc.color, 0), isFalse);
    },
  );

  test(
    'ColorDrop explains a reference, hidden or locked target and keeps its pixels',
    () async {
      final doc = Sketch(width: 16, height: 16);
      doc.addLayer();
      doc.setReferenceLayer(0, true);
      final before = doc.undoCount;
      expect(doc.colorDropUnavailableReason, contains('Reference strokes'));
      expect(await doc.fillAt(0, 0), isFalse);
      expect(doc.read(0, 0), 0);
      expect(doc.undoCount, before);
      doc.setReferenceLayer(0, false);
      doc.setLayerOpacity(1, 0);
      expect(doc.colorDropUnavailableReason, contains('visible'));
      expect(await doc.fillAt(0, 0), isFalse);
      doc.setLayerOpacity(1, 1);
      doc.setLayerLocked(1, true);
      expect(doc.colorDropUnavailableReason, contains('Unlock'));
      doc.setLayerLocked(1, false);
      expect(await doc.fillAt(0, 0), isTrue);
    },
  );

  test(
    'fill preparation shows partial coverage without editing the drawing',
    () async {
      // At 513 px wide each preview cell covers three document pixels per axis.
      final doc = Sketch(width: 513, height: 7)
        ..selection = const Rect.fromLTWH(0, 0, 513, 1);
      final fill = doc.prepareFill(0, 0, 0xffff0000)!;
      await fill.finishPreparation();
      final preview = fill.preparationMask();
      expect(preview.keys, [24]);
      expect(preview[24]!.contains(const Offset(512.5, .5)), isTrue);
      expect(preview[24]!.contains(const Offset(12.5, 3.5)), isFalse);
      expect(doc.read(0, 0), 0);
      expect(doc.undoCount, 0);
      fill.cancel();
      expect(fill.preparationMask(), isEmpty);
    },
  );

  test(
    'warm fill leaves artwork and history intact until one commit',
    () async {
      final s = Sketch(width: 1200, height: 28)..color = 0xff6480ff;
      final plan = s.prepareFill(3, 10, s.color)!;
      await plan.warm();
      expect(s.undoCount, 0);
      expect(s.read(3, 10), 0);
      expect(await s.fillAt(8, 10, prepared: plan), true);
      expect(s.read(1199, 27), s.color);
      expect(s.undoCount, 1);
      s.undo();
      expect(s.read(3, 10), 0);
      s.redo();
      expect(s.read(1199, 27), s.color);
    },
  );

  test('restarting across a nearby barrier uses the released region', () async {
    final s = Sketch(width: 64, height: 64);
    s.selection = const Rect.fromLTWH(32, 0, 1, 64);
    s.color = 0xff000001;
    await s.fillAt(32, 0);
    s.selection = null;
    s.color = 0xffff0000;
    final plan = s.prepareFill(31, 32, s.color)!;
    await plan.warm();
    final work = <PreparedFill>[];
    expect(await s.fillAt(33, 32, prepared: plan, onPreparing: work.add), true);
    expect(work, hasLength(2));
    expect(s.read(31, 32), 0);
    expect(s.read(32, 32), 0xff000001);
    expect(s.read(33, 32), s.color);
  });

  test(
    'a large speculative fill pauses and cancellation drops all edits',
    () async {
      final s = Sketch(width: 8192, height: 8192);
      final plan = s.prepareFill(2000, 2000, s.color, gap: 4)!;
      await plan.warm();
      expect(plan.complete, false);
      final committing = s.fillAt(2000, 2000, gap: 4, prepared: plan);
      plan.cancel();
      expect(await committing, false);
      expect(s.undoCount, 0);
      expect(s.read(2000, 2000), 0);
    },
  );

  test('new fill preparations never revalidate an older tile snapshot', () {
    final doc = Sketch(width: 8192, height: 8192);
    final color = doc.color;
    final first = doc.prepareFill(0, 0, color)!;
    final simultaneous = doc.prepareFill(127, 128, color)!;
    expect(first.matches(doc, color, 0), isTrue);
    expect(simultaneous.matches(doc, color, 0), isTrue);
    doc.start(const Offset(8170, 8170), 1, 0, 0);
    doc.finish();
    final newer = doc.prepareFill(0, 0, color)!;
    expect(newer.matches(doc, color, 0), isTrue);
    expect(first.matches(doc, color, 0), isFalse);
    expect(simultaneous.matches(doc, color, 0), isFalse);
    doc.undo();
    expect(newer.matches(doc, color, 0), isFalse);
    expect(first.matches(doc, color, 0), isFalse);
  });

  test('revision and selection changes invalidate cached regions', () async {
    final s = Sketch(width: 12, height: 12);
    final old = s.prepareFill(1, 1, s.color)!;
    await old.warm();
    s.selection = const Rect.fromLTWH(2, 2, 4, 4);
    expect(await s.fillAt(3, 3, prepared: old), true);
    expect(s.read(1, 1), 0);
    expect(s.read(3, 3), s.color);
    final other = s.prepareFill(3, 3, 0xff556688)!;
    await other.warm();
    s.undo();
    expect(other.matches(s, 0xff556688, 0), false);
  });

  test(
    'an editable fill retries on new paint and keeps the dropped color',
    () async {
      final doc = Sketch(width: 384, height: 384)..color = 0xff6480ff;
      final fill = doc.beginEditableFill(5, 5)!;
      final pending = fill.finish();
      doc
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..color = 0xff220000
        ..size = 14
        ..start(const Offset(160.5, 160.5), 1, 0, 0)
        ..extend(const Offset(200.5, 160.5), 1, 0, 0);
      expect(doc.finish(), isTrue);
      expect(await pending, isTrue);
      expect(doc.read(0, 0), 0xff6480ff);
      expect(doc.read(180, 160), 0xff220000);
      expect(doc.undoCount, 2);
      doc.undo();
      expect(doc.read(0, 0), 0);
      expect(doc.read(180, 160), 0xff220000);
    },
  );

  test('canceling an editable fill leaves a wet stroke alone', () async {
    final doc = Sketch(width: 384, height: 384)..color = 0xff6480ff;
    final fill = doc.beginEditableFill(5, 5)!;
    final pending = fill.finish();
    doc
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..color = 0xff220000
      ..start(const Offset(160.5, 160.5), 1, 0, 0);
    fill.cancel();
    expect(await pending, isFalse);
    expect(doc.finish(), isTrue);
    expect(doc.read(160, 160), 0xff220000);
    expect(doc.read(0, 0), 0);
    expect(doc.undoCount, 1);
  });

  testWidgets(
    'a committed fill reveals over time and undo invalidates the overlay',
    (tester) async {
      final s = Sketch(width: 20, height: 20);
      final feedback = FillFeedback(const TestVSync());
      addTearDown(feedback.dispose);
      feedback.begin(s, const Offset(10, 10), s.color, {}, {});
      expect(feedback.revealedCircle, isNull);
      await s.fillAt(10, 10);
      feedback.finish(s, true, 500);
      expect(s.read(0, 0), s.color);
      expect(feedback.affects(0, s.revisions.first), true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(feedback.revealedCircle!.width, closeTo(14.14, .2));
      s.undo();
      expect(feedback.affects(0, s.revisions.first), false);
      expect(s.read(0, 0), 0);
      await tester.pump(const Duration(milliseconds: 266));
      expect(feedback.revealedCircle, isNull);
    },
  );
}
