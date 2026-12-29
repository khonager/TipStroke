import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/progress_package.dart';
import 'package:ink_lab/motion_export.dart';
import 'package:ink_lab/artwork_export.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/gallery_export.dart';
import 'package:ink_lab/gallery_store.dart';

void dab(Sketch doc, int color, {double x = 8}) {
  doc
    ..tool = DrawingTool.pen
    ..color = color
    ..size = 3
    ..start(Offset(x, 8), 1, 0, 0)
    ..finish();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('toolbar covers the full range with holds or endpoint sampling', () {
    final quick = ReplayTiming.toolbar(900, full: false, speed: 2);
    expect(quick.count, 225);
    expect(quick.step(224), 899);
    expect(quick.micros(225), 7500000);
    final full = ReplayTiming.toolbar(900, full: true, speed: 4);
    expect(full.count, 900);
    expect(full.fps, 48);
    for (var i = 0; i < 900; i++) expect(full.step(i), i);
    final held = ReplayTiming.toolbar(7, full: false, speed: .5, seconds: 9);
    expect(held.count, 7);
    expect(held.micros(7), 18000000);
    expect(held.step(0), 0);
    expect(held.step(6), 6);
    for (final plan in [held, quick, full]) {
      for (var i = 0; i < plan.count; i++) {
        expect(plan.indexAt(plan.micros(i)), i);
        expect(plan.indexAt(plan.micros(i + 1) - 1), i);
      }
      expect(plan.indexAt(plan.micros(plan.count)), plan.count - 1);
    }
  });
  late Directory dir;
  setUp(
    () async =>
        dir = await Directory.systemTemp.createTemp('tipstroke-capture'),
  );
  tearDown(() => dir.delete(recursive: true));
  test('long layered playback jumps keep all edits and leave full export untouched', () async {
    final doc = Sketch(width: 288, height: 160);
    final r = ProgressRecording(dir);
    await r.open(doc);
    for (var layer = 0; layer < 4; layer++) {
      if (layer != 0) doc.addLayer();
      for (var i = 0; i < 24; i++) {
        dab(doc, 0xff002233 + (layer << 20) + i, x: 3.0 + layer * 70 + i * 2.7);
        r.capture(doc);
        if (i % 8 == 7) await r.drained;
      }
    }
    expect(r.count, 97);
    final clip = progressSource(r, doc.width, doc.height,
        timing: ReplayTiming.toolbar(r.count, full: true, speed: 4));
    expect(clip.fps, 48);
    expect(clip.count, 97);
    for (final index in [0, 24, 73, 74, 13, 96]) {
      final original = await renderProgressFrame(r, index, 144, 80);
      expect(await renderProgressFrame(r, index, 144, 80, preview: true), original);
    }
    await r.closePlayback();
    expect(await clip.renderVideo!(96, 288, 160), await renderClipFrame(doc, 288, 160));
  });

  test('custom progress holds steps or samples both endpoints to exact time', () async {
    final doc = Sketch(width: 16, height: 16);
    final recording = ProgressRecording(dir);
    await recording.open(doc);
    for (var i = 1; i <= 6; i++) {
      dab(doc, 0xff000000 + i);
      recording.capture(doc);
    }
    await recording.drained;
    ClipSource clip(int seconds) => progressSource(recording, 16, 16,
        speed: ProgressExportSpeed.custom(seconds));
    final gif = img.decodeGif(await encodeClip(clip(30), ClipFormat.gif, 0))!;
    expect(gif.frames.fold<int>(0, (ms, f) => ms + f.frameDuration), 30000);
    final zip = ZipDecoder().decodeBytes(await encodeClip(clip(5), ClipFormat.sequence, 0));
    final timing = jsonDecode(utf8.decode(zip.findFile('timing.json')!.content));
    expect(timing['durationUs'], 5000000);
    expect(timing['frameCount'], 150);
    expect(zip.findFile('frame-000150.png'), isNotNull);
    for (var i = 7; i <= 34; i++) {
      dab(doc, 0xff000000 + i);
      recording.capture(doc);
    }
    await recording.drained;
    final short = clip(1);
    expect(short.count, 30);
    expect((await short.frame(0)).read(8, 8), 0);
    expect((await short.frame(29)).read(8, 8), 0xff000022);
    expect(List.generate(short.count, short.ticks), everyElement(1));
  });

  test(
    'progress preserves queued strokes, undone marks, redo, and reopen with shared chunks',
    () async {
      final doc = Sketch(width: 32, height: 32);
      final r = ProgressRecording(dir);
      await r.open(doc);
      dab(doc, 0xffab1234);
      r.capture(doc);
      dab(doc, 0xff234567);
      r.capture(doc);
      doc.undo();
      r.capture(doc);
      doc.redo();
      r.capture(doc);
      await r.drained;
      expect(r.stopped, isNull);
      expect(r.count, 5);
      final reopened = ProgressRecording(dir);
      await reopened.open(doc);
      final colors = <int>[];
      for (int i = 0; i < 5; i++)
        colors.add((await reopened.frame(i)).read(8, 8));
      expect(colors, [0, 0xffab1234, 0xff234567, 0xffab1234, 0xff234567]);
      final files = await dir
          .list(recursive: true)
          .where((f) => f.path.endsWith('.z'))
          .length;
      expect(files, 2);
      doc.resizeCanvas(64, 32, offsetX: 16);
      reopened.capture(doc);
      await reopened.drained;
      expect(reopened.stopped, isNull);
      dab(doc, 0xff224466, x: 42);
      reopened.capture(doc);
      await reopened.drained;
      final replay = ProgressRecording(dir);
      await replay.openForReplay();
      expect([replay.width, replay.height, replay.count], [64, 32, 7]);
      for (final index in [4, 5]) {
        final pixels = await renderProgressFrame(replay, index, 64, 32);
        expect(pixels.sublist((8 * 64 + 24) * 4, (8 * 64 + 24) * 4 + 4),
            [0x23, 0x45, 0x67, 255]);
      }
      expect((await replay.frame(6)).read(42, 8), 0xff224466);
      await File('${dir.path}/stopped.txt').writeAsString(
        'Recording stopped when the canvas was resized.');
      final recovered = ProgressRecording(dir);
      await recovered.open(doc);
      await recovered.drained;
      expect(recovered.stopped, isNull);
      expect(recovered.count, 8);
    },
  );
  test(
    'recording charges shared queued paint once and preserves distinct edits',
    () async {
      final doc = Sketch(width: 32, height: 32);
      dab(doc, 0xff123456);
      final recorder = ProgressRecording(
        dir,
        queueBudget: Sketch.tilePixels * 4 + 8192,
      );
      await recorder.open(doc);
      recorder.capture(doc);
      recorder.capture(doc);
      expect(recorder.stopped, isNull);
      await recorder.drained;
      expect(recorder.count, 3);
      dab(doc, 0xff227733);
      recorder.capture(doc);
      dab(doc, 0xff559933);
      recorder.capture(doc);
      for (var i = 0; i < 20; i++) {
        dab(doc, 0xff559900 + i);
        recorder.capture(doc);
      }
      await recorder.drained;
      expect(recorder.stopped, isNull);
      expect(recorder.count, 5);
      expect((await recorder.frame(3)).read(8, 8), 0xff227733);
      expect((await recorder.frame(4)).read(8, 8), doc.read(8, 8));
    },
  );
  test(
    'a missing recorded step keeps later files intact and the drawing editable',
    () async {
      final doc = Sketch(width: 32, height: 32);
      final first = ProgressRecording(dir);
      await first.open(doc);
      for (final color in [0xff123456, 0xffabcdef]) {
        dab(doc, color);
        first.capture(doc);
      }
      await first.drained;
      final later = File('${dir.path}/frame-000002.json');
      final original = await later.readAsBytes();
      await File('${dir.path}/frame-000001.json').delete();
      final recorder = ProgressRecording(dir);
      await recorder.open(doc);
      expect(recorder.count, 1);
      expect(recorder.stopped, contains('missing'));
      expect((await recorder.frame(0)).read(8, 8), 0);
      dab(doc, 0xff229977);
      recorder.capture(doc);
      await recorder.drained;
      expect(await later.readAsBytes(), original);
      expect(doc.read(8, 8), 0xff229977);
    },
  );

  test(
    'a truncated last recording manifest preserves earlier replay steps',
    () async {
      final doc = Sketch(width: 32, height: 32);
      final recorder = ProgressRecording(dir);
      await recorder.open(doc);
      dab(doc, 0xff334499);
      recorder.capture(doc);
      await recorder.drained;
      final damaged = File('${dir.path}/frame-000001.json');
      await damaged.writeAsString('{"format":');
      final reopened = ProgressRecording(dir);
      await reopened.open(doc);
      expect(reopened.count, 1);
      expect(reopened.stopped, contains('damaged'));
      expect((await reopened.frame(0)).read(8, 8), 0);
      reopened.capture(doc);
      await reopened.drained;
      expect(await damaged.readAsString(), '{"format":');
    },
  );
  test('tiny budgets retain endpoints and recover pruned undo pixels', () async {
    final doc = Sketch(width: 32, height: 32);
    final r = ProgressRecording(dir, budget: 5);
    await r.open(doc);
    for (final c in [0xff112233, 0xffaabbcc]) {
      dab(doc, c);
      r.capture(doc);
    }
    await r.drained;
    expect(r.stopped, isNull);
    expect(r.count, 2);
    expect(await dir.list(recursive: true).where((e) => e.path.endsWith('.z')).length, 1);
    doc.undo();
    r.capture(doc);
    await r.drained;
    final reopened = ProgressRecording(dir);
    await reopened.open(doc);
    expect(reopened.sampled, isTrue);
    expect(reopened.bytes, r.bytes);
    expect((await reopened.frame(0)).read(8, 8), 0);
    expect((await reopened.frame(1)).read(8, 8), 0xff112233);
  });

  test('repeated sampling spreads steps across time and packages contiguous frames', () async {
    final doc = Sketch(width: 256, height: 32);
    dab(doc, 0xffabcdef, x: 180);
    final r = ProgressRecording(dir, actionLimit: 6);
    await r.open(doc);
    for (var i = 1; i <= 19; i++) {
      dab(doc, 0xff000000 + i);
      r.capture(doc);
    }
    await r.drained;
    expect(r.stopped, isNull);
    expect(r.count, inInclusiveRange(3, 6));
    final project = Directory('${dir.path}/import');
    await installPackagedProgress(dir, project);
    final copy = ProgressRecording(Directory('${project.path}/sketch.bin.progress'));
    await copy.open(doc);
    expect(copy.count, r.count);
    expect(copy.sampled, isFalse);
    final colors = <int>[];
    for (var i = 0; i < r.count; i++) {
      final frame = await copy.frame(i);
      expect(frame.read(180, 8), 0xffabcdef);
      expect(frame.read(8, 8), (await r.frame(i)).read(8, 8));
      colors.add(frame.read(8, 8) & 255);
    }
    expect(colors.first, 0);
    expect(colors.last, 19);
    expect(colors, contains(8));
    expect(colors, orderedEquals(colors.toSet().toList()..sort()));
  });

  test('interrupted cleanup ignores leftovers but reports a lost retained frame', () async {
    final doc = Sketch(width: 32, height: 32);
    final r = ProgressRecording(dir, actionLimit: 2);
    await r.open(doc);
    dab(doc, 0xffabcdef);
    r.capture(doc);
    await r.drained;
    final old = File('${dir.path}/frame-000001.json');
    final obsolete = await old.readAsBytes();
    dab(doc, 0xff123456);
    r.capture(doc);
    await r.drained;
    expect(await old.exists(), isFalse);
    await old.writeAsBytes(obsolete);
    final reopened = ProgressRecording(dir);
    await reopened.open(doc);
    expect(reopened.count, 2);
    expect((await reopened.frame(1)).read(8, 8), 0xff123456);
    reopened.capture(doc);
    await reopened.drained;
    expect(reopened.count, 3);
    await File('${dir.path}/frame-000002.json').delete();
    final damaged = ProgressRecording(dir);
    await damaged.open(doc);
    expect(damaged.stopped, contains('missing'));
    expect(await File('${dir.path}/frame-000003.json').exists(), isTrue);
  });

  test('large shared pixels leave room for intermediate steps', () async {
    final doc = Sketch(width: 256, height: 128);
    dab(doc, 0xffabcdef, x: 180);
    final tile = doc.snapshotForDisk().layers.single.tiles.values.single;
    final rng = Random(42);
    for (var i = 0; i < tile.length; i++) {
      tile[i] = 0xff000000 | rng.nextInt(1 << 24);
    }
    final start = ProgressRecording(Directory('${dir.path}-estimate'));
    addTearDown(() => start.directory.delete(recursive: true));
    await start.open(doc);
    await start.drained;
    final budget = start.bytes + 8000;
    expect(start.bytes, greaterThan(budget * .75));
    final r = ProgressRecording(dir, budget: budget);
    await r.open(doc);
    for (var i = 1; i <= 24; i++) {
      dab(doc, 0xff000000 + i);
      r.capture(doc);
      await r.drained;
      if (r.sampled) break;
    }
    expect(r.sampled, isTrue);
    expect(r.count, greaterThan(2));
    expect(r.bytes, lessThanOrEqualTo(budget));
    expect((await r.frame(1)).read(180, 8), doc.read(180, 8));
  });

  test('legacy limits resume and unlimited recording persists per drawing', () async {
    final doc = Sketch(width: 32, height: 32);
    ProgressRecording recorder() => ProgressRecording(dir, budget: 5, actionLimit: 2);
    final r = recorder();
    await r.open(doc);
    await r.drained;
    await File('${dir.path}/stopped.txt').writeAsString('Recording reached its storage limit.');
    dab(doc, 0xff112233);
    final resumed = recorder();
    await resumed.open(doc);
    await resumed.drained;
    expect(resumed.stopped, isNull);
    expect((await resumed.frame(1)).read(8, 8), 0xff112233);
    await resumed.setUnlimited(true);
    final unlimited = recorder();
    await unlimited.open(doc);
    expect(unlimited.unlimited, isTrue);
    for (var i = 0; i < 8; i++) {
      dab(doc, 0xff223300 + i);
      unlimited.capture(doc);
    }
    await unlimited.drained;
    expect(unlimited.count, 10);
    await unlimited.setUnlimited(false);
    unlimited.capture(doc);
    await unlimited.drained;
    expect(unlimited.count, 2);
    expect((await unlimited.frame(1)).read(8, 8), doc.read(8, 8));
  });

  test('a play-once GIF omits the loop extension and retains both frames', () async {
    final doc = Sketch(width: 16, height: 16);
    dab(doc, 0xffff0000);
    doc.addFrame();
    dab(doc, 0xff0000ff);
    for (final mode in [PlaybackMode.loop, PlaybackMode.once]) {
      doc.setPlaybackMode(mode);
      final gif = await encodeClip(timelineSource(doc), ClipFormat.gif, 0);
      expect(latin1.decode(gif).contains('NETSCAPE2.0'), mode == PlaybackMode.loop);
      final frames = img.decodeGif(gif)!.frames;
      expect(frames, hasLength(2));
      expect(frames.first.getPixel(8, 8).r, greaterThan(200));
      expect(frames.last.getPixel(8, 8).b, greaterThan(200));
    }
  });

  test('a 20-minute GIF hold renders once and splits long delays without losing time', () async {
    final rendered = <int>[];
    final ClipSource source = (
      width: 4, height: 4, fps: 24, count: 28800,
      ticks: (_) => 1,
      frame: (_) => throw StateError('Expected the timed media renderer'),
      playbackMode: PlaybackMode.loop,
        audio: const [],
        sameRenderedFrame: (_, b) => b != 28776,
      renderVideo: (i, w, h) async {
        rendered.add(i);
        // Native decoders may return a view into a larger byte buffer.
        final pixels = Uint8List.sublistView(Uint8List(16 + w * h * 4), 16);
        for (var n = 0; n < pixels.length; n += 4) {
          pixels[n + (i == 0 ? 0 : 2)] = pixels[n + 3] = 255;
        }
        return pixels;
      },
    );
    final gif = img.decodeGif(await encodeClip(source, ClipFormat.gif, 0))!;
    expect(rendered, [0, 28776]);
    expect(gif.frames.map((f) => f.frameDuration), [655350, 543650, 1000]);
    expect(gif.frames.first.getPixel(0, 0).r, 255);
    expect(gif.frames.last.getPixel(0, 0).b, 255);
  });
  test(
    'GIF and numbered PNG ZIP preserve timeline colors, timing and current cel',
    () async {
      final doc = Sketch(width: 16, height: 16);
      dab(doc, 0xffb23020);
      doc.setFps(10);
      doc.setExposure(2);
      doc.addFrame();
      dab(doc, 0xff355ab0);
      doc.selectFrame(0);
      final source = timelineSource(doc);
      final data = await encodeClip(source, ClipFormat.gif, 512);
      final gif = img.decodeGif(data)!;
      expect(gif.numFrames, 2);
      expect(
        [gif.frames.first.frameDuration, gif.frames.last.frameDuration],
        [200, 100],
      );
      expect(
        gif.frames.first.getPixel(8, 8).r,
        greaterThan(gif.frames.first.getPixel(8, 8).b),
      );
      expect(
        gif.frames.last.getPixel(8, 8).b,
        greaterThan(gif.frames.last.getPixel(8, 8).r),
      );
      final zip = ZipDecoder().decodeBytes(
        await encodeClip(source, ClipFormat.sequence, 512),
      );
      expect(zip.files.map((f) => f.name), [
        'frame-000001.png',
        'frame-000002.png',
        'frame-000003.png',
        'timing.json',
      ]);
      expect(jsonDecode(utf8.decode(zip.findFile('timing.json')!.content)), {
        'fps': 10,
        'playbackMode': 'LOOP',
        'frameCount': 3,
        'durationUs': 300000,
        'exposures': [1, 1, 1],
      });
      expect(zip.findFile('frame-000002.png')!.content,
          zip.findFile('frame-000001.png')!.content);
      final second = img.decodePng(zip.findFile('frame-000003.png')!.content)!;
      expect(second.getPixel(8, 8).b, 176);
      expect(doc.selectedFrame, 0);
    },
  );
  test(
    'file-based PNG sequence writes each held frame and renders only changed poses',
    () async {
      final rendered = <int>[], progress = <int>[];
      final ClipSource source = (
        count: 20,
        fps: 24,
        width: 4,
        height: 4,
        frame: (_) => throw StateError('Expected composited media'),
        ticks: (_) => 1,
        playbackMode: PlaybackMode.loop,
        audio: const [],
        sameRenderedFrame: (a, b) => a ~/ 10 == b ~/ 10,
        renderVideo: (i, w, h) async {
          rendered.add(i);
          final data = Uint8List(w * h * 4);
          for (var p = 0; p < data.length; p += 4) {
            data[p] = i == 0 ? 20 : 200;
            data[p + 3] = 255;
          }
          return data;
        },
      );
      final path = File('${dir.path}/sequence.zip');
      await writeClipSequence(
        path,
        source,
        progress: (done, _) => progress.add(done),
      );
      expect(rendered, [0, 10]);
      expect(progress, List.generate(20, (i) => i + 1));
      final zip = ZipDecoder().decodeBytes(
        await path.readAsBytes(),
        verify: true,
      );
      for (final (i, entry) in zip.files.take(20).indexed) {
        expect(entry.name, 'frame-${(i + 1).toString().padLeft(6, '0')}.png');
        expect(
          img.decodePng(entry.content)!.getPixel(0, 0).r,
          i < 10 ? 20 : 200,
        );
      }
      expect(zip.length, 21);
      expect(jsonDecode(utf8.decode(zip.last.content)), {
        'fps': 24,
        'playbackMode': 'LOOP',
        'frameCount': 20,
        'durationUs': 833333,
        'exposures': List.filled(20, 1),
      });
    },
  );
  test(
    'an animated overlay can export between paint layers and keep its place when split',
    () async {
      final media = await Directory('${dir.path}/media').create();
      final bitmap = img.Image(width: 16, height: 16)
        ..clear(img.ColorRgb8(32, 200, 80));
      await File('${media.path}/actor.png').writeAsBytes(img.encodePng(bitmap));
      final asset = VideoAsset('p', 'Actor', 'image', 'actor.png', 1000000);
      final doc = Sketch(width: 16, height: 16)..setFps(4);
      dab(doc, 0xffff0000, x: 4);
      final lowerId = doc.layerId(0);
      doc.addLayer();
      dab(doc, 0xff0000ff, x: 12);
      final clip = VideoClip('c', 'p', 'Actor', 0, 1000000);
      final original = VideoEdit({'p': asset}, [clip], overlayStarts: {'c': 0});
      doc.setVideoEdit(original);
      doc.setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 1000000);
      final between = original.replace(0, clip.placedAbove(lowerId));
      doc.setVideoEdit(between);
      doc.undo();
      expect(doc.videoEdit!.clips.first.abovePaintLayer, isNull);
      doc.redo();
      final split = doc.videoEdit!.split(0, 500000, 'second');
      final copy = split.duplicate(1, 'copy');
      final reopened = VideoEdit.fromJson(copy.json);
      expect(reopened.clips.every((c) => c.abovePaintLayer == lowerId), isTrue);
      expect(reopened.mediaByPaintDepth(700000, ['other']), {
        0: {'second', 'copy'},
      });
      doc.setVideoEdit(split);
      doc.videoDirectory = dir;
      final file = File('${dir.path}/sketch.bin');
      await SketchStore(file).save(doc);
      final portable = await encodeGallerySelection(
        [GalleryProject(dir, 'Scene', DateTime(2026))],
        BatchFormat.editable,
        0,
        (_, _) {},
      );
      final archive = ZipDecoder().decodeBytes(portable.bytes, verify: true);
      final cover = img.decodePng(
        archive.files
            .singleWhere((f) => f.name.endsWith('/thumbnail.png'))
            .content,
      )!;
      expect(cover.getPixel(4, 8).g, 200);
      expect(cover.getPixel(12, 8).b, 255);
      final full = img.decodePng(await galleryArtworkFile(file, 16))!;
      final small = img.decodePng(await galleryArtworkFile(file, 8))!;
      expect(full.getPixel(12, 8).b, 255);
      expect(small.getPixel(2, 4).g, 200);
      final blue = [
        for (final y in [8, 9])
          for (final x in [12, 13]) full.getPixel(x, y).b,
      ];
      expect(
        small.getPixel(6, 4).b,
        (blue.reduce((a, b) => a + b) / 4).round(),
      );
      for (final step in [1, 2, 4]) {
        final still = img.decodePng(
          await encodeCurrentArtwork(
            doc,
            ArtworkFormat.png,
            divisor: step,
            includePaper: false,
          ),
        )!;
        expect(still.getPixel(4 ~/ step, 8 ~/ step).g, 200);
        expect(still.getPixel(12 ~/ step, 8 ~/ step).b, 255);
      }
      final source = timelineSource(doc, project: dir);
      for (final frame in [0, 3]) {
        final rgba = await source.renderVideo!(frame, 16, 16);
        List<int> at(int x) =>
            rgba.sublist(4 * (8 * 16 + x), 4 * (8 * 16 + x + 1));
        expect(at(4), [32, 200, 80, 255]);
        expect(at(12), [0, 0, 255, 255]);
      }
    },
  );
  test(
    'paged video export preserves held cels and shared paint across gaps',
    () async {
      final media = await Directory('${dir.path}/media').create();
      final blue = img.Image(width: 16, height: 16)
        ..clear(img.ColorRgb8(16, 32, 237));
      await File('${media.path}/blue.png').writeAsBytes(img.encodePng(blue));
      final asset = VideoAsset('blue', 'Blue', 'image', 'blue.png', 500000);
      final doc = Sketch(width: 16, height: 16)
        ..setVideoEdit(
          VideoEdit(
            {'blue': asset},
            [VideoClip('c', 'blue', 'Blue', 0, 500000)],
          ),
        )
        ..setFps(10)
        ..setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 200000);
      dab(doc, 0xffee0000, x: 4);
      doc.seekVideo(300000);
      dab(doc, 0xff00ee00, x: 4);
      expect(doc.frameCount, 2);
      doc.addLayer();
      doc.setTimelineBackground(1, true);
      dab(doc, 0xff555555, x: 12);
      doc.seekVideo(450000);
      expect(doc.mediaDrawingActive, isFalse);
      final store = SketchStore(File('${dir.path}/sketch.bin'));
      await store.save(doc);
      final editor = timelineSource(doc, project: dir);
      await store.withAnimationFrames((selected, read) async {
        expect(selected.videoPositionUs, 450000);
        expect(selected.snapshotForDisk().layers.first.cels, isEmpty);
        final requested = <int>[];
        final gallery = timelineSource(
          selected,
          project: dir,
          readFrame: (i) {
            requested.add(i);
            return read!(i);
          },
        );
        for (final source in [editor, gallery]) {
          expect(source.sameRenderedFrame!(0, 1), isTrue);
          expect(source.sameRenderedFrame!(1, 2), isFalse);
          expect(source.sameRenderedFrame!(2, 3), isFalse);
          expect(source.sameRenderedFrame!(3, 4), isFalse);
        }
        for (final i in [0, 1, 2, 3, 4, 0]) {
          final actual = await gallery.renderVideo!(i, 16, 16);
          expect(actual, await editor.renderVideo!(i, 16, 16));
          int channel(int x, int c) => actual[(8 * 16 + x) * 4 + c];
          expect(channel(12, 0), 0x55);
          if (i == 0 || i == 1) expect(channel(4, 0), 0xee);
          if (i == 3) expect(channel(4, 1), 0xee);
          if (i == 2 || i == 4) expect(channel(4, 2), 237);
        }
        expect(requested, [0, 1, 0]);
        expect(selected.videoPositionUs, 450000);
      });
    },
  );

  test(
    'document-size export composes the video clip beneath the ink and honors a media-timed cel gap',
    () async {
      final asset = VideoAsset('blue', 'Blue', 'image', 'blue.png', 1000000);
      final clip = VideoClip('clip', 'blue', 'Blue', 0, 200000);
      final incoming = File('${dir.path}/unsaved-import.png');
      final image = img.Image(width: 16, height: 8);
      img.fill(image, color: img.ColorRgb8(16, 32, 237));
      await incoming.writeAsBytes(img.encodePng(image));
      final doc = Sketch(width: 16, height: 8)
        ..setVideoEdit(VideoEdit({'blue': asset}, [clip]))
        ..setFps(10);
      doc.setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 100000);
      doc
        ..tool = DrawingTool.pen
        ..size = 4
        ..color = 0xffe21c33;
      doc.start(const Offset(4, 4), 1, 0, 0);
      doc.finish();
      doc.pendingVideoSources['blue.png'] = incoming;
      final source = timelineSource(doc, project: dir);
      doc.setVideoEdit(null);
      doc.pendingVideoSources.clear();
      final encoded = await encodeClip(source, ClipFormat.sequence, 0);
      final zip = ZipDecoder().decodeBytes(encoded);
      final first = img.decodePng(zip.findFile('frame-000001.png')!.content)!;
      final second = img.decodePng(zip.findFile('frame-000002.png')!.content)!;
      expect([first.width, first.height], [16, 8]);
      expect(first.getPixel(4, 4).r, 226);
      expect(first.getPixel(14, 4).b, 237);
      expect(second.getPixel(4, 4).b, 237);
    },
  );
}
