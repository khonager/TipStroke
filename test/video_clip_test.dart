import 'support/arrange.dart';
import 'package:ink_lab/canvas_preview.dart';
import 'dart:async';
import 'support/canvas_snapshot.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:ink_lab/video_panel.dart';
import 'package:ink_lab/clip_strip.dart';
import 'package:ink_lab/video_playback.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/motion_export.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/video_renderer.dart';

class _CountedPhoto extends Fake implements File {
  _CountedPhoto(this.file);
  final File file;
  int reads = 0;

  @override
  String get path {
    reads++;
    return file.path;
  }
}

VideoEdit fixture() {
  final red = VideoAsset('red', 'A', 'video', 'red.mp4', 15000000),
      blue = VideoAsset('blue', 'B', 'image', 'blue.png', 3000000);
  return VideoEdit(
    {'red': red, 'blue': blue},
    [
      VideoClip(
        'clip-A',
        'red',
        'Clip A',
        3000000,
        5000000,
        keys: const [
          ClipKey(0, ClipPose(x: -.5), ClipEasing.smooth),
          ClipKey(4000000, ClipPose(x: .5)),
        ],
      ),
      VideoClip('clip-B', 'blue', 'Clip B', 0, 3000000, transitionUs: 1000000),
    ],
  );
}

Future<Uint8List> solid(int color) async {
  final recorder = ui.PictureRecorder(), c = ui.Canvas(recorder);
  c.drawColor(ui.Color(color), ui.BlendMode.src);
  final p = recorder.endRecording(), im = await p.toImage(8, 8);
  final b = await im.toByteData(format: ui.ImageByteFormat.png);
  im.dispose();
  p.dispose();
  return b!.buffer.asUint8List();
}

void main() {
  testWidgets('pull away while trimming a clip slows the handle', (t) async {
    final doc = Sketch(width: 16, height: 16)..setVideoEdit(fixture());
    VideoEdit? result;
    await t.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              width: 300,
              child: ClipStrip(
                doc: doc,
                index: 0,
                enabled: true,
                preview: () {},
                commit: (edit, _) => result = edit,
              ),
            ),
          ),
        ),
      ),
    );
    final handle = find.byKey(const ValueKey('clip-end-clip-A'));
    final g = await t.startGesture(t.getCenter(handle));
    await g.moveBy(const Offset(30, 0));
    await t.pump();
    final coarse = doc.clipDraft!.edit.clips.first.durationUs;
    await g.moveBy(const Offset(0, -160));
    await g.moveBy(const Offset(60, 0));
    await g.up();
    await t.pumpAndSettle();
    expect(result!.clips.first.durationUs - coarse, closeTo(300000, 110000));
    expect(doc.clipDraft, isNull);
  });

  test('variable GIF frame steps survive saving and clamp to the source', () {
    final gif = VideoAsset('g', 'GIF', 'gif', 'g.gif', 800000,
        nativeMetadata: {'gifEndsUs': [20000, 700000, 800000]});
    final loaded = VideoAsset.fromJson(gif.json);
    expect(loaded.gifBoundary(30000, 0), 20000);
    expect(loaded.gifBoundary(700000, -1), 20000);
    expect(loaded.gifBoundary(20000, 1), 700000);
    expect(loaded.gifBoundary(800000, 1), 800000);
  });

  test('dragging against the prior clip keeps the existing crossfade', () {
    final edit = fixture();
    expect(edit.placeAt(1, 0), same(edit));
  });

  test('a drawing lead-in, movable clip and drawn ending survive undo and reopening', () async {
    final doc = Sketch(width: 32, height: 32)..setFps(10)..addFrame();
    final film = VideoAsset('film','Movie','video','sample.mp4',1000000);
    final track = VideoEdit({'film':film},[VideoClip('part','film','Movie',0,1000000)]);
    doc.setVideoEdit(track.placeAt(0, 200000));
    expect(doc.videoEdit!.samples(199999),isEmpty);
    expect(doc.videoEdit!.samples(200000).single.localUs,0);
    expect(doc.appendMediaDrawing(),isTrue);
    expect(doc.videoPositionUs,1200000);
    expect(doc.mediaDrawingActive,isTrue);
    expect(doc.videoEdit!.samples(1200000),isEmpty);
    expect(doc.videoEdit!.durationUs,1300000);
    doc.undo();
    expect(doc.videoEdit!.durationUs,1200000);
    doc.redo();
    doc.setVideoEdit(doc.videoEdit!.placeAt(0, 100000));
    expect(doc.videoEdit!.durationUs,1300000);
    expect(doc.videoEdit!.samples(1150000),isEmpty);
    final dir=Directory.systemTemp.createTempSync('clip-gap');
    addTearDown(()=>dir.deleteSync(recursive:true));
    final store=SketchStore(File('${dir.path}/sketch.bin'));
    await store.save(doc);
    final restored=Sketch();
    await store.open(restored);
    expect(restored.videoEdit!.startUs(0),100000);
    expect(restored.videoEdit!.durationUs,1300000);
    expect(restored.drawingFrameAtUs(1200000),2);
    expect(timelineSource(restored, project: dir, timing: VideoExportTiming.drawing).count,13);
  });
  test(
    'held stills and empty gaps reuse the preview while changed media redraws',
    () {
      final photo = VideoAsset('p', 'Photo', 'image', 'photo.png', 1000000);
      final clip = VideoClip(
        'a',
        'p',
        'Actor',
        0,
        1000000,
        keys: const [
          ClipKey(0, ClipPose(x: -.5), ClipEasing.hold),
          ClipKey(500000, ClipPose()),
          ClipKey(750000, ClipPose(x: .5)),
        ],
      );
      final edit = VideoEdit(
        {'p': photo},
        [clip],
        overlayStarts: {'a': 250000},
      );
      expect(edit.sameStillFrame(0, 249999), isTrue);
      expect(edit.sameStillFrame(249999, 250000), isFalse);
      expect(edit.sameStillFrame(250000, 749999), isTrue);
      expect(edit.sameStillFrame(749999, 750000), isFalse);
      expect(edit.sameStillFrame(750000, 800000), isFalse);
      expect(edit.sameStillFrame(1100000, 1000000), isTrue);
      final sequence = VideoEdit(
        {'p': photo},
        [
          VideoClip('a', 'p', 'First', 0, 1000000),
          VideoClip('b', 'p', 'Second', 0, 1000000, transitionUs: 200000),
        ],
      );
      expect(sequence.sameStillFrame(850000, 900000), isFalse);
      for (final kind in ['video', 'gif']) {
        final movie = VideoAsset('v', 'Moving', kind, 'v.bin', 1000000);
        expect(
          VideoEdit(
            {'v': movie},
            [VideoClip('c', 'v', 'Clip', 0, 1000000)],
          ).sameStillFrame(0, 100),
          isFalse,
        );
      }
    },
  );

  test(
    'timed overlays composite in layer order, split independently and survive gaps and undo',
    () async {
      final dir = Directory.systemTemp.createTempSync('layered-clip');
      addTearDown(() => dir.deleteSync(recursive: true));
      final media = await Directory('${dir.path}/media').create();
      for (final (name, color) in [('red', 0xffff0000), ('blue', 0xff0000ff)]) {
        await File('${media.path}/$name.png').writeAsBytes(await solid(color));
      }
      final red = VideoAsset('red', 'Scene', 'image', 'red.png', 3000000);
      final blue = VideoAsset('blue', 'Actor', 'image', 'blue.png', 3000000);
      final base = VideoClip('b', 'red', 'Scene', 0, 1000000);
      final actor = VideoClip(
        'a',
        'blue',
        'Actor',
        0,
        2000000,
        keys: [
          const ClipKey(0, ClipPose(opacity: .5)),
          const ClipKey(1500000, ClipPose(opacity: .5)),
        ],
      );
      final edit = VideoEdit(
        {'red': red, 'blue': blue},
        [base, actor],
        overlayStarts: {'a': 500000},
      );
      final doc = Sketch(width: 8, height: 8)..setVideoEdit(edit);
      Future<List<int>> pixel(int time) async {
        final rgba = (await videoFrameRgba(doc, dir, time, 8, 8))!;
        return rgba.sublist(4 * 36, 4 * 37);
      }

      expect(await pixel(0), [255, 0, 0, 255]);
      final over = await pixel(600000);
      expect(over[0], closeTo(128, 2));
      expect(over[2], closeTo(127, 2));
      expect(over[3], 255);
      final solo = await pixel(1800000);
      expect(solo[0], 0);
      expect(solo[2], 255);
      expect(solo[3], closeTo(127, 2));
      final split = edit.split(1, 1000000, 'later');
      expect(split.startUs(2), 1500000);
      expect(
        split.clips[2].poseAt(20000).opacity,
        actor.poseAt(1020000).opacity,
      );
      final moved = split.moveOverlayTo(2, 3000000);
      doc.setVideoEdit(moved);
      expect(await pixel(2000000), [0, 0, 0, 0]);
      final restored = VideoEdit.fromJson(moved.json);
      expect(restored.durationUs, 4000000);
      expect(restored.samples(3500000).single.clip.id, 'later');
      doc.undo();
      expect(doc.videoEdit!.durationUs, 2500000);
      final only = edit.remove(0)!;
      expect(only.samples(0), isEmpty);
      expect(only.samples(500000).single.clip.id, 'a');
    },
  );
  test(
    'duplicating a sequence clip retains its source and keys and starts with a cut',
    () {
      final edit = fixture();
      final duplicate = edit.duplicate(1, 'copy');
      expect(duplicate.startUs(2), edit.durationUs);
      expect(duplicate.clips.last.transitionUs, 0);
      expect(duplicate.assets.keys, edit.assets.keys);
      final keyed = edit.duplicate(0, 'keyed');
      expect(keyed.clips[1].sourceInUs, edit.clips.first.sourceInUs);
      expect(keyed.clips[1].keys, edit.clips.first.keys);
    },
  );

  testWidgets('a successful seek clears the previous clip preview error', (t) async {
    const channel = MethodChannel('dev.tipstroke/media');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final red = await t.runAsync(() => solid(0xffff0000));
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'frame') return null;
      if (call.arguments['ms'] == 3000) throw PlatformException(code: 'decode');
      return red;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final doc = Sketch(width: 16, height: 16)..setVideoEdit(fixture());
    final playback = ClipPlayback();
    addTearDown(playback.dispose);
    await t.pumpWidget(MaterialApp(home: Builder(builder: (ctx) => Scaffold(
      body: TextButton(onPressed: () => showVideoPanel(
        ctx, doc, Directory.systemTemp, () {}, (_) {}, playback,
      ), child: const Text('Open')),
    ))));
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    final error = find.textContaining('Could not read video frame');
    expect(error, findsOneWidget);
    final slider = t.widget<Slider>(find.byType(Slider).first);
    slider.onChanged!(1000000);
    slider.onChangeEnd!(1000000);
    final preview = find.byType(RawImage).first;
    for (var i = 0; i < 80 && t.widget<RawImage>(preview).image == null; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump();
    }
    expect(t.widget<RawImage>(preview).image, isNotNull);
    expect(error, findsNothing);
  });

  testWidgets('scrubbing or tapping the clip preview pauses playback', (t) async {
    final dir = Directory.systemTemp.createTempSync('clip-preview-pause');
    addTearDown(() => dir.deleteSync(recursive: true));
    final media = Directory('${dir.path}/media')..createSync();
    await t.runAsync(() async =>
        File('${media.path}/photo.png').writeAsBytes(await solid(0xff22aa66)));
    final photo = VideoAsset('p', 'Photo', 'image', 'photo.png', 3000000);
    final doc = Sketch(width: 16, height: 16)..setVideoEdit(
      VideoEdit({'p': photo}, [VideoClip('c', 'p', 'Clip', 0, 3000000, keys: const [
        ClipKey(0, ClipPose(), ClipEasing.hold),
        ClipKey(2000000, ClipPose(x: .75)),
      ])]),
    );
    final photoFile = _CountedPhoto(File('${media.path}/photo.png'));
    doc.pendingVideoSources['photo.png'] = photoFile;
    final playback = ClipPlayback();
    addTearDown(playback.dispose);
    await t.pumpWidget(MaterialApp(home: Builder(builder: (ctx) => Scaffold(
      body: TextButton(onPressed: () => showVideoPanel(
        ctx, doc, dir, () {}, (_) {}, playback,
      ), child: const Text('Open')),
    ))));
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    for (var attempt = 0; attempt < 80 && t.widget<RawImage>(find.byType(RawImage).first).image == null; attempt++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump();
    }
    expect(t.widget<RawImage>(find.byType(RawImage).first).image, isNotNull);
    final reads = photoFile.reads;
    doc.seekVideo(2999999);
    await t.tap(find.byTooltip('Play video'));
    await t.pump();
    expect(doc.videoPositionUs, 0);
    await t.pump(const Duration(milliseconds: 34));
    expect(doc.videoPositionUs, 34000);
    final slider = find.byType(Slider).first;
    await t.tapAt(t.getCenter(slider));
    await t.pump();
    final chosen = doc.videoPositionUs;
    expect(chosen, closeTo(1500000, 5000));
    expect(find.byTooltip('Play video'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 200));
    expect(doc.videoPositionUs, chosen);
    expect(photoFile.reads, reads, reason: 'The still photo has the same pose at both times.');
    final preview = find.byType(RawImage).first;
    final beforeMove = t.widget<RawImage>(preview).image!;
    final scrub = t.widget<Slider>(slider);
    scrub.onChanged!(2500000);
    scrub.onChangeEnd!(2500000);
    for (var i = 0; i < 80 && identical(t.widget<RawImage>(preview).image, beforeMove); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump();
    }
    final afterMove = t.widget<RawImage>(preview).image!;
    expect(afterMove, isNot(same(beforeMove)));
    final pixels = await t.runAsync(() => afterMove.toByteData(format: ui.ImageByteFormat.rawRgba));
    expect(pixels!.getUint8(3), 0, reason: 'The translated photo has left the top-left corner.');
    expect(photoFile.reads, reads, reason: 'A new pose uses the same decoded source photo.');
    await t.tap(find.byTooltip('Play video'));
    await t.pump();
    await t.tap(find.byType(RawImage).first);
    await t.pump();
    expect(find.byTooltip('Play video'), findsOneWidget);
  });

  testWidgets(
    'a long sequence builds visible clips and accepts an exact crossfade',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('many-clips');
      addTearDown(() => dir.deleteSync(recursive: true));
      final media = Directory('${dir.path}/media')..createSync();
      await t.runAsync(
        () async => File(
          '${media.path}/actor.png',
        ).writeAsBytes(await solid(0xff229944)),
      );
      final asset = VideoAsset('p', 'Photo', 'image', 'actor.png', 1000000);
      final doc = Sketch(width: 16, height: 16)
        ..setVideoEdit(
          VideoEdit(
            {'p': asset},
            [
              for (int i = 0; i < 300; i++)
                VideoClip('c$i', 'p', 'Clip $i', 0, 1000000, keys: [
                  if (i == 0)
                    for (int tick = -1; tick <= 100; tick++)
                      ClipKey(tick * 10000, const ClipPose()),
                ]),
            ],
          ),
        );
      final playback = ClipPlayback();
      addTearDown(playback.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showVideoPanel(ctx, doc, dir, () {}, (_) {}, playback),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      expect(
        find.byType(ChoiceChip, skipOffstage: false).evaluate().length,
        lessThan(40),
      );
      final keyStrip = find.byKey(const ValueKey('transform-keys-c0'));
      final vertical = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ).last;
      await t.scrollUntilVisible(keyStrip, 240, scrollable: vertical);
      await t.pumpAndSettle();
      expect(find.text('Key 0.00 s'), findsOneWidget);
      expect(find.text('Key -0.01 s'), findsNothing);
      expect(find.byType(ActionChip).evaluate().length, lessThan(40));
      final scroll = find.descendant(of: keyStrip, matching: find.byType(Scrollable));
      await t.scrollUntilVisible(find.text('Key 0.99 s'), 650, scrollable: scroll);
      await t.pumpAndSettle();
      expect(find.text('Key 1.00 s'), findsNothing);
      await t.tap(find.text('Key 0.99 s'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      expect(doc.videoPositionUs, 990000);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('2. Clip 1'), -240, scrollable: vertical);
      await t.tap(find.text('2. Clip 1'));
      await t.pump();
      await t.ensureVisible(find.text('Crossfade 0.00 s'));
      await t.tap(find.text('Crossfade 0.00 s'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField), '0.500001');
      await t.pump();
      expect(
        t
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.check))
            .onPressed,
        isNull,
      );
      await t.enterText(find.byType(TextFormField), '0.123456');
      await t.pump();
      await t.tap(find.byTooltip('Apply transition'));
      await t.pumpAndSettle();
      expect(doc.videoEdit!.clips[1].transitionUs, 123456);
      expect(doc.videoEdit!.startUs(1), 876544);
    },
  );

  for (final overlay in [true, false]) {
    testWidgets(
      'placing an actor keeps lower and upper media stationary during a drag (overlay: $overlay)',
      (t) async {
        await t.binding.setSurfaceSize(const Size(620, 1080));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final dir = Directory.systemTemp.createTempSync('placement-stack');
        addTearDown(() => dir.deleteSync(recursive: true));
        final media = Directory('${dir.path}/media')..createSync();
        final assets = <String, VideoAsset>{};
        final clips = <VideoClip>[];
        for (final (name, color) in [
          ('scene', 0xff0000ff),
          ('actor', 0xff00ff00),
          ('foreground', 0xffff0000),
        ]) {
          await t.runAsync(
            () async => File(
              '${media.path}/$name.png',
            ).writeAsBytes(await solid(color)),
          );
          assets[name] = VideoAsset(name, name, 'image', '$name.png', 1000000);
          clips.add(
            VideoClip(
              name,
              name,
              name,
              0,
              1000000,
              keys: !overlay && name == 'foreground'
                  ? const [ClipKey(0, ClipPose(scale: .5))]
                  : const [],
              transitionUs: !overlay && name == 'actor' ? 500000 : 0,
            ),
          );
        }
        final doc = Sketch(width: 32, height: 32)
          ..setVideoEdit(
            VideoEdit(
              assets,
              clips,
              overlayStarts: {if (overlay) 'actor': 0, 'foreground': 0},
            ),
          );
        doc.seekVideo(overlay ? 0 : 750000);
        doc
          ..tool = DrawingTool.pen
          ..size = 6
          ..color = 0xffaa33cc
          ..start(const Offset(16, 16), 1, 0, 0)
          ..finish();
        final playback = ClipPlayback();
        addTearDown(playback.dispose);
        await t.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: TextButton(
                  onPressed: () => showVideoPanel(
                    ctx,
                    doc,
                    dir,
                    () {},
                    (_) {},
                    playback,
                    clipId: 'actor',
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('Open'));
        await t.pumpAndSettle();
        final key = find.text('Set transform key');
        await t.ensureVisible(key);
        await t.tap(key);
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        if (!overlay) {
          final composite = find.byKey(const ValueKey('placement-composed'));
          Future<ByteData?> read() async {
            if (composite.evaluate().isEmpty) return null;
            return t.runAsync<ByteData?>(
              () => t
                  .widget<RawImage>(composite)
                  .image!
                  .toByteData(format: ui.ImageByteFormat.rawStraightRgba),
            );
          }

          Future<void> cycle() async {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await t.pump();
          }

          for (var i = 0; i < 80 && composite.evaluate().isEmpty; i++) {
            await cycle();
          }
          final initial = (await read())!;
          // A half-blue, half-green crossfade stays opaque over the white paper.
          expect(initial.getUint8(0), lessThan(3));
          expect(initial.getUint8(1), closeTo(128, 1));
          expect(initial.getUint8(2), closeTo(128, 1));
          expect(initial.getUint8(3), 255);
          final center = 4 * (16 * 32 + 16);
          expect(initial.getUint32(center), 0xaa33ccff);
          await t.drag(
            find.byKey(const ValueKey('clip-placement-pad')),
            const Offset(34, 0),
          );
          for (var i = 0; i < 80 && (await read())!.getUint8(0) < 100; i++) {
            await cycle();
          }
          final moved = (await read())!;
          expect(moved.getUint8(0), closeTo(128, 1));
          expect(moved.getUint8(2), 255);
          expect(moved.getUint32(center), 0xaa33ccff);
          await t.tap(find.text('Cancel'));
          await t.pumpAndSettle();
          expect(doc.videoEdit!.clips[1].keys, isEmpty);
          return;
        }
        final lower = find.byKey(const ValueKey('placement-behind'));
        final upper = find.byKey(const ValueKey('placement-in-front'));
        for (
          var i = 0;
          i < 80 && (lower.evaluate().isEmpty || upper.evaluate().isEmpty);
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump();
        }
        final back = t.widget<RawImage>(lower).image!;
        final front = t.widget<RawImage>(upper).image!;
        Future<List<int>> pixel(ui.Image image, [int x = 0, int y = 0]) async {
          final rgba = await image.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          );
          final offset = 4 * (y * image.width + x);
          return rgba!.buffer.asUint8List().sublist(offset, offset + 4);
        }

        expect(await t.runAsync(() => pixel(back)), [0, 0, 255, 255]);
        final moving = find.descendant(
          of: find.byKey(const ValueKey('clip-placement-pad')),
          matching: find.byType(Opacity),
        );
        expect(t.widget<Opacity>(moving).opacity, 1);
        expect(await t.runAsync(() => pixel(front)), [255, 0, 0, 255]);
        expect(await t.runAsync(() => pixel(front, 16, 16)), [
          170,
          51,
          204,
          255,
        ]);
        await t.drag(
          find.byKey(const ValueKey('clip-placement-pad')),
          const Offset(34, 0),
        );
        await t.pump();
        expect(t.widget<RawImage>(lower).image, same(back));
        expect(t.widget<RawImage>(upper).image, same(front));
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect(doc.videoEdit!.clips[1].keys, isEmpty);
      },
    );
  }
  testWidgets('a split requires the playhead inside the selected overlay', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(620, 960));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final dir = Directory.systemTemp.createTempSync('overlay-split');
    addTearDown(() => dir.deleteSync(recursive: true));
    final media = Directory('${dir.path}/media')..createSync();
    await t.runAsync(
      () async =>
          File('${media.path}/actor.png').writeAsBytes(await solid(0xff229944)),
    );
    final asset = VideoAsset('p', 'Photo', 'image', 'actor.png', 1000000);
    final doc = Sketch(width: 32, height: 32)
      ..setVideoEdit(
        VideoEdit(
          {'p': asset},
          [
            VideoClip('scene', 'p', 'Scene', 0, 1000000),
            VideoClip('actor', 'p', 'Actor', 0, 300000),
          ],
          overlayStarts: {'actor': 200000},
        ),
      );
    final playback = ClipPlayback();
    addTearDown(playback.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () => showVideoPanel(
                ctx,
                doc,
                dir,
                () {},
                (_) {},
                playback,
                clipId: 'actor',
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    TextButton button(String text) =>
        t.widget(find.widgetWithText(TextButton, text));
    for (final position in [100000, 500000, 700000]) {
      t.widget<Slider>(find.byType(Slider).first).onChanged!(
        position.toDouble(),
      );
      await t.pump();
      expect(button('Split here').onPressed, isNull);
      expect(button('Set transform key').onPressed, isNull);
      expect(button('Remove key').onPressed, isNull);
    }
    await t.ensureVisible(find.text('Go to clip'));
    await t.tap(find.text('Go to clip'));
    await t.pump();
    expect(doc.videoPositionUs, 200000);
    expect(button('Split here').onPressed, isNull);
    t.widget<Slider>(find.byType(Slider).first).onChanged!(350000);
    await t.pump();
    await t.ensureVisible(find.text('Split here'));
    await t.tap(find.text('Split here'));
    await t.pump();
    final edit = doc.videoEdit!;
    expect(edit.clips.map((c) => c.durationUs), [1000000, 150000, 150000]);
    expect(edit.startUs(2), 350000);
    expect(doc.videoPositionUs, 350000);
    t.widget<Slider>(find.byType(Slider).first).onChanged!(400000);
    await t.pump();
    await t.ensureVisible(find.text('3. Actor'));
    await t.tap(find.text('3. Actor'));
    await t.pump();
    expect(doc.videoPositionUs, 400000);
    await t.tap(find.text('2. Actor'));
    await t.pump();
    expect(doc.videoPositionUs, 200000);
    await t.tap(find.text('3. Actor'));
    await t.pump();
    expect(doc.videoPositionUs, 350000);
    t.widget<Slider>(find.byType(Slider).first).onChanged!(400000);
    await t.pump();
    for (final index in [1, 2]) {
      final arrange = find.byTooltip('Arrange overlays');
      await t.ensureVisible(arrange);
      await t.tap(arrange);
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      await dragRow(t, 0, 1);
      await t.tap(find.byTooltip('Save order'));
      await t.pumpAndSettle();
      expect(doc.videoEdit!.clips[index].id, edit.clips.last.id);
      expect(doc.videoPositionUs, 400000);
      expect(doc.videoEdit!.startUs(index), 350000);
    }

    Future<void> durationDialog() async {
      await t.ensureVisible(find.text('Image duration'));
      await t.tap(find.text('Image duration'));
      await t.pumpAndSettle();
    }

    final beforeTrim = doc.videoEdit;
    await durationDialog();
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    expect(doc.videoEdit, same(beforeTrim));
    await durationDialog();
    await t.enterText(find.byType(TextField).first, '0.6');
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    expect(doc.videoPositionUs, 650000);
    expect(doc.videoEdit!.startUs(2), 600000);
    doc.undo();
    expect(doc.videoEdit, same(beforeTrim));
    expect(doc.videoPositionUs, 400000);
    doc.redo();
    expect(doc.videoPositionUs, 650000);
    await t.ensureVisible(find.byTooltip('Duplicate clip'));
    await t.tap(find.byTooltip('Duplicate clip'));
    await t.pump();
    expect(doc.videoEdit!.assets.length, 1);
    expect(doc.videoEdit!.startUs(3), 600000);
    expect(doc.videoEdit!.clips[3].id, isNot(doc.videoEdit!.clips[2].id));
    expect(doc.videoPositionUs, 650000);
    await t.ensureVisible(find.byTooltip('Go to clip time'));
    await t.tap(find.byTooltip('Go to clip time'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), '0.15');
    await t.pump();
    expect(
      t
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.check))
          .onPressed,
      isNull,
    );
    await t.enterText(find.byType(TextFormField), '0.012345');
    await t.pump();
    await t.tap(find.byTooltip('Seek'));
    await t.pumpAndSettle();
    expect(doc.videoPositionUs, 612345);
    await t.ensureVisible(find.byTooltip('Undo clip edit'));
    await t.tap(find.byTooltip('Undo clip edit'));
    await t.pump();
    expect(doc.videoEdit!.clips.length, 3);
    await t.tap(find.byTooltip('Redo clip edit'));
    await t.pump();
    expect(doc.videoEdit!.clips.length, 4);
  });
  testWidgets(
    'a PNG clip moves under the finger at the playhead and Cancel preserves its previous pose',
    (t) async {
      await t.binding.setSurfaceSize(const Size(620, 960));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final dir = Directory.systemTemp.createTempSync('clip-pose');
      addTearDown(() => dir.deleteSync(recursive: true));
      final media = Directory('${dir.path}/media')..createSync();
      await t.runAsync(
        () async => File(
          '${media.path}/actor.png',
        ).writeAsBytes(await solid(0xff229944)),
      );
      const duration = 20 * 60 * 1000000;
      final asset = VideoAsset('png', 'Actor', 'image', 'actor.png', duration);
      final doc = Sketch(width: 256, height: 128)
        ..setVideoEdit(
          VideoEdit(
            {'png': asset},
            [
              VideoClip(
                'c',
                'png',
                'Actor',
                0,
                duration,
                keys: [const ClipKey(0, ClipPose(x: -.25))],
              ),
            ],
          ),
        )
        ..seekVideo(duration ~/ 2);
      final playback = ClipPlayback();
      addTearDown(playback.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showVideoPanel(ctx, doc, dir, () {}, (_) {}, playback),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      final edit = find.text('Set transform key');
      Future<void> move() async {
        await t.ensureVisible(edit);
        await t.tap(edit);
        await t.pump();
        await t.pump(const Duration(milliseconds: 250));
        final pad = find.byKey(const ValueKey('clip-placement-pad'));
        for (
          int i = 0;
          i < 80 &&
              find
                  .descendant(of: pad, matching: find.byType(RawImage))
                  .evaluate()
                  .isEmpty;
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump();
        }
        expect(
          find.descendant(of: pad, matching: find.byType(RawImage)),
          findsOneWidget,
        );
        await t.drag(pad, const Offset(75, 0));
        await t.pump();
      }

      await move();
      final pad = find.byKey(const ValueKey('clip-placement-pad'));
      final compactWidth = t.getSize(pad).width;
      await t.tap(find.byTooltip('Expand placement canvas'));
      await t.pumpAndSettle();
      expect(t.getSize(pad).width, greaterThan(compactWidth));
      await t.tap(find.byTooltip('Preview composed frame'));
      await t.pump();
      for (var i = 0; i < 160 && find.byType(Image).evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await t.pump();
      }
      expect(find.byType(Image), findsOneWidget);
      expect(doc.videoEdit!.clips.single.keys, hasLength(1));
      await t.tap(find.byTooltip('Back to placement'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(doc.videoEdit!.clips.single.keys, hasLength(1));
      await move();
      await t.tap(find.text('Set key'));
      await t.pumpAndSettle();
      final clip = doc.videoEdit!.clips.single;
      expect(clip.keys.map((k) => k.timeUs), [0, duration ~/ 2]);
      expect(clip.keys.last.pose.x, greaterThan(clip.keys.first.pose.x + .1));
      expect(
        clip.poseAt(duration ~/ 4).x,
        closeTo((clip.keys.first.pose.x + clip.keys.last.pose.x) / 2, .00001),
      );
      final firstKey = find.text('Key 0.00 s');
      await t.ensureVisible(firstKey);
      await t.tap(firstKey);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(doc.videoPositionUs, 0);
      expect(find.byKey(const ValueKey('clip-placement-pad')), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(doc.videoEdit!.clips.single, same(clip));
      final durationButton = find.text('Image duration');
      await t.ensureVisible(durationButton);
      await t.tap(durationButton);
      await t.pumpAndSettle();
      final field = find.widgetWithText(TextField, 'Visible for (seconds)');
      await t.enterText(field, '0');
      await t.tap(find.text('Apply'));
      await t.pump();
      expect(doc.videoEdit!.durationUs, duration);
      await t.enterText(field, '601.5');
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(doc.videoEdit!.durationUs, 601500000);
      expect(doc.videoEdit!.clips.single.keys.map((k) => k.timeUs), [
        0,
        duration ~/ 2,
      ]);
      expect(doc.frameCount, 1);
      expect(doc.videoEdit!.assets, hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Layers positions a sequence clip on the current rotated canvas and commits once',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('inline-media');
      addTearDown(() => dir.deleteSync(recursive: true));
      final photo = File('${dir.path}/actor.png');
      await t.runAsync(() async => photo.writeAsBytes(await solid(0xff1368af)));
      final doc = Sketch(width: 128, height: 64)
        ..galleryRotationQuarterTurns = 1;
      final asset = VideoAsset('p', 'Actor', 'image', 'actor.png', 1000000);
      doc.setVideoEdit(
        VideoEdit({'p': asset}, [VideoClip('c', 'p', 'Actor', 0, 1000000)]),
      );
      doc.seekVideo(500000);
      doc.pendingVideoSources['actor.png'] = photo;
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final live = view.paper.widget.doc as Sketch;
      final old = live.videoEdit;
      final center = view.screen(64, 32);
      final right = view.screen(80, 32) - center;
      final pad = find.byKey(const ValueKey('clip-placement-pad'));
      Future<void> start() async {
        await t.tap(find.byTooltip('Layers'));
        await t.pumpAndSettle();
        final move = find.byTooltip('Transform Actor');
        await t.ensureVisible(move);
        await t.tap(move);
        await t.pump(const Duration(milliseconds: 350));
        final image = find.descendant(of: pad, matching: find.byType(RawImage));
        for (var i = 0; i < 80 && image.evaluate().isEmpty; i++) {
          await view.cycle();
        }
        expect(image, findsWidgets);
        expect(
          find.byKey(const ValueKey('canvas-clip-placement')),
          findsOneWidget,
        );
        expect((t.getCenter(pad) - center).distance, lessThan(.1));
        await t.dragFrom(center, right);
        await t.pump();
        expect(live.videoEdit, same(old));
      }

      await start();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(pad, findsNothing);
      expect(live.videoEdit, same(old));
      await start();
      await t.tap(find.byTooltip('Pan and zoom canvas'));
      await t.pump();
      final first = await t.startGesture(
        center - const Offset(30, 0),
        pointer: 5,
      );
      final second = await t.startGesture(
        center + const Offset(30, 0),
        pointer: 6,
      );
      await first.moveBy(const Offset(-35, 18));
      await second.moveBy(const Offset(35, 18));
      await first.up();
      await second.up();
      await t.pump();
      expect(view.paper.zoom as double, greaterThan(1.3));
      expect(live.videoEdit, same(old));
      final fixed = await t.startGesture(center - const Offset(90, 0));
      final moving = await t.startGesture(center + const Offset(90, 0));
      await moving.moveBy(const Offset(-110, 0), timeStamp: const Duration(milliseconds: 60));
      await moving.up(timeStamp: const Duration(milliseconds: 80));
      await fixed.up(timeStamp: const Duration(milliseconds: 90));
      await t.pumpAndSettle();
      expect(view.paper.zoom, 1);
      expect(view.paper.pan, Offset.zero);
      await t.tap(find.byTooltip('Move clip'));
      await t.pump();
      await t.tap(find.text('Set key'));
      await t.pumpAndSettle();
      final key = live.videoEdit!.clips.single.keys.single;
      expect(key.timeUs, 500000);
      expect(key.pose.x, closeTo(.125, .02));
      expect(key.pose.y, closeTo(0, .02));
      live.undo();
      expect(live.videoEdit!.clips.single.keys, isEmpty);
      for (var i = 0; i < 10; i++) {
        await view.cycle();
      }
    },
  );

  for (final kind in ['image', 'video']) {
    testWidgets('a split $kind actor covers lower onion skins and exports without ghosts', (t) async {
      final dir = Directory.systemTemp.createTempSync('split-actor-onions');
      addTearDown(() => dir.deleteSync(recursive: true));
      final filename = kind == 'image' ? 'actor.png' : 'actor.mp4';
      final file = File('${dir.path}/$filename');
      final bytes = (await t.runAsync(() => solid(0xff1368af)))!;
      await t.runAsync(() => file.writeAsBytes(bytes));
      final decoded = <int>[];
      if (kind == 'video') {
        const channel = MethodChannel('dev.tipstroke/media');
        final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method != 'frame') return null;
          decoded.add(call.arguments['ms'] as int);
          return bytes;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      }
      final doc = Sketch(width: 32, height: 32)..setFps(2);
      void dot(double x) {
        doc
          ..tool = DrawingTool.pen
          ..size = 5
          ..color = 0xff111111
          ..start(Offset(x, 16), 1, 0, 0)
          ..finish();
      }
      dot(8);
      final lowerId = doc.layerId(0);
      doc.addLayer();
      dot(24);
      doc.addFrame();
      final asset = VideoAsset('p', 'Actor', kind, filename, 1000000);
      final actor = VideoClip('c', 'p', 'Actor', 0, 1000000, abovePaintLayer: lowerId);
      final edit = VideoEdit({'p': asset}, [actor], overlayStarts: {'c': 0});
      doc.setVideoEdit(edit.split(0, 500000, 'second'));
      doc.pendingVideoSources[filename] = file;
      doc.seekVideo(750000);
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final paper = view.paper;
      final live = paper.widget.doc as Sketch;
      expect(live.selectedFrame, 1);
      expect(live.videoEdit!.samples(live.videoPositionUs).single.clip.id, 'second');
      for (var i = 0; i < 80 && live.previewMediaAbove.isEmpty; i++) {
        await view.cycle();
      }
      expect(live.previewMediaAbove.keys, [lowerId]);
      if (kind == 'video') expect(decoded, contains(750));
      live.setOnionPreview(true);
      final pixels = await view.pixels();
      int displayed(int x) {
        final point = view.screen(x + .5, 16.5);
        return pixels(point.dx.round(), point.dy.round());
      }
      expect(displayed(8), 0x1368afff);
      final tint = displayed(24);
      final ghost = Sketch.blend(0xff1368af, 0xffef626c, .3);
      for (final shift in [0, 8, 16]) {
        expect((tint >> (shift + 8)) & 255, closeTo((ghost >> shift) & 255, 1));
      }
      expect(tint & 255, 255);
      final source = timelineSource(live, project: live.videoDirectory!);
      final frame = await t.runAsync(() => source.renderVideo!(source.count - 1, 32, 32));
      final output = ByteData.sublistView(frame!);
      for (final x in [8, 24]) {
        expect(output.getUint32((16 * 32 + x) * 4), 0x1368afff);
      }
    });
  }

  testWidgets(
    'canvas and eyedropper agree when an actor sits between two paint layers',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('layered-actor');
      addTearDown(() => dir.deleteSync(recursive: true));
      final photo = File('${dir.path}/actor.png');
      await t.runAsync(() async => photo.writeAsBytes(await solid(0xff1368af)));
      final doc = Sketch(width: 32, height: 32)..setBackground(0xff654321, .5);
      void paint(int x, int color) {
        doc
          ..tool = DrawingTool.pen
          ..size = 5
          ..color = color
          ..start(Offset(x.toDouble(), 16), 1, 0, 0)
          ..finish();
      }

      paint(8, 0xffff0000);
      final lowerId = doc.layerId(0);
      doc.addLayer();
      paint(24, 0xff00ff00);
      final asset = VideoAsset('p', 'Actor', 'image', 'actor.png', 1000000);
      final actor = VideoClip(
        'c',
        'p',
        'Actor',
        0,
        1000000,
        abovePaintLayer: lowerId,
      );
      doc.setVideoEdit(
        VideoEdit({'p': asset}, [actor], overlayStarts: {'c': 0}),
      );
      doc.pendingVideoSources['actor.png'] = photo;
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final live = view.paper.widget.doc as Sketch;
      for (var i = 0; i < 80 && live.previewMediaAbove.isEmpty; i++)
        await view.cycle();
      expect(live.previewMediaAbove.keys, [lowerId]);
      final pixels = await view.pixels();
      for (final (x, argb, rgba) in [
        (8, 0xff1368af, 0x1368afff),
        (24, 0xff00ff00, 0x00ff00ff),
      ]) {
        expect(live.compositePixel(x, 16), argb);
        final center = view.screen(x + .5, 16.5);
        expect(pixels(center.dx.round(), center.dy.round()), rgba);
      }
      await t.tap(find.byTooltip('Layers'));
      await t.pumpAndSettle();
      final move = find.byTooltip('Transform Actor');
      await t.ensureVisible(move);
      await t.tap(move);
      await t.pump(const Duration(milliseconds: 350));
      final lower = find.byKey(const ValueKey('placement-behind'));
      for (var i = 0; i < 80 && lower.evaluate().isEmpty; i++) {
        await view.cycle();
      }
      final background = t.widget<RawImage>(lower).image!;
      final rgba = await t.runAsync(
        () => background.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
      );
      expect(rgba!.getUint8(3), 128);
      final paperBox = find
          .ancestor(of: lower, matching: find.byType(ColoredBox))
          .first;
      expect(t.widget<ColoredBox>(paperBox).color.a, 0);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      live.setBackground(0xffffffff, 1);
      live.setLayerBlendMode(1, LayerBlendMode.multiply);
      final shift = view.screen(0, 0) - view.screen(18, 0);
      final original = live.videoEdit;
      await t.tap(find.byTooltip('Layers'));
      await t.pumpAndSettle();
      await t.ensureVisible(move);
      await t.tap(move);
      await t.pump(const Duration(milliseconds: 350));
      final composed = find.byKey(const ValueKey('placement-composed'));
      Future<int?> sample() async {
        if (composed.evaluate().isEmpty) return null;
        final im = t.widget<RawImage>(composed).image!;
        final bytes = await t.runAsync(
          () => im.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
        );
        return bytes!.getUint32((16 * im.width + 24) * 4);
      }

      for (var i = 0; i < 80 && composed.evaluate().isEmpty; i++) {
        await view.cycle();
      }
      expect(await sample(), 0x006800ff);
      await t.drag(find.byKey(const ValueKey('clip-placement-pad')), shift);
      for (var i = 0; i < 80 && await sample() != 0x00ff00ff; i++) {
        await view.cycle();
      }
      expect(await sample(), 0x00ff00ff);
      expect(live.videoEdit, same(original));
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(live.videoEdit, same(original));
    },
  );

  testWidgets(
    'a held photo keeps its decoded canvas image when the playhead moves',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('held-photo');
      addTearDown(() => dir.deleteSync(recursive: true));
      final photo = File('${dir.path}/actor.png');
      await tester.runAsync(
        () async => photo.writeAsBytes(await solid(0xff1368af)),
      );
      final asset = VideoAsset('p', 'Actor', 'image', 'actor.png', 1000000);
      final seed = Sketch(width: 32, height: 32)
        ..setVideoEdit(
          VideoEdit(
            {'p': asset},
            [VideoClip('c', 'p', 'Held pose', 0, 1200000000, keys: const [
              ClipKey(0, ClipPose(), ClipEasing.hold),
              ClipKey(1199500000, ClipPose(x: .75)),
            ])],
          ),
        );
      seed.pendingVideoSources['actor.png'] = photo;
      final view = CanvasSnapshot(tester);
      await view.open(seed);
      final paper = view.paper;
      for (var i = 0; i < 80 && paper.mediaImage == null; i++) {
        await view.cycle();
      }
      final first = paper.mediaImage;
      expect(first, isNotNull);
      final live = paper.widget.doc as Sketch;
      expect(live.previewBase!(16, 16), 0xff1368af);
      for (final time in [500000, 1199000000, 100000]) {
        live.seekVideo(time);
        paper.requestMedia();
        expect(paper.decodingMedia, false);
        expect(paper.mediaImage, same(first));
        expect(live.previewBase!(16, 16), 0xff1368af);
      }
      final counted = _CountedPhoto(photo);
      live.pendingVideoSources['actor.png'] = counted;
      Future<void> seekPose(int time) async {
        live.seekVideo(time);
        paper.requestMedia();
        for (var i = 0; i < 80 && paper.decodingMedia == true; i++) {
          await view.cycle();
        }
        expect(paper.decodingMedia, false);
      }

      await seekPose(1199500000);
      expect(live.previewBase!(0, 0), live.effectiveBackground);
      expect(counted.reads, 0);
      paper.didHaveMemoryPressure();
      await seekPose(0);
      expect(live.previewBase!(16, 16), 0xff1368af);
      expect(counted.reads, greaterThan(0));
    },
  );

  testWidgets(
    'floating canvas preview reuses moving photo pixels and releases them on memory pressure',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('floating-preview');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/actor.png');
      await t.runAsync(() async => file.writeAsBytes(await solid(0xff1368af)));
      final counted = _CountedPhoto(file);
      final doc = Sketch(width: 32, height: 32)..videoDirectory = dir;
      final asset = VideoAsset('p', 'Actor', 'image', 'actor.png', 1000000);
      final clip = VideoClip(
        'c',
        'p',
        'Actor',
        0,
        1000000,
        keys: const [
          ClipKey(0, ClipPose(scale: .5)),
          ClipKey(500000, ClipPose(x: .4, scale: .5)),
        ],
      );
      doc.setVideoEdit(VideoEdit({'p': asset}, [clip]));
      doc.pendingVideoSources['actor.png'] = counted;
      final changes = ValueNotifier(0);
      addTearDown(changes.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: CanvasPreview(doc: doc, changes: changes, onRemove: () {}),
        ),
      );
      ui.Image? shown;
      Future<void> waitForPose(int x) async {
        for (var i = 0; i < 80; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 4)),
          );
          await t.pump(const Duration(milliseconds: 16));
          final images = t.widgetList<RawImage>(find.byType(RawImage));
          if (images.isEmpty) continue;
          final image = images.first.image;
          if (image == null || identical(image, shown)) continue;
          final bytes = await t.runAsync(
            () => image.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
          );
          if (bytes!.getUint32((16 * 32 + x) * 4) == 0x1368afff) {
            shown = image;
            return;
          }
        }
        fail('The preview did not display the actor at x=$x.');
      }

      await waitForPose(10);
      final reads = counted.reads;
      expect(reads, greaterThan(0));
      doc.seekVideo(500000);
      changes.value++;
      await waitForPose(30);
      expect(counted.reads, reads);
      t.binding.handleMemoryPressure();
      doc.seekVideo(0);
      changes.value++;
      await waitForPose(10);
      expect(counted.reads, greaterThan(reads));
      final afterWarning = counted.reads;
      doc.setVideoEdit(
        VideoEdit(
          {'p': asset},
          [clip.placedAbove(doc.layerId(0))],
          overlayStarts: {'c': 0},
        ),
      );
      doc.seekVideo(500000);
      changes.value++;
      await waitForPose(30);
      expect(counted.reads, afterWarning);
    },
  );

  test(
    'motion export reuses a moving photo across frames at both paint depths',
    () async {
      final dir = Directory.systemTemp.createTempSync('export-photo-cache');
      addTearDown(() => dir.deleteSync(recursive: true));
      final photo = File('${dir.path}/actor.png');
      await photo.writeAsBytes(await solid(0xff1368af));
      final counted = _CountedPhoto(photo);
      final asset = VideoAsset('p', 'Actor', 'image', 'actor.png', 1000000);
      final clip = VideoClip(
        'c',
        'p',
        'Actor',
        0,
        1000000,
        keys: const [
          ClipKey(0, ClipPose(scale: .5)),
          ClipKey(500000, ClipPose(x: .4, scale: .5)),
        ],
      );
      for (final above in [false, true]) {
        final doc = Sketch(width: 32, height: 32)..setFps(12);
        doc.setVideoEdit(
          VideoEdit(
            {'p': asset},
            [above ? clip.placedAbove(doc.layerId(0)) : clip],
            overlayStarts: above ? {'c': 0} : {},
          ),
        );
        doc.pendingVideoSources['actor.png'] = counted;
        await withExportPhotoFrames((frames) async {
          final source = timelineSource(doc, project: dir, photoFrames: frames);
          final before = counted.reads;
          final first = await source.renderVideo!(0, 32, 32);
          final opened = counted.reads;
          final moved = await source.renderVideo!(6, 32, 32);
          expect(opened, greaterThan(before));
          expect(counted.reads, opened);
          int pixel(Uint8List bytes, int x) =>
              ByteData.sublistView(bytes).getUint32((16 * 32 + x) * 4);
          expect(pixel(first, 10), 0x1368afff);
          expect(pixel(moved, 30), 0x1368afff);
          expect(pixel(moved, 10), 0xffffffff);
        });
      }
    },
  );

  testWidgets(
    'a slow paused video seek never replaces the newer canvas frame',
    (tester) async {
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final requests = <int, Completer<Uint8List>>{};
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'frame') return null;
        final ms = call.arguments['ms'] as int;
        return (requests[ms] ??= Completer<Uint8List>()).future;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final doc = Sketch(width: 128, height: 128)..setVideoEdit(fixture());
      final view = CanvasSnapshot(tester);
      await view.open(doc);
      final paper = view.paper;
      final live = paper.widget.doc as Sketch;
      expect(requests, contains(3000));
      live.seekVideo(200000);
      paper.requestMedia();
      final red = (await tester.runAsync(() => solid(0xffff0000)))!;
      requests[3000]!.complete(red);
      for (var i = 0; i < 40 && !requests.containsKey(3200); i++) {
        await view.cycle();
      }
      expect(requests, contains(3200));
      expect(paper.mediaImage, isNull);
      expect(live.previewBase, isNull);
      requests[3200]!.complete(red);
      for (var i = 0; i < 40 && paper.mediaImage == null; i++) {
        await view.cycle();
      }
      expect(paper.mediaImage, isNotNull);
      expect(live.previewBase, isNotNull);
      live.seekVideo(300000);
      paper.requestMedia();
      requests[3300]!.completeError(PlatformException(code: 'decode'));
      for (var i = 0; i < 40 && paper.mediaError == null; i++) {
        await view.cycle();
      }
      expect(paper.mediaError, contains('decode'));
      expect(paper.mediaImage, isNull);
      expect(live.previewBase, isNull);
      live.seekVideo(400000);
      paper.requestMedia();
      requests[3400]!.complete(red);
      for (var i = 0; i < 40 && paper.mediaImage == null; i++) {
        await view.cycle();
      }
      expect(paper.mediaImage, isNotNull);
      expect(paper.mediaError, isNull);
    },
  );

  test(
    'video export samples the source or drawing rate and preserves its playhead',
    () async {
      final asset = VideoAsset(
        'v',
        'Video',
        'video',
        'v.mp4',
        2000000,
        nativeMetadata: {'frameRate': 59.94},
      );
      final doc = Sketch(width: 32, height: 32)
        ..setVideoEdit(
          VideoEdit({'v': asset}, [VideoClip('c', 'v', 'Clip', 0, 2000000)]),
        )
        ..setFps(12)
        ..seekVideo(500000);
      final project = Directory.systemTemp;
      final gif = timelineSource(doc, project: project);
      final video = timelineSource(
        doc,
        project: project,
        format: ClipFormat.mp4,
      );
      final drawing = timelineSource(
        doc,
        project: project,
        timing: VideoExportTiming.drawing,
      );
      expect((gif.fps, gif.count), (50, 100));
      expect((video.fps, video.count), (60, 120));
      expect((drawing.fps, drawing.count), (12, 24));
      expect((await video.frame(60)).videoPositionUs, 1000000);
      expect((await drawing.frame(12)).videoPositionUs, 1000000);
      expect(doc.videoPositionUs, 500000);

      doc.setPlaybackMode(PlaybackMode.pingPong);
      final reverse = timelineSource(doc, project: project, timing: VideoExportTiming.drawing);
      expect(reverse.count, 46);
      expect((await reverse.frame(23)).videoPositionUs, 1916667);
      expect((await reverse.frame(24)).videoPositionUs, 1833333);
      expect((await reverse.frame(45)).videoPositionUs, 83333);
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'source trim/split preserve the keyframe curve; ripple, timeline bounds and crossfade limits',
    () {
      final edit = fixture();
      expect(edit.durationUs, 7000000);
      final first = edit.clips.first;
      expect(first.poseAt(1000000).x, closeTo(-.34375, 1e-9));
      final trim = first.trim(4000000, 7000000);
      expect(trim.keys.first.timeUs, -1000000);
      expect(trim.poseAt(0).x, first.poseAt(1000000).x);
      final split = edit.split(0, 2000000, 'split');
      expect(split.clips.length, 3);
      expect(split.clips[1].sourceInUs, 5000000);
      expect(split.clips[1].poseAt(1000000).x, first.poseAt(3000000).x);
      expect(split.durationUs, edit.durationUs);
      expect(edit.startUs(1), 4000000);
      final mix = edit.samples(4500000);
      expect(mix.map((v) => v.opacity), [.5, .5]);
      expect(mix.map((v) => v.localUs), [4500000, 500000]);
      final reordered = edit.move(1, 0);
      expect(reordered.clips.first.transitionUs, 0);
      expect(reordered.clips.first.id, 'clip-B');
      expect(reordered.remove(1)!.remove(0), null);
      expect(() => first.trim(0, 20000000).trim(-1, 2), throwsFormatException);
    },
  );

  test(
    'split clips restore offscreen motion keys when extended after reopening',
    () {
      final edit = fixture();
      final original = edit.clips.first;
      var clip = original;
      for (var i = 1; i < 80; i++) {
        clip = clip.withKey(
          ClipKey(i * 50000, ClipPose(x: i / 100), ClipEasing.smooth),
        );
      }
      for (final cut in [2000000, 2025000]) {
        final split = edit.replace(0, clip).split(0, cut, 'later');
        final left = split.clips[0], right = split.clips[1];
        final reopened = VideoEdit.fromJson(split.json);
      for (final half in reopened.clips.take(2)) {
        final restored = half.trim(clip.sourceInUs, clip.sourceInUs + clip.durationUs);
        for (final key in clip.keys) {
          expect(restored.poseAt(key.timeUs).x, clip.poseAt(key.timeUs).x);
        }
      }
      for (final time in [
          0,
          cut - 1,
          cut,
          cut + 1,
          cut + 13000,
          clip.durationUs - 1,
        ]) {
          final pose = time < cut
              ? left.poseAt(time)
              : right.poseAt(time - cut);
          expect(pose.x, closeTo(clip.poseAt(time).x, 1e-10));
        }
      }
    },
  );

  test(
    'video track and playhead survive reopened sketch and incremental document',
    () async {
      final dir = Directory.systemTemp.createTempSync('tipstroke-clips');
      addTearDown(() => dir.deleteSync(recursive: true));
      final doc = Sketch(width: 16, height: 16)
        ..setVideoEdit(fixture())
        ..seekVideo(4500000);
      final store = SketchStore(File('${dir.path}/sketch.bin'));
      await store.save(doc);
      final opened = Sketch();
      expect(await store.open(opened), true);
      expect(opened.videoEdit!.json, doc.videoEdit!.json);
      expect(opened.videoPositionUs, 4500000);
      expect(opened.videoDirectory!.path, dir.path);
      final binary = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(binary.videoEdit!.durationUs, 7000000);
      doc.setVideoEdit(fixture().remove(0));
      doc.undo();
      expect(doc.videoPositionUs, 4500000);
      expect(doc.videoEdit!.clips.length, 2);
      expect(
        () => VideoAsset('asset', 'test', 'video', '../file.mp4', 50),
        throwsFormatException,
      );
    },
  );

  test(
    'real canvas compositor blends transformed overlapping clips and seeks source at native offset',
    () async {
      final redImage = await solid(0xffff0000),
          blueImage = await solid(0xff0000ff);
      final dir = Directory.systemTemp.createTempSync('tipstroke-video-render');
      addTearDown(() => dir.deleteSync(recursive: true));
      final media = await Directory('${dir.path}/media').create();
      await File('${media.path}/blue.png').writeAsBytes(blueImage);
      final positions = <int>[];
      const platform = MethodChannel('dev.tipstroke/media');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(platform, (call) async {
            positions.add(call.arguments['ms'] as int);
            return redImage;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(platform, null),
      );
      final edit = fixture();
      final doc = Sketch(width: 8, height: 8)
        ..setVideoEdit(
          edit.replace(
            0,
            VideoClip('clip-A', 'red', 'Clip A', 3000000, 5000000),
          ),
        );
      final cache = ClipPlacementFrames();
      addTearDown(cache.dispose);
      final bytes = await videoFrameRgba(
        doc,
        dir,
        4500000,
        8,
        8,
        placementFrames: cache,
      );
      expect(positions, [7500]);
      final off = 4 * (4 * 8 + 4);
      expect(bytes![off], closeTo(128, 2));
      expect(bytes[off + 2], closeTo(128, 2));
      expect(bytes[off + 3], greaterThanOrEqualTo(253));
      final moved = doc.videoEdit!.replace(
        1,
        doc.videoEdit!.clips[1].withKey(const ClipKey(0, ClipPose(x: 2))),
      );
      doc.setVideoEdit(moved);
      final shifted = await videoFrameRgba(
        doc,
        dir,
        4500000,
        8,
        8,
        placementFrames: cache,
      );
      expect(shifted![off + 2], 0);
      expect(positions, [7500]);
      await videoFrameRgba(doc, dir, 4600000, 8, 8, placementFrames: cache);
      expect(positions, [7500, 7600]);
      final outside = await videoFrameRgba(doc, dir, 6000000, 8, 8);
      expect(outside!.every((v) => v == 0), true);
    },
  );
}
