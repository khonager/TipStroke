import 'dart:io';
import 'dart:ui';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'package:ink_lab/photo_layer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void dot(Sketch s, int x, int color) {
  s.tool = DrawingTool.pen;
  s.color = color;
  s.start(Offset(x.toDouble(), 20), 1, 0, 0);
  s.finish();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('bulk deletion preserves paint, holds and selection in one undo', () {
    final doc = Sketch(width: 128, height: 128);
    for (var i = 0; i < 6; i++) {
      if (i > 0) doc.addFrame();
      doc.setExposure(i + 1);
      dot(doc, 20, 0xff880010 + i);
    }
    doc.selectFrame(3);
    final ids = List.generate(6, doc.frameId);
    final count = doc.undoCount;
    expect(doc.deleteFrames(ids.toSet()), isFalse);
    expect(doc.deleteFrames({ids[0], 'missing'}), isFalse);
    expect(doc.deleteFrames({ids[0], ids[2], ids[3], ids[5]}), isTrue);
    expect(doc.undoCount, count + 1);
    expect(doc.totalTicks, 7);
    expect(doc.selectedFrame, 1);
    expect(doc.read(20, 20), 0xff880014);
    doc.undo();
    expect(doc.selectedFrame, 3);
    expect(List.generate(6, doc.frameId), ids);
    expect(doc.totalTicks, 21);
    for (var i = 0; i < 6; i++) {
      doc.selectFrame(i);
      expect(doc.read(20, 20), 0xff880010 + i);
    }
    doc.redo();
    expect(doc.frameCount, 2);
    expect(doc.selectedFrame, 1);
    expect(doc.frameId(0), ids[1]);
    expect(doc.frameId(1), ids[4]);
  });

  test('stroke reveal keeps in-contact diameter changes', () {
    final doc = Sketch(width: 256, height: 128)
      ..tool = DrawingTool.pen
      ..size = 4;
    doc.addFrame();
    doc.selectFrame(0);
    doc.armStrokeReveal(1, RecordingTiming.fitRange);
    doc.start(const Offset(20,64), 1, 0, 0);
    doc.extend(const Offset(90,64), 1, 0, 0);
    doc.changeTipSize(40);
    doc.extend(const Offset(210,64), 1, 0, 0);
    expect(doc.finish(), isTrue);
    doc.selectFrame(1);
    expect(doc.read(40,74), 0);
    expect(doc.read(180,74), doc.color);
  });
  test('deleting a large solid cel preserves the preceding undo history', () async {
    final doc = Sketch(width: 8192, height: 8192);
    doc.addFrame();
    doc.color = 0xffff0080;
    expect(await doc.fillAt(0, 0), isTrue);
    final prior = doc.undoCount;
    expect(doc.deleteFrame(), isTrue);
    expect(doc.undoCount, prior + 1);
    doc.undo();
    expect(doc.read(8191, 8191), doc.color);
    doc.undo();
    expect(doc.read(8191, 8191), 0);
    doc.redo();
    doc.redo();
    expect(doc.frameCount, 1);
    expect(doc.read(8191, 8191), 0);
  });

  test('onion skins use the neighboring cel’s hidden and nested clipping masks', () {
    final doc = Sketch(width: 32, height: 32);
    void paint(int layer, List<int> pixels) {
      final tile = Uint32List(Sketch.tilePixels)..setAll(0, pixels);
      doc.addImportedTiles(layer, {0: tile});
    }
    paint(0, [0xffffffff, 0x80ffffff, 0]);
    doc.setLayerVisible(0, false);
    doc.addLayer();
    paint(1, [0xffffffff, 0x80ffffff, 0xffffffff]);
    doc.setLayerClip(1, 0);
    doc.setLayerVisible(1, false);
    doc.addLayer();
    paint(2, List.filled(3, 0xffffffff));
    doc.setLayerClip(2, 1);
    doc.addFrame();
    paint(0, [0, 0, 0xffffffff]);
    doc.setOnionSettings(1, 0, 1);
    doc.setOnionPreview(true);
    final ghost = doc.compositeTile(0, showOnions: true)!;
    expect([for (var i = 0; i < 3; i++) ghost[i] >>> 24], [255, 64, 0]);
  });

  test('a recorded reveal keeps the alpha of each protected cel', () {
    final doc = Sketch(width: 48, height: 48)
      ..tool = DrawingTool.pen
      ..color = 0xffff0000
      ..nib = InkNib.direct
      ..size = 8;
    void pixel(int x, int paint) => doc.addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)..[20 * Sketch.tileSize + x] = paint,
    });
    pixel(10, 0x800000ff);
    doc.addFrame();
    pixel(25, 0xff0000ff);
    doc.selectFrame(0);
    doc.setAlphaLocked(0, true);
    final points = [
      for (final x in [10, 35])
        (point: Offset(x.toDouble(), 20), pressure: 1.0, tilt: 0.0, direction: 0.0,
         micros: x * 1000, speed: 0.0),
    ];
    expect(doc.recordStrokeReveal(points, 0, 1, RecordingTiming.fitRange), isTrue);
    expect(doc.read(10, 20), 0x80ff0000);
    expect(doc.read(15, 20), 0);
    doc.selectFrame(1);
    expect(doc.read(25, 20), 0xffff0000);
    expect(doc.read(10, 20), 0);
    doc.undo();
    expect(doc.read(10, 20), 0x800000ff);
  });

  test('playback follows exposure edits, reorder, delete and history', () {
    final doc = Sketch();
    void check(List<int> holds) {
      final expected = [
        for (var i = 0; i < holds.length; i++) ...List.filled(holds[i], i),
      ];
      expect(doc.totalTicks, expected.length);
      for (var i = 0; i < holds.length; i++) {
        expect(doc.tickAtFrame(i), expected.indexOf(i));
      }
      expect([for (var t = 0; t < expected.length; t++) doc.frameAtPlaybackTick(t)], expected);
    }

    check([1]);
    doc.setExposure(3);
    check([3]);
    doc.addFrame();
    check([3, 1]);
    doc.moveFrame(1, 0);
    check([1, 3]);
    doc.deleteFrame();
    check([3]);
    doc.undo();
    check([1, 3]);
    doc.undo();
    check([3, 1]);
    doc.redo();
    check([1, 3]);
  });
  test(
    'changing cels reuses static background tiles and refreshes overlapping paint',
    () {
      final s = Sketch(width: 384, height: 128);
      dot(s, 16, 0xff224466);
      dot(s, 180, 0xff224466);
      s.setTimelineBackground(0, true);
      s.addLayer();
      dot(s, 180, 0xffaa2211);
      s.addFrame();
      for (final onions in [false, true]) {
        s.setOnionPreview(onions);
        final backgroundRevision = s.contentRevision(0);
        final overlapRevision = s.contentRevision(1);
        s.selectFrame(0);
        expect(s.contentRevision(0), backgroundRevision);
        expect(s.contentRevision(1), greaterThan(overlapRevision));
        expect(s.compositePixel(180, 20), 0xffaa2211);
        s.selectFrame(1);
        expect(s.contentRevision(0), backgroundRevision);
        expect(s.compositePixel(180, 20), 0xff224466);
      }
    },
  );
  test(
    'duplicated cels keep untouched display tiles through edits and frame switches',
    () {
      final d = Sketch(width: 384, height: 128);
      dot(d, 20, 0xff214365);
      dot(d, 160, 0xff214365);
      final before = List.of(d.revisions);
      d.addFrame(duplicate: true);
      expect(d.revisions, before);
      dot(d, 160, 0xff774433);
      final edited = List.of(d.revisions);
      d.selectFrame(0);
      expect(d.revisions[0], before[0]);
      expect(d.revisions[1], greaterThan(edited[1]));
      expect(d.read(160, 20), 0xff214365);
      d.selectFrame(1);
      expect(d.read(160, 20), 0xff774433);
      expect(d.revisions[0], before[0]);
    },
  );
  test('onion adjustments redraw the changed preview once and clear old ghosts', () {
    final s = Sketch(width: 384, height: 128);
    dot(s, 20, 0xff224466);
    s.addFrame();
    s.addFrame();
    dot(s, 300, 0xff224466);
    s.selectFrame(1);
    final hidden = List.of(s.revisions);
    s.setOnionSettings(1, 0, .4);
    expect(s.revisions, hidden);
    s.setOnionPreview(true);
    int alpha(int tile, int localX) =>
        (s.compositeTile(tile, showOnions: true)?[20 * 128 + localX] ?? 0) >>> 24;
    expect(alpha(0, 20), 102);
    final before = List.of(s.revisions);
    s.setOnionSettings(0, 1, .6);
    expect(alpha(0, 20), 0);
    expect(alpha(2, 44), 153);
    expect(s.revisions, [before[0] + 1, before[1], before[2] + 1]);
    final changed = List.of(s.revisions);
    s.setOnionSettings(0, 1, .7);
    expect(s.revisions, [changed[0], changed[1], changed[2] + 1]);
    final same = List.of(s.revisions);
    s.setOnionSettings(0, 1, .7);
    expect(s.revisions, same);
  });

  test('a video hold ending invalidates onion-only tiles across the stroke', () {
    final s = Sketch(width: 512, height: 128);
    dot(s, 110, 0xffff00ff);
    dot(s, 190, 0xffff00ff);
    s.addFrame();
    dot(s, 350, 0xff225588);
    s.setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 100000);
    s.setFrameMediaTiming(1, sourceTimeUs: 100000, durationUs: 100000);
    final a = VideoAsset('a', 'A', 'video', 'a.mp4', 1000000);
    s.setVideoEdit(VideoEdit({'a': a}, [VideoClip('c', 'a', 'A', 0, 1000000)]));
    s.seekVideo(150000);
    s.setOnionPreview(true);
    final before = List.of(s.revisions);
    expect(s.compositeTile(1, showOnions: true), isNotNull);
    s.seekVideo(210000);
    expect(s.compositeTile(1, showOnions: true), isNull);
    for (final index in [0, 1, 2]) {
      expect(s.revisions[index], greaterThan(before[index]));
    }
    final gap = List.of(s.revisions);
    s.seekVideo(150000);
    expect(s.compositeTile(1, showOnions: true), isNotNull);
    expect(s.revisions[1], greaterThan(gap[1]));
  });
  test(
    'media gaps show only shared artwork, and drawing in a gap creates a source-timed cel',
    () {
      final s = Sketch();
      dot(s, 10, 0xffff00ff);
      s.setTimelineBackground(0, true);
      s.addLayer();
      dot(s, 40, 0xff44bb33);
      s.setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 100000);
      final a = VideoAsset('a', 'A', 'video', 'a.mp4', 1000000);
      s.setVideoEdit(
        VideoEdit({'a': a}, [VideoClip('c', 'a', 'A', 0, 1000000)]),
      );
      expect(s.compositePixel(40, 20), 0xff44bb33);
      s.seekVideo(500000);
      expect(s.mediaDrawingActive, false);
      expect(s.compositePixel(40, 20), s.effectiveBackground);
      expect(s.compositePixel(10, 20), 0xffff00ff);
      dot(s, 60, 0xff221166);
      expect(s.frameCount, 2);
      expect(s.mediaDrawingActive, true);
      expect(s.frameSourceTimeUs(1), 500000);
      expect(s.compositePixel(60, 20), 0xff221166);
      s.seekVideo(0);
      expect(s.compositePixel(40, 20), 0xff44bb33);
      expect(s.copyCelToLayer(move: true), true);
      expect(s.layerCount, 3);
      expect(s.read(40, 20), 0xff44bb33);
      s.undo();
      expect(s.layerCount, 2);
      expect(s.read(40, 20), 0xff44bb33);
    },
  );

  test(
    'live drawing carries sparse ink forward while the pen is down and rolls back as one edit',
    () {
      final s = Sketch()
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 4;
      final old = s.encode();
      expect(s.startLiveRecording(), true);
      expect(s.layerCount, 2);
      s.start(const Offset(10, 20), 1, 0, 0);
      s.extend(const Offset(40, 20), 1, 0, 0);
      s.advanceLiveRecording(const Duration(milliseconds: 90));
      expect(s.selectedFrame, 1);
      s.extend(const Offset(70, 20), 1, 0, 0);
      s.advanceLiveRecording(const Duration(milliseconds: 190));
      s.extend(const Offset(100, 20), 1, 0, 0);
      s.finish();
      expect(s.stopLiveRecording(), true);
      expect(s.undoCount, 1);
      expect(s.read(100, 20), s.color);
      s.selectFrame(0);
      expect(s.read(40, 20), s.color);
      expect(s.read(65, 20), 0);
      s.selectFrame(1);
      expect(s.read(68, 20), s.color);
      expect(s.read(90, 20), 0);
      s.undo();
      expect(s.frameCount, 1);
      expect(s.layerCount, 1);
      expect(s.encode(), old);
      s.redo();
      expect(s.frameCount, 3);
      expect(s.layerCount, 2);
      s.selectFrame(2);
      expect(s.read(100, 20), s.color);
    },
  );

  test(
    'media time honors gaps and a later drawing permanently supersedes an earlier one',
    () async {
      final s = Sketch();
      s.addFrame();
      s.addFrame();
      s.setFrameMediaTiming(0, sourceTimeUs: 50, durationUs: 200);
      s.setFrameMediaTiming(1, sourceTimeUs: 100, durationUs: 25);
      s.setFrameMediaTiming(2, sourceTimeUs: 300, durationUs: 20);
      expect(
        [
          for (final t in [20, 50, 99, 100, 124, 125, 200, 300, 319, 320])
            s.drawingFrameAtUs(t),
        ],
        [-1, 0, 0, 1, 1, -1, -1, 2, 2, -1],
      );
      final dir = Directory.systemTemp.createTempSync('media-time');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/sketch.bin');
      await SketchStore(f).save(s);
      final saved = Sketch();
      await SketchStore(f).open(saved);
      expect(saved.frameSourceTimeUs(2), 300);
      expect(saved.frameDurationUs(1), 25);
    },
  );

  test(
    'deleting a blank active cel clears neighboring onion ink and budgets all retained frames',
    () {
      final s = Sketch()..addLayer();
      dot(s, 70, 0xff2255ff);
      s.addFrame();
      dot(s, 35, 0xffee3311);
      s.addFrame();
      s.setOnionPreview(true);
      expect(s.compositeTile(0, showOnions: true), isNotNull);
      final revision = s.revisions[0], weight = s.undoTileWeight;
      expect(s.deleteLayer(1), true);
      expect(s.revisions[0], greaterThan(revision));
      expect(s.compositeTile(0, showOnions: true), isNull);
      expect(s.undoTileWeight - weight, 2);
      final deleted = s.revisions[0];
      s.undo();
      expect(s.revisions[0], greaterThan(deleted));
      expect(s.compositeTile(0, showOnions: true), isNotNull);
      expect(s.compositeTile(0), isNull);
      s.selectFrame(0);
      expect(s.read(70, 20), 0xff2255ff);
    },
  );

  test(
    'onion previews are tinted, skip the background and never enter saved pixels',
    () async {
      final s = Sketch();
      dot(s, 30, 0xffff0000);
      s.setTimelineBackground(0, true);
      s.addLayer();
      dot(s, 70, 0xff0000ff);
      s.addFrame();
      expect(s.read(70, 20), 0);
      s.setOnionPreview(true);
      final ghost = s.compositeTile(0, showOnions: true)![20 * 128 + 70];
      expect(ghost & 0xffffff, 0xef626c);
      expect(ghost >>> 24, 77);
      expect(s.compositeTile(0)![20 * 128 + 70], 0);
      expect(s.compositeTile(0, showOnions: true)![20 * 128 + 30], 0xffff0000);
      s.setOnionPreview(false);
      expect(s.compositeTile(0, showOnions: true)![20 * 128 + 70], 0);
      s.selectFrame(0);
      s.setTimelineBackground(0, false);
      s.selectFrame(1);
      s.selectLayer(0);
      expect(s.read(30, 20), 0);
    },
  );
  test(
    'recorded reveal uses interpolated cutoffs, complete last cel and one undo',
    () {
      final s = Sketch()
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 4;
      s.addFrame();
      s.addFrame();
      s.selectFrame(0);
      s.resetHistory();
      final points = [
        for (final (x, t) in [(10.0, 0), (130.0, 600000)])
          (
            point: Offset(x, 20),
            pressure: 1.0,
            tilt: 0.0,
            direction: 0.0,
            micros: t,
            speed: 0.0,
          ),
      ];
      s.setLayerLocked(0, true);
      expect(s.canRecordStrokeReveal, isFalse);
      expect(s.recordStrokeReveal(points, 0, 2, RecordingTiming.fitRange), isFalse);
      expect(() => s.armStrokeReveal(2, RecordingTiming.fitRange), throwsStateError);
      expect(s.read(48, 20), 0);
      s.setLayerLocked(0, false);
      s.resetHistory();
      expect(
        s.recordStrokeReveal(points, 0, 2, RecordingTiming.fitRange),
        true,
      );
      expect(s.read(48, 20), s.color);
      expect(s.read(57, 20), 0);
      s.selectFrame(1);
      expect(s.read(89, 20), s.color);
      expect(s.read(99, 20), 0);
      s.selectFrame(2);
      expect(s.read(130, 20), s.color);
      s.undo();
      expect(s.selectedFrame, 0);
      expect(s.read(30, 20), 0);
      s.redo();
      s.selectFrame(2);
      expect(s.read(130, 20), s.color);
      s.selectFrame(0);
      s.setFps(10);
      s.recordStrokeReveal(points, 0, 2, RecordingTiming.realTime);
      expect(s.read(29, 20), s.color);
      expect(s.read(39, 20), 0);
      s.armStrokeReveal(2, RecordingTiming.fitRange);
      s.start(const Offset(60, 60), 1, 0, 0);
      s.extend(const Offset(90, 60), 1, 0, 0);
      s.finish();
      expect(s.revealArmed, false);
      s.selectFrame(2);
      expect(s.read(90, 60), s.color);
    },
  );
  test(
    'image motion interpolates positions, undo restores cels and saved sources are shared',
    () async {
      final dir = Directory.systemTemp.createTempSync('motion');
      addTearDown(() => dir.deleteSync(recursive: true));
      final png = img.encodePng(
        img.Image(width: 8, height: 8, numChannels: 4)
          ..clear(img.ColorRgba8(255, 0, 0, 255)),
      );
      final photo = PhotoLayer.fromMetadata({
        'width': 8,
        'height': 8,
        'imageBytes': png.length,
        'masks': [],
        'x': 10,
        'y': 20,
        'scale': 1,
        'angle': 0,
        'stretchX': 1,
        'stretchY': 1,
        'filtered': false,
      }, png);
      final s = Sketch(width: 80, height: 80);
      await s.placePhoto(0, photo);
      s.addFrame();
      s.addFrame();
      s.selectFrame(0);
      await s.recordImageMotion(
        [
          (micros: 0, pose: photo),
          (micros: 100000, pose: photo.positioned(60, 20, 1, 0).withTransformOptions(
            stretchX: -3, stretchY: 2, filtered: true,
          )),
        ],
        0,
        2,
        RecordingTiming.fitRange,
      );
      final middle = s.photoAtFrame(0, 1)!;
      expect(middle.x, 35);
      expect(middle.stretchX, -2);
      expect(middle.stretchY, 1.5);
      expect(middle.filtered, true);
      s.selectFrame(1);
      expect(s.read(35, 20), 0xffff0000);
      s.undo();
      s.selectFrame(1);
      expect(s.read(35, 20), 0);
      s.redo();
      s.selectFrame(2);
      expect(s.read(60, 20), 0xffff0000);
      final f = File('${dir.path}/sketch.bin');
      await SketchStore(f).save(s);
      final restored = Sketch();
      await SketchStore(f).open(restored);
      expect(restored.photoAtFrame(0, 1)!.x, 35);
      expect(restored.layerPhoto(0)!.x, 60);
      expect(restored.layerPhoto(0)!.stretchX, -3);
      expect(
        Directory(
          '${f.path}.tiles',
        ).listSync().where((e) => e.path.endsWith('.photo')).length,
        1,
      );
    },
  );

  test(
    'blank and duplicate slots own independent layer cels and survive autosave',
    () async {
      final dir = Directory.systemTemp.createTempSync('ts-timeline');
      addTearDown(() => dir.deleteSync(recursive: true));
      final s = Sketch();
      dot(s, 30, 0xffeedd22);
      s.addLayer();
      dot(s, 50, 0xff223399);
      expect(s.addFrame(duplicate: true), true);
      dot(s, 50, 0xff884444);
      expect(s.selectFrame(0), true);
      expect(s.read(50, 20), 0xff223399);
      s.selectFrame(1);
      s.setExposure(3);
      s.addFrame();
      expect(s.read(50, 20), 0);
      s.selectLayer(0);
      expect(s.read(30, 20), 0);
      s.setFps(24);
      s.setPlaybackMode(PlaybackMode.pingPong);
      final store = SketchStore(File('${dir.path}/s'));
      await store.save(s);
      final r = Sketch();
      await SketchStore(File('${dir.path}/s')).open(r);
      expect(r.frameCount, 3);
      expect(r.selectedFrame, 2);
      expect(r.fps, 24);
      expect(r.playbackMode, PlaybackMode.pingPong);
      expect(r.frameExposure(1), 3);
      expect(
        [for (var i = 0; i < 10; i++) r.frameAtPlaybackTick(i)],
        [0, 1, 1, 1, 2, 1, 1, 1, 0, 1],
      );
      r.selectFrame(0);
      expect(r.read(30, 20), 0xffeedd22);
      r.selectLayer(1);
      expect(r.read(50, 20), 0xff223399);
      r.selectFrame(1);
      expect(r.read(50, 20), 0xff884444);
      r.selectFrame(2);
      expect(r.read(50, 20), 0);
      r.setPlaybackMode(PlaybackMode.once);
      expect(r.frameAtPlaybackTick(100), 2);
      r.setPlaybackMode(PlaybackMode.loop);
      expect(r.frameAtPlaybackTick(5), 0);
    },
  );

  test(
    'undo follows the edited frame; resize, duplicate and deletion preserve all slots',
    () {
      final s = Sketch();
      dot(s, 200, 0xffdd2222);
      s.addFrame(duplicate: true);
      dot(s, 200, 0xff448844);
      s.selectFrame(0);
      s.undo();
      expect(s.selectedFrame, 1);
      expect(s.read(200, 20), 0xffdd2222);
      s.redo();
      expect(s.read(200, 20), 0xff448844);
      s.duplicateLayer(0);
      s.selectFrame(0);
      expect(s.read(200, 20), 0xffdd2222);
      s.selectFrame(1);
      expect(s.read(200, 20), 0xff448844);
      s.resizeCanvas(100, 100);
      s.resizeCanvas(300, 300);
      expect(s.read(200, 20), 0);
      s.selectFrame(0);
      expect(s.read(200, 20), 0);
      s.undo();
      s.undo();
      expect(s.read(200, 20), 0xffdd2222);
      s.selectFrame(1);
      expect(s.read(200, 20), 0xff448844);
      s.deleteFrame();
      expect(s.frameCount, 1);
      expect(s.read(200, 20), 0xffdd2222);
      s.undo();
      expect(s.frameCount, 2);
      expect(s.read(200, 20), 0xff448844);
      s.redo();
      expect(s.frameCount, 1);
      expect(s.deleteFrame(), false);
    },
  );
}
