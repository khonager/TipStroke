import 'dart:io';
import 'package:ink_lab/brush_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';
import 'bubble_tip_test.dart' show canvas;

List<int> pixels(Sketch doc) => [
  for (var y = 0; y < doc.height; y++)
    for (var x = 0; x < doc.width; x++) doc.read(x, y),
];

Sketch painted({bool tap = false, double width = 54, double ink = 11}) {
  final doc = canvas(TipStyle.soap)..retainLastStroke = true;
  final soap = doc.libraryBrush;
  doc
    ..libraryBrush = null
    ..color = 0xff72203e
    ..size = ink;
  doc.start(const Offset(20, 88), 1, 0, 0);
  doc.extend(const Offset(224, 88), 1, 0, 0);
  doc.finish();
  doc
    ..libraryBrush = soap
    ..color = 0xff3999ef
    ..size = width;
  doc.start(const Offset(124, 72), .7, .1, .2);
  if (!tap) {
    doc.extend(const Offset(160, 84), .9, .4, .7);
    doc.strokeSpeed = 2;
    doc.extend(const Offset(110, 110), .5, .1, .9);
    doc.extend(const Offset(145, 137), 1, .2, .3);
  }
  expect(doc.finish(), isTrue);
  return doc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('live size changes preserve scale, replay, and a single undo', () async {
    final doc = Sketch(width: 256, height: 128)
      ..tool = DrawingTool.pen
      ..retainLastStroke = true
      ..size = 8;
    doc.tips.useScreenSize = true;
    doc.start(const Offset(16, 64), 1, 0, 0, canvasScale: 2);
    doc.extend(const Offset(90, 64), 1, 0, 0);
    doc.changeTipSize(64);
    doc.extend(const Offset(225, 64), 1, 0, 0);
    doc.finish();
    expect(doc.read(36, 74), 0);
    expect(doc.read(170, 74), isNot(0));
    expect(doc.read(170, 84), 0);
    final original = pixels(doc);
    final edit = doc.editLastStroke()!;
    expect(await edit.preview(), isTrue);
    expect(pixels(doc), original);
    edit.cancel();
    doc.undo();
    expect(pixels(doc), everyElement(0));
  });
  test(
    'visible factory brush gestures replay exactly at screen-relative size',
    () async {
      final path = Directory.systemTemp.createTempSync('edit-presets');
      addTearDown(() => path.deleteSync(recursive: true));
      final prefs = await BrushPreferences.load(path);
      for (final brush in prefs.brushesIn(null)) {
        if (prefs.pixelTool(brush) != null) continue;
        final doc = Sketch(width: 192, height: 128)
          ..retainLastStroke = true
          ..tool = DrawingTool.pen
          ..libraryBrush = brush
          ..size = brush.size;
        doc.tips.useScreenSize = true;
        doc.start(const Offset(40, 64), .25, 0, .4, canvasScale: 1.75);
        doc.extend(const Offset(150, 64), 1, .9, .4);
        expect(doc.finish(), isTrue, reason: brush.id);
        final original = pixels(doc);
        final edit = doc.editLastStroke()!;
        expect(await edit.preview(), isTrue, reason: brush.id);
        expect(pixels(doc), original, reason: brush.id);
        edit.cancel();
      }
    },
  );
  for (final tap in [true, false]) {
    test('replay over paint after changing live settings, tap=$tap', () async {
      final doc = painted(tap: tap);
      final original = pixels(doc);
      doc.libraryBrush!.opacity = .15;
      doc
        ..libraryBrush = null
        ..color = 0xff223344
        ..size = 17
        ..tool = DrawingTool.pencil;
      final edit = doc.editLastStroke()!;
      expect(await edit.preview(), isTrue);
      expect(pixels(doc), original);
      edit.light = 3.14;
      expect(await edit.preview(), isTrue);
      expect(pixels(doc), isNot(original));
      final saved = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(pixels(saved), original);
      edit.cancel();
      expect(pixels(doc), original);
      expect(doc.size, 17);
    });
  }
  test(
    'multiple previews and consecutive edits replay from original paint',
    () async {
      final doc = painted();
      final original = pixels(doc);
      final edit = doc.editLastStroke()!..width = 95;
      expect(await edit.preview(), isTrue);
      edit.width = 32;
      expect(await edit.preview(), isTrue);
      expect(edit.apply(), isTrue);
      final narrow = pixels(painted(width: 32));
      expect(pixels(doc), narrow);
      final again = doc.editLastStroke()!..width = 54;
      expect(await again.preview(), isTrue);
      expect(again.apply(), isTrue);
      expect(pixels(doc), original);
      doc.undo();
      expect(pixels(doc), narrow);
      expect(doc.canEditLastStroke, isFalse);
      doc.undo();
      expect(pixels(doc), original);
      doc.redo();
      expect(pixels(doc), narrow);
    },
  );
  test(
    'new input supersedes a stale edit and captures the next pen stroke',
    () async {
      final doc = painted();
      final stale = doc.editLastStroke()!;
      doc
        ..libraryBrush = null
        ..size = 30;
      doc.start(const Offset(50, 45), 1, 0, 0);
      doc.finish();
      expect(await stale.preview(), isFalse);
      final edit = doc.editLastStroke()!
        ..color = 0xffff0000
        ..opacity = .5;
      expect(edit.canRelight, isFalse);
      expect(await edit.preview(), isTrue);
      expect(edit.apply(), isTrue);
      expect(doc.read(50, 45) & 0xffffff, 0xff0000);
      expect(doc.read(50, 45) >>> 24, closeTo(128, 1));
    },
  );

  test('packed samples retain precision across block boundaries', () async {
    final doc = canvas(TipStyle.soap)..retainLastStroke = true;
    doc.start(const Offset(15.333, 45.1), .6, .4, .7);
    for (var i = 1; i < 110; i++) {
      doc.strokeSpeed = i * 23.51;
      doc.extend(
        Offset(15.333 + i * 1.71, 45.1 + i % 19),
        .35 + i / 200,
        .031 * i,
        .23,
      );
    }
    expect(doc.finish(), isTrue);
    final original = pixels(doc);
    final edit = doc.editLastStroke()!;
    expect(await edit.preview(), isTrue);
    expect(pixels(doc), original);
    edit.cancel();
  });

  test('a cancelled preview cannot publish again after dismissal', () async {
    final doc = painted();
    final original = pixels(doc);
    final edit = doc.editLastStroke()!..width = 95;
    final pending = edit.preview();
    edit.cancel();
    await pending;
    expect(await edit.preview(), isFalse);
    expect(edit.apply(), isFalse);
    expect(pixels(doc), original);
    expect(doc.canEditLastStroke, isTrue);
    doc.reportMemoryPressure();
    expect(doc.canEditLastStroke, isFalse);
  });

  test(
    'oversized input still paints and undoes without keeping a partial path',
    () {
      final doc = Sketch(width: 32, height: 32)
        ..retainLastStroke = true
        ..tool = DrawingTool.pen
        ..size = 2;
      doc.start(const Offset(10, 10), 1, 0, 0);
      for (var i = 0; i < 8192; i++) {
        doc.extend(Offset(i.isEven ? 11 : 10, 10), 1, 0, 0);
      }
      expect(doc.finish(), isTrue);
      expect(doc.read(10, 10), isNot(0));
      expect(doc.canEditLastStroke, isFalse);
      doc.undo();
      expect(doc.read(10, 10), 0);
    },
  );

  test(
    'edit under translucent strokes, rebase later edits and undo both',
    () async {
      final doc = painted();
      final original = pixels(doc);
      expect(doc.editableStrokeCount, 2);
      final edit = doc.editLastStroke()!;
      expect(edit.select(0), isTrue);
      expect(await edit.preview(hide: true), isTrue);
      expect(doc.read(30, 88), 0);
      expect(edit.apply(), isFalse);
      edit.restore();
      expect(pixels(doc), original);
      edit.width = 82;
      expect(await edit.preview(), isTrue);
      expect(pixels(doc), pixels(painted(ink: 82)));
      expect(
        pixels(Sketch()..restoreFromDisk(doc.snapshotForDisk())),
        original,
      );
      expect(edit.apply(), isTrue);
      final later = doc.editLastStroke()!..width = 30;
      expect(await later.preview(), isTrue);
      expect(later.apply(), isTrue);
      expect(pixels(doc), pixels(painted(ink: 82, width: 30)));
      doc.undo();
      expect(pixels(doc), pixels(painted(ink: 82)));
      doc.undo();
      expect(pixels(doc), original);
      doc.redo();
      expect(pixels(doc), pixels(painted(ink: 82)));
    },
  );

  test(
    'session evicts old strokes without changing paint or saving gestures',
    () async {
      final doc = Sketch(width: 64, height: 64)
        ..retainLastStroke = true
        ..tool = DrawingTool.pen
        ..size = 6;
      for (var i = 0; i < 150; i++) {
        doc.color = 0xff112200 + i;
        doc.start(Offset(10.0 + i % 40, 20), 1, 0, 0);
        doc.finish();
      }
      expect(doc.editableStrokeCount, inInclusiveRange(2, 64));
      final saved = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(saved.canEditLastStroke, isFalse);
      final edit = doc.editLastStroke()!;
      expect(edit.select(0), isTrue);
      expect(await edit.preview(), isTrue);
      expect(pixels(doc), pixels(saved));
      doc.clearStrokeSession();
      expect(doc.canEditLastStroke, isFalse);
      expect(pixels(doc), pixels(saved));
    },
  );
}
