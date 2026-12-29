import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_inspection.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/motion_export.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  test(
    'large recordings read only 48 small samples including both endpoints',
    () async {
      final steps = <int>[];
      final frames = await progressPreviewFrames((
        count: 30000,
        width: 8192,
        height: 4096,
        fps: 12,
        playbackMode: PlaybackMode.loop,
        ticks: (_) => 1,
        frame: (_) => throw StateError('Unexpected full frame'),
        audio: const [],
        sameRenderedFrame: null,
        renderVideo: (i, w, h) async {
          steps.add(i);
          expect((w, h), (256, 128));
          return Uint8List(0);
        },
      )).length;
      expect(frames, 48);
      expect(steps.length, 48);
      expect(steps.first, 0);
      expect(steps.last, 29999);
    },
  );

  testWidgets('long press replays progress once without saving a preview', (
    t,
  ) async {
    final root = Directory.systemTemp.createTempSync('gallery-replay');
    addTearDown(() => root.deleteSync(recursive: true));
    late GalleryProject project;
    await t.runAsync(() async {
      final store = GalleryStore(root);
      await store.initialize();
      final doc = Sketch(width: 512, height: 256);
      project = await store.create(
        'Steps',
        initializeDrawing: (file) => SketchStore(file).save(doc),
      );
      final writer = SketchStore(project.sketchFile);
      await writer.open(doc);
      final recording = ProgressRecording(
        Directory('${project.sketchFile.path}.progress'),
      );
      await recording.open(doc);
      await recording.drained;
      doc
        ..tool = DrawingTool.pen
        ..start(const Offset(90, 90), 1, 0, 0)
        ..finish();
      recording.capture(doc);
      await recording.drained;
      await writer.save(doc);
    });
    final cache = InspectionCache();
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => inspectDrawing(context, project, cache),
            child: const Text('Preview'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Preview'));
    await t.pumpAndSettle();
    final replay = find.byKey(const ValueKey('gallery-progress-replay'));
    expect(replay, findsNothing);
    await t.longPressAt(const Offset(400, 300));
    for (var i = 0; i < 200 && replay.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(replay, findsOneWidget);
    final first = t.widget<RawImage>(replay).image!;
    expect(first.width, 256);
    await t.pump(const Duration(milliseconds: 800));
    expect(t.widget<RawImage>(replay).image, isNot(same(first)));
    await t.pump(const Duration(seconds: 1));
    expect(replay, findsNothing);
    expect(find.byTooltip('Close preview'), findsOneWidget);
    await t.tap(find.byTooltip('Close preview'));
    await t.pumpAndSettle();
    expect(
      root.listSync(recursive: true).where((f) => f.path.endsWith('.gif')),
      isEmpty,
    );
  });
}
