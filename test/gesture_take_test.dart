import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/motion_export.dart';
import 'package:ink_lab/sketch.dart';
import 'package:image/image.dart' as img;

import 'support/canvas_snapshot.dart';

Sketch selected() {
  final doc = Sketch(width: 128, height: 128)..setFps(12);
  doc.addImportedTiles(0, {
    0: Uint32List(Sketch.tilePixels)
      ..[64 * 128 + 60] = 0xffdd1122
      ..[0] = 0xff225511,
  });
  doc.selection = const Rect.fromLTWH(50, 54, 20, 20);
  expect(doc.captureMotionSelection(), isTrue);
  return doc;
}

void main() {
  for (final (duration, steps) in [
    (50000, 2),
    (2000000, 240),
    (60000000, 7200),
  ]) {
    test('resample $steps contacts across $duration us and reopen', () async {
      final doc = selected();
      final before = doc.undoCount;
      final take = doc.beginTake()!;
      for (var i = 0; i <= steps; i++) {
        take.contact(
          1,
          Offset(60 + 40 * i / steps, 64),
          100 + duration * i ~/ steps,
          start: i == 0,
          end: i == steps,
        );
      }
      take.recording = false;
      take.seek(duration ~/ 2);
      expect(take.pose!.offset.dx, closeTo(20, .001));
      expect(doc.frameCount, 1);
      expect(doc.undoCount, before);
      expect(doc.guides.takes, isEmpty);
      expect(await take.apply(5, 20), isTrue);
      doc.guides.reset();
      expect(doc.undoCount, before + 1);
      expect(doc.totalTicks, 5);
      expect(doc.fps, 20);
      final copy = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(copy.frameCount, 5);
      expect(copy.fps, 20);
      for (var i = 0; i < 5; i++) {
        copy.selectFrame(i);
        expect(copy.layerPixel(1, 60 + 10 * i, 64), 0xffdd1122);
        expect(copy.layerPixel(0, 0, 0), 0xff225511);
        expect(copy.layerPixel(0, 60, 64), 0);
      }
      if (steps == 2) {
        final gif = img.decodeGif(
          await encodeClip(timelineSource(doc), ClipFormat.gif, 0),
        )!;
        expect(gif.numFrames, 5);
        expect(gif.frames.first.frameDuration, 50);
      }
      doc.undo();
      expect(doc.fps, 12);
      expect(doc.frameCount, 1);
      expect(doc.layerPixel(0, 60, 64), 0xffdd1122);
      expect(doc.selection, isNotNull);
      doc.redo();
      expect(doc.fps, 20);
      expect(doc.frameCount, 5);
    });
  }

  test('stretch about feet then rotate, preserving a pause and the rest of the hold', () async {
    final doc = selected()..setExposure(12);
    final take = doc.beginTake()!..mode = GestureMode.stretch;
    take.contact(1, const Offset(60, 54), 0, start: true);
    take.contact(1, const Offset(60, 34), 100000, end: true);
    take.mode = GestureMode.rotate;
    take.contact(2, const Offset(80, 54), 300000, start: true);
    take.contact(2, const Offset(60, 74), 400000, end: true);
    take.recording = false;
    expect(take.at(200000).scaleY, 2);
    expect(take.at(200000).forward(const Offset(60, 74)), const Offset(60, 74));
    expect(take.at(400000).degrees, closeTo(90, .001));
    expect(await take.apply(241, 12), isFalse);
    expect(await take.apply(5, 12), isTrue);
    doc.guides.reset();
    expect(doc.frameCount, 6);
    expect(doc.frameExposure(5), 7);
    doc.selectFrame(4);
    expect(doc.layerPixel(1, 59, 54), 0xffdd1122);
    doc.selectFrame(5);
    expect(doc.layerPixel(0, 60, 64), 0xffdd1122);
  });

  test('retaking and changing frames cannot commit stale motion', () async {
    final doc = selected();
    final count = doc.undoCount;
    final first = doc.beginTake()!;
    first.contact(1, const Offset(60, 64), 0, start: true);
    first.contact(1, const Offset(70, 64), 0, end: true);
    first.recording = false;
    expect(first.at(0).offset, Offset.zero);
    expect(first.at(first.duration).offset, const Offset(10, 0));
    final next = doc.beginTake()!;
    expect(await first.apply(2, 12), isFalse);
    expect(doc.undoCount, count);
    next.contact(2, const Offset(60, 64), 0, start: true);
    next.contact(2, const Offset(80, 64), 1000, end: true);
    next.recording = false;
    doc.addFrame();
    expect(await next.apply(2, 12), isFalse);
    doc.guides.reset();
    expect(doc.frameCount, 2);
    expect(doc.layerCount, 1);
  });

  testWidgets('record stroke reveal on paper, play, pause, cancel and apply', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256)..setFps(24));
    final doc = view.paper.widget.doc as Sketch;
    final before = doc.undoCount;
    await t.tap(find.byTooltip('Expand timeline'));
    await t.pumpAndSettle();
    for (final cancel in [true, false]) {
      await t.tap(find.byTooltip('Frame actions'));
      await t.pumpAndSettle();
      final item = find.text('Record stroke reveal');
      await t.ensureVisible(item);
      await t.pumpAndSettle();
      await t.tap(item);
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      await t.pump();
      expect(find.text('Draw one stroke'), findsOneWidget);
      final stroke = await t.startGesture(view.screen(40, 64));
      for (var i = 1; i <= 12; i++) {
        await t.pump(const Duration(milliseconds: 40));
        await stroke.moveTo(view.screen(40 + i * 6, 64));
      }
      await stroke.up();
      final sample = view.screen(64, 64);
      final drawn = await view.pixels();
      expect(drawn(sample.dx.round(), sample.dy.round()), isNot(0xffffffff));
      expect(doc.layerPixel(0, 64, 64), 0);
      await t.tap(find.text('Stop'));
      await t.pumpAndSettle();
      expect(doc.frameCount, 1);
      expect(doc.undoCount, before);
      expect(doc.layerPixel(0, 64, 64), 0);
      await t.tap(find.byTooltip('Play motion'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 150));
      await t.tap(find.byTooltip('Pause motion'));
      await t.pumpAndSettle();
      if (cancel) {
        await t.tap(find.byTooltip('Cancel recording'));
        await t.pumpAndSettle();
        expect(doc.guides.gesture, isNull);
        final restored = await view.pixels();
        expect(restored(sample.dx.round(), sample.dy.round()), 0xffffffff);
        expect(doc.undoCount, before);
        expect(doc.frameCount, 1);
      } else {
        await t.tap(find.text('Apply'));
        await t.pumpAndSettle();
        expect(doc.frameCount, 12);
        expect(doc.layerPixel(1, 100, 64), 0);
        doc.selectFrame(11);
        expect(doc.layerPixel(1, 100, 64), isNot(0));
        doc.undo();
        expect(doc.frameCount, 1);
        expect(doc.layerCount, 1);
      }
    }
    await view.close();
  });
}
