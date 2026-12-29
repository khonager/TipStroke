import 'package:flutter/foundation.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/motion_export.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/soundtrack.dart';
import 'package:ink_lab/timeline_panel.dart';

TimedClip sound(String id, int at, {ClipMix mix = const ClipMix()}) =>
    TimedClip(
      VideoAsset('voice', 'Voice', 'audio', 'voice.wav', 1000000),
      VideoClip(id, 'voice', id, 0, 500000, mix: mix),
      at,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'voiceover survives frame extension, undo, reopening and project transfer',
    () async {
      final folder = Directory.systemTemp.createTempSync('voice-');
      addTearDown(() => folder.deleteSync(recursive: true));
      final dir = Directory('${folder.path}/media')..createSync();
      File('${dir.path}/voice.wav').writeAsBytesSync([1, 2, 3]);
      final doc = Sketch(width: 32, height: 32)
        ..videoDirectory = folder
        ..addFrame()
        ..setSounds([
          sound('one', 32000),
          sound('two', 42000, mix: const ClipMix(reverse: true, fadeIn: .1)),
        ]);
      doc.setExposure(8);
      expect(doc.sounds.first.start, 32000);
      final store = SketchStore(File('${folder.path}/sketch.bin'));
      doc.setSounds([]);
      doc.undo();
      expect(doc.sounds.length, 2);
      await store.save(doc);
      final copy = Sketch();
      await store.open(copy);
      expect(copy.sounds.last.start, 42000);
      expect(copy.sounds.last.clip.mix.reverse, isTrue);
      final file = File('${folder.path}/test.tipstroke');
      writeNativePackages(file, [
        (name: 'Voice', drawing: doc.snapshotForDisk()),
      ]);
      await openNativePackage(
        file,
        persist: (items) async {
          final restored = items.single.sketch;
          expect(restored.sounds.first.start, 32000);
          expect(restored.pendingVideoSources['voice.wav']!.readAsBytesSync(), [
            1,
            2,
            3,
          ]);
        },
      );
    },
  );
  test('real waveform, overlapping clips, video sound and MP4 mux', () async {
    final root = Directory.systemTemp.createTempSync('mix-');
    addTearDown(() => root.deleteSync(recursive: true));
    final dir = Directory('${root.path}/media')..createSync();
    final file = File('${dir.path}/voice.wav');
    final result = await Process.run('ffmpeg', [
      '-v',
      'error',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:duration=1',
      file.path,
    ]);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    expect(await audioDuration(file), 1000000);
    expect(await waveform(file, 1000000), contains(greaterThan(0)));
    final doc = Sketch(width: 32, height: 32)
      ..videoDirectory = root
      ..setFps(4)
      ..addFrame()
      ..addFrame()
      ..addFrame()
      ..setSounds([
        sound('one', 0),
        sound(
          'two',
          100000,
          mix: const ClipMix(reverse: true, speed: 1.5, fadeOut: .2),
        ),
      ]);
    final out = File('${dir.path}/out.mp4');
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await writeClipMp4(out, timelineSource(doc, format: ClipFormat.mp4));
    expect(await audioDuration(out), closeTo(1000000, 50000));
    final asset = VideoAsset('v', 'Movie', 'video', 'out.mp4', 1000000);
    doc.setVideoEdit(
      VideoEdit({'v': asset}, [VideoClip('c', 'v', 'Movie', 0, 1000000)]),
    );
    doc.setSounds([]);
    final audio = File('${dir.path}/back.m4a');
    expect(
      await renderSound(
        audioSources(doc),
        audio,
        endUs: 1000000,
        pingPong: true,
      ),
      isTrue,
    );
    expect(await audioDuration(audio), closeTo(2000000, 60000));
    expect(await waveform(audio, 2000000), contains(greaterThan(0)));
  }, skip: !Platform.isLinux || !File('/usr/bin/ffmpeg').existsSync());
  for (final size in [
    const Size(320, 640),
    const Size(390, 844),
    const Size(844, 390),
    const Size(1280, 800),
  ]) {
    testWidgets('video controls fit $size, split at cursor, undo and finish', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final a = VideoAsset('film', 'Scene', 'video', 'film.mp4', 1000000);
      final doc = Sketch(width: 32, height: 32)
        ..setVideoEdit(
          VideoEdit(
            {'film': a},
            [VideoClip('shot', 'film', 'Scene', 0, 1000000)],
          ),
          positionUs: 400000,
        );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(size.width == 320 ? 1.8 : 1),
              ),
              child: StatefulBuilder(
                builder: (_, refresh) => TimelinePanel(
                  doc: doc,
                  change: () => refresh(() {}),
                  preview: () => refresh(() {}),
                  playing: (_) => refresh(() {}),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.byTooltip('Expand timeline'));
      await t.pumpAndSettle();
      final height = t.getSize(find.byType(TimelinePanel)).height;
      await t.tap(find.byKey(const ValueKey('media-shot')));
      await t.pumpAndSettle();
      expect(t.getSize(find.byType(TimelinePanel)).height, height);
      await t.tap(find.byIcon(Icons.content_cut));
      await t.pumpAndSettle();
      expect(doc.videoEdit!.clips.first.durationUs, 400000);
      expect(doc.videoEdit!.startUs(1), 400000);
      await t.tap(find.byIcon(Icons.delete_outline));
      await t.pumpAndSettle();
      expect(doc.videoEdit!.clips.length, 1);
      doc.undo();
      expect(doc.videoEdit!.clips.length, 2);
      await t.tap(find.byKey(const ValueKey('media-shot')));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Done'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Done'), findsNothing);
    });
  }
  testWidgets(
    'overlapping audio uses one picker and edits only the chosen sound',
    (t) async {
      final doc = Sketch(width: 32, height: 32)
        ..setSounds([sound('one', 0), sound('two', 0)]);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TimelinePanel(
              doc: doc,
              change: () {},
              preview: () {},
              playing: (_) {},
            ),
          ),
        ),
      );
      await t.tap(find.byTooltip('Expand timeline'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Video and audio'));
      await t.pumpAndSettle();
      await t.tap(find.text('Audio clips'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Overlapping clips'));
      await t.pumpAndSettle();
      await t.tap(find.text('one').last);
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.delete_outline));
      await t.pumpAndSettle();
      expect(doc.sounds.single.clip.id, 'two');
    },
  );
  testWidgets('audio trim, hold to select, move together and pinch', (t) async {
    final doc = Sketch(width: 32, height: 32)
      ..setFps(10)
      ..setExposure(20)
      ..setSounds([sound('one', 0), sound('two', 1000000)]);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, refresh) => TimelinePanel(
              doc: doc,
              change: () => refresh(() {}),
              preview: () => refresh(() {}),
              playing: (_) => refresh(() {}),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('Expand timeline'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Video and audio'));
    await t.pumpAndSettle();
    await t.tap(find.text('Audio clips'));
    await t.pumpAndSettle();
    final a = find.byKey(const ValueKey('media-one'));
    final b = find.byKey(const ValueKey('media-two'));
    await t.tap(a);
    await t.pumpAndSettle();
    await t.dragFrom(
      t.getRect(a).centerRight - const Offset(8, 0),
      const Offset(-60, 0),
    );
    await t.pumpAndSettle();
    expect(doc.sounds.first.clip.durationUs, lessThan(500000));
    expect(doc.sounds.last.start, 1000000);
    await t.longPress(a);
    await t.pumpAndSettle();
    await t.tap(b);
    await t.pumpAndSettle();
    final move = await t.startGesture(t.getCenter(a));
    await t.pump(const Duration(milliseconds: 600));
    await move.moveBy(const Offset(50, 0));
    await t.pump();
    await move.up();
    await t.pumpAndSettle();
    expect(doc.sounds.first.start, greaterThan(0));
    expect(doc.sounds.last.start - doc.sounds.first.start, 1000000);
    final w = t.getSize(a).width;
    final left = await t.startGesture(t.getCenter(a) - const Offset(30, 0));
    final right = await t.startGesture(t.getCenter(a) + const Offset(30, 0));
    await right.moveBy(const Offset(30, 0));
    await t.pump();
    await left.up();
    await right.up();
    await t.pumpAndSettle();
    expect(t.getSize(a).width, greaterThan(w));
  });
  testWidgets('a longer audio clip plays to its end without adding frames', (
    t,
  ) async {
    final doc = Sketch(width: 32, height: 32)
      ..setFps(10)
      ..setSounds([sound('one', 0)]);
    final states = <bool>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, refresh) => TimelinePanel(
              doc: doc,
              change: () => refresh(() {}),
              preview: () => refresh(() {}),
              playing: (value) {
                states.add(value);
                refresh(() {});
              },
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('Expand timeline'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Video and audio'));
    await t.pumpAndSettle();
    await t.tap(find.text('Audio clips'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Play animation'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(states, [true]);
    await t.pump(const Duration(milliseconds: 220));
    expect(states, [true, false]);
    expect(doc.frameCount, 1);
    expect(doc.frameExposure(0), 1);
  });

  test(
    'video edits preserve absolute time and the source interval when reversed',
    () {
      final asset = VideoAsset('v', 'Video', 'video', 'v.mp4', 5000000);
      final first = VideoClip('one', 'v', 'A', 300000, 1000000);
      final second = VideoClip('two', 'v', 'B', 2000000, 2000000);
      final initial = VideoEdit({'v': asset}, [first, second]);
      final reversed = first.adjusted(
        asset,
        const ClipMix(reverse: true, speed: 2, volume: .5),
      );
      expect(reversed.sourceAt(asset, 0), 1299999);
      final edited = initial.positioned([
        TimedClip(asset, reversed, 100000),
        TimedClip(asset, second, 1000000),
      ])!;
      final restored = VideoEdit.fromJson(edited.json);
      expect(restored.startUs(1), 1000000);
      expect(restored.samples(700000), isEmpty);
      expect(restored.clips.first.mix.volume, .5);
      expect(
        restored.split(0, 200000, 'three').clips[1].sourceAt(asset, 0),
        899999,
      );
    },
  );
}
