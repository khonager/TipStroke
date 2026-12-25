import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/cel_tiles.dart';
import 'package:ink_lab/frame_thumbnail.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/timeline_panel.dart';
import 'support/canvas_snapshot.dart';

class _TrackedTile extends EncodedCelTile {
  _TrackedTile(super.bytes);
  int reads = 0;
  @override
  Uint8List get bytes {
    reads++;
    return super.bytes;
  }
}

void main() {
  testWidgets('select frames by tap and range without moving the playhead', (t) async {
    final doc = Sketch();
    for (var i = 0; i < 5; i++) {
      doc.addFrame();
    }
    final ids = List.generate(6, doc.frameId);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: TimelinePanel(
      doc: doc, change: () {}, preview: () {}, playing: (_) {},
    ))));
    await t.tap(find.byTooltip('Timeline options'));
    await t.pumpAndSettle();
    await t.tap(find.text('Select frames'));
    await t.pumpAndSettle();
    Finder chip(int i) => find.byKey(ValueKey('select-frame-$i'));
    await t.tap(chip(1));
    await t.pump();
    await t.longPress(chip(3));
    await t.pumpAndSettle();
    await t.tap(chip(5));
    await t.pumpAndSettle();
    expect(find.text('4 selected'), findsOneWidget);
    expect(doc.selectedFrame, 5);
    await t.tap(find.byTooltip('Delete selected frames'));
    await t.pumpAndSettle();
    expect(doc.frameCount, 2);
    expect(List.generate(2, doc.frameId), [ids[0], ids[4]]);
    doc.undo();
    expect(doc.frameCount, 6);
  });

  testWidgets('move and trim in place, cancel, step precisely and append a drawing', (t) async {
    final asset = VideoAsset('film','Scene','video','scene.mp4',2000000,
        nativeMetadata:{'frameRate':20});
    final original = VideoEdit({'film':asset},[VideoClip('part','film','Scene',0,2000000)]);
    final doc=Sketch(width:32,height:32)..setFps(10)..setVideoEdit(original);
    int commits=0;
    await t.pumpWidget(MaterialApp(home:Scaffold(body:TimelinePanel(
      doc:doc,change:()=>commits++,preview:(){},playing:(_) {},
    ))));
    await t.tap(find.byTooltip('Expand timeline'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('media-part')));
    await t.pumpAndSettle();
    Finder grip(String name)=>find.byKey(ValueKey('clip-$name-part'));
    final drag=await t.startGesture(t.getCenter(grip('move')));
    await drag.moveBy(const Offset(165,0));
    await t.pump();
    expect(doc.videoEdit,same(original));
    expect(doc.clipDraft!.edit.startUs(0),greaterThan(0));
    await drag.cancel();
    await t.pump();
    expect(doc.clipDraft,isNull);
    expect(commits,0);
    await t.drag(grip('move'),const Offset(165,0));
    await t.pump();
    final offset=doc.videoEdit!.startUs(0);
    expect(offset,greaterThan(0));
    expect(doc.videoEdit!.samples(offset-1),isEmpty);
    expect(commits,1);
    final trim=await t.startGesture(t.getCenter(grip('end')));
    await trim.moveBy(const Offset(-100,0));
    await t.pump();
    final duration=doc.clipDraft!.edit.clips.first.durationUs;
    expect(duration,lessThan(2000000));
    await t.pump(const Duration(milliseconds:500));
    await trim.moveBy(const Offset(-10,0));
    await t.pump();
    expect(doc.clipDraft!.edit.clips.first.durationUs,duration-50000);
    await trim.up();
    await t.pump();
    expect(commits,2);
    expect(doc.videoEdit!.clips.first.durationUs,duration-50000);
    expect(doc.videoPositionUs,offset+duration-50001);
    doc.undo();
    expect(doc.videoEdit!.clips.first.durationUs,2000000);
    expect(doc.videoEdit!.startUs(0),offset);
    doc.redo();
    await t.drag(grip('start'),const Offset(70,0));
    await t.pump();
    final cut=doc.videoEdit!.clips.first.sourceInUs;
    expect(cut,greaterThan(0));
    expect(doc.videoEdit!.startUs(0),offset+cut);
    final tail=doc.videoEdit!.durationUs;
    await t.tap(find.byTooltip('Clip options'));
    await t.pumpAndSettle();
    final append=find.text('Append drawing after media');
    await t.ensureVisible(append);
    await t.tap(append);
    await t.pumpAndSettle();
    expect(doc.videoPositionUs,tail);
    expect(doc.videoEdit!.samples(tail),isEmpty);
    expect(doc.mediaDrawingActive,true);
    expect(doc.videoEdit!.durationUs,greaterThan(tail));
  });
  testWidgets('timeline playback loops, stops and reverses imported media', (t) async {
    for (final (kind, mode, expected) in [
      ('gif', PlaybackMode.loop, 250000),
      ('video', PlaybackMode.once, 999999),
      ('video', PlaybackMode.pingPong, 749998),
    ]) {
      final asset = VideoAsset('source', 'Source', kind, 'source.${kind == 'gif' ? 'gif' : 'mp4'}', 1000000);
      final doc = Sketch(width: 32, height: 32)
        ..setVideoEdit(VideoEdit({'source': asset}, [VideoClip('clip', 'source', 'Clip', 0, 1000000)]))
        ..setPlaybackMode(mode);
      await t.pumpWidget(MaterialApp(
        home: Scaffold(body: TimelinePanel(
          key: ValueKey(mode),
          doc: doc,
          change: () {},
          preview: () {},
          playing: (_) {},
        )),
      ));
      await t.tap(find.byTooltip('Play animation'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 750));
      expect(doc.videoPositionUs, 750000);
      await t.pump(const Duration(milliseconds: 500));
      expect(doc.videoPositionUs, expected);
      expect(t.state<TimelinePanelState>(find.byType(TimelinePanel)).running, mode != PlaybackMode.once);
    }
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('animation timing can match an imported clip frame rate', (t) async {
    final asset = VideoAsset('source', 'Clip', 'video', 'source.mp4', 1000000,
        nativeMetadata: {'frameRate': 29.97});
    final doc = Sketch(width: 32, height: 32)
      ..setVideoEdit(VideoEdit({'source': asset}, [VideoClip('clip', 'source', 'Clip', 0, 1000000)]));
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: TimelinePanel(doc: doc, change: () {}, preview: () {}, playing: (_) {})),
    ));
    await t.tap(find.byTooltip('Expand timeline'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Video and audio'));
    await t.pumpAndSettle();
    await t.tap(find.text('Drawing frames'));
    await t.pumpAndSettle();
    final timing = find.byKey(const ValueKey('timeline-fps'));
    await t.ensureVisible(timing);
    await t.tap(timing);
    await t.pumpAndSettle();
    await t.tap(find.text('Match source frame rate'));
    await t.pumpAndSettle();
    expect(find.text('30'), findsOneWidget);
    expect(find.textContaining('29.97 fps'), findsOneWidget);
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    expect(doc.fps, 30);
    expect(doc.videoEdit!.durationUs, 1000000);
  });

  testWidgets('fast scrubbing starts only the first and final cold frame decodes', (t) async {
    final doc = Sketch(width: 128, height: 128);
    for (var i = 1; i < 50; i++) doc.addFrame();
    doc.selectFrame(0);
    final saved = doc.snapshotForDisk();
    final cold = <int, _TrackedTile>{};
    for (final i in [40, 41, 42, 43]) {
      final pixels = Uint32List(Sketch.tilePixels)..[0] = 0xff112200 + i;
      final tile = _TrackedTile(Uint8List.fromList(zlib.encode(Uint8List.sublistView(pixels))));
      cold[i] = tile;
      saved.layers.single.cels[doc.frameId(i)] = CelTiles({0: tile});
    }
    doc.restoreFromDisk(saved);
    var saves = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: TimelinePanel(
      doc: doc, change: () => saves++, preview: () {}, playing: (_) {},
    ))));
    final slider = t.widget<Slider>(find.byKey(const ValueKey('animation-time-scrubber')));
    await t.runAsync(() async {
      for (final frame in [40, 41, 43, 42]) {
        slider.onChanged!(frame.toDouble());
      }
      slider.onChangeEnd!(42);
      expect(cold[40]!.reads, 1);
      expect(cold[41]!.reads, 0);
      expect(cold[43]!.reads, 0);
      expect(cold[42]!.reads, 0);
      for (var i = 0; i < 100 && doc.selectedFrame != 42; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(doc.selectedFrame, 42);
    expect(cold[42]!.reads, 1);
    expect(doc.read(0, 0), 0xff112200 + 42);
    expect(saves, 1);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a stroke arriving during a cold seek cannot paint the previous drawing', (t) async {
    final seed = Sketch(width: 128, height: 128);
    seed.addImportedTiles(0, {0: Uint32List(Sketch.tilePixels)..[0] = 0xff445566});
    seed.addFrame();
    final view = CanvasSnapshot(t);
    await view.open(seed);
    final doc = view.paper.widget.doc as Sketch;
    final panel = t.state<TimelinePanelState>(find.byType(TimelinePanel));
    final slider = t.widget<Slider>(find.byKey(const ValueKey('animation-time-scrubber')));
    final middle = view.screen(64, 64);
    final history = doc.undoCount;
    await t.runAsync(() async {
      slider.onChanged!(0);
      slider.onChangeEnd!(0);
      expect(panel.loadingDrawing, isTrue);
      expect(doc.selectedFrame, 1);
      final pen = await t.startGesture(middle, kind: ui.PointerDeviceKind.stylus);
      expect(doc.wetStroke, isFalse);
      await pen.up();
      for (var i = 0; i < 100 && panel.loadingDrawing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await t.pump();
    expect(doc.selectedFrame, 0);
    expect(doc.undoCount, history);
    expect(doc.read(0, 0), 0xff445566);
    await t.tapAt(middle);
    await t.pump();
    expect(doc.undoCount, history + 1);
    expect(doc.read(64, 64), isNot(0));
    doc.selectFrame(1);
    expect(doc.read(64, 64), 0);
    for (var i = 0; i < 12; i++) await view.cycle();
  });

  testWidgets('both frames of a two-drawing animation have a reachable scrub area', (t) async {
    final doc = Sketch()..addFrame()..selectFrame(0);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (_, refresh) => TimelinePanel(
        doc: doc, change: () => refresh(() {}), preview: () => refresh(() {}),
        playing: (_) => refresh(() {}),
      ),
    ))));
    final scrubber = find.byKey(const ValueKey('animation-time-scrubber'));
    final bounds = t.getRect(scrubber);
    for (final (fraction, frame) in [(.75, 1), (.25, 0)]) {
      await t.tapAt(Offset(bounds.left + bounds.width * fraction, bounds.center.dy));
      await t.pump();
      expect(doc.selectedFrame, frame);
      expect(t.widget<Slider>(scrubber).value, frame.toDouble());
    }
    t.semantics.performAction(find.semantics.byValue('Frame 1 of 2'), ui.SemanticsAction.increase);
    await t.pump();
    expect(doc.selectedFrame, 1);
    t.semantics.performAction(find.semantics.byValue('Frame 2 of 2'), ui.SemanticsAction.decrease);
    await t.pump();
    expect(doc.selectedFrame, 0);
  });

  testWidgets('the visible scrubber pauses playback and follows a drag in both directions', (t) async {
    final doc = Sketch();
    for (var i = 0; i < 49; i++) doc.addFrame();
    final playback = <bool>[];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (_, refresh) => TimelinePanel(
        doc: doc, change: () => refresh(() {}), preview: () => refresh(() {}),
        playing: (playing) { playback.add(playing); refresh(() {}); },
      ),
    ))));
    await t.tap(find.byTooltip('Expand timeline'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Play animation'));
    await t.pump();
    final bounds = t.getRect(find.byKey(const ValueKey('animation-time-scrubber')));
    final drag = await t.startGesture(bounds.center);
    await t.pump();
    expect(playback, [true, false]);
    await drag.moveTo(Offset(bounds.right - 4, bounds.center.dy));
    await t.pump();
    expect(doc.selectedFrame, 49);
    expect(t.getRect(find.byType(ListView)).contains(t.getCenter(find.text('50'))), isTrue);
    await drag.moveTo(Offset(bounds.left + 4, bounds.center.dy));
    await t.pump();
    expect(doc.selectedFrame, 0);
    expect(t.getRect(find.byType(ListView)).contains(t.getCenter(find.text('1'))), isTrue);
    await drag.up();
    await t.pump(const Duration(milliseconds: 300));
    expect(doc.selectedFrame, 0);
  });

  testWidgets('pausing after playback reveals the current drawing in the frame strip', (t) async {
    final doc = Sketch();
    for (var i = 0; i < 49; i++) doc.addFrame();
    doc.selectFrame(0);
    final key = GlobalKey<TimelinePanelState>();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (_, refresh) => TimelinePanel(
        key: key, doc: doc, change: () => refresh(() {}), preview: () => refresh(() {}),
        playing: (_) => refresh(() {}),
      ),
    ))));
    await t.tap(find.byTooltip('Expand timeline'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Play animation'));
    await t.pump();
    await t.pump(Duration(microseconds: (48000000 / doc.fps).ceil()));
    key.currentState!.pausePlayback();
    await t.pump();
    expect(doc.selectedFrame, 48);
    expect(t.getRect(find.byType(ListView)).contains(t.getCenter(find.text('49'))), isTrue);
  });

  testWidgets('scrubbing follows exposure time through a held drawing', (t) async {
    final doc = Sketch();
    doc.setExposure(8);
    doc.addFrame();
    doc.setExposure(1);
    doc.selectFrame(0);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (_, refresh) => TimelinePanel(
        doc: doc, change: () => refresh(() {}), preview: () => refresh(() {}),
        playing: (_) => refresh(() {}),
      ),
    ))));
    await t.tap(find.byTooltip('Expand timeline'));
    await t.pumpAndSettle();
    final finder = find.byKey(const ValueKey('animation-time-scrubber'));
    final slider = t.widget<Slider>(finder);
    expect(slider.max, 8);
    slider.onChanged!(6.25);
    await t.pump();
    expect(doc.selectedFrame, 0);
    expect(t.widget<Slider>(finder).value, 6.25);
    slider.onChangeEnd!(6.25);
    await t.pump();
    expect(t.widget<Slider>(finder).value, 6);
    await t.tap(find.byTooltip('Play animation'));
    await t.pump();
    await t.pump(Duration(microseconds: (1000000 / doc.fps).ceil()));
    expect(t.widget<Slider>(finder).value, 7);
    expect(doc.selectedFrame, 0);
    await t.pump(Duration(microseconds: (1000000 / doc.fps).ceil()));
    expect(doc.selectedFrame, 1);
    await t.tap(find.byTooltip('Pause animation'));
    await t.pump();
    slider.onChanged!(8);
    slider.onChangeEnd!(8);
    await t.pump();
    expect(doc.selectedFrame, 1);
    expect(t.widget<Slider>(finder).value, 8);
  });

  testWidgets('onion controls preview each change and save on close', (
    t,
  ) async {
    final doc = Sketch(width: 32, height: 32);
    doc.addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)..[1] = 0xff115511,
    });
    doc.addFrame();
    doc.setOnionPreview(true);
    int alpha() => (doc.compositeTile(0, showOnions: true)?[1] ?? 0) >>> 24;
    final initial = alpha();
    expect(initial, greaterThan(0));
    var saves = 0;
    var previews = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TimelinePanel(
            doc: doc,
            change: () => saves++,
            preview: () => previews++,
            playing: (_) {},
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('Expand timeline'));
    await t.pumpAndSettle();
    final settings = find.byTooltip('Onion skins');
    await t.ensureVisible(settings);
    await t.longPress(settings);
    await t.pumpAndSettle();
    final initialSaves = saves;
    final toggle = find.bySemanticsLabel('Show onion skins');
    await t.tap(toggle);
    await t.pump();
    expect((doc.onionBefore, doc.onionAfter, alpha()), (0, 0, 0));
    await t.tap(toggle);
    await t.pump();
    expect((doc.onionBefore, doc.onionAfter, alpha()), (1, 1, initial));
    await t.tap(find.byTooltip('Fewer previous frames'));
    await t.pump();
    expect(alpha(), 0);
    await t.tap(find.byTooltip('More previous frames'));
    await t.pump();
    expect(alpha(), initial);
    final slider = find.byType(Slider).last;
    final gesture = await t.startGesture(t.getCenter(slider));
    await gesture.moveBy(const Offset(35, 0));
    await t.pump();
    expect(alpha(), greaterThan(initial));
    expect(previews, greaterThanOrEqualTo(3));
    expect(saves, initialSaves);
    expect(doc.compositeTile(0)?[1] ?? 0, 0);
    await gesture.up();
    await t.tap(find.byTooltip('Done'));
    await t.pumpAndSettle();
    expect(saves, initialSaves + 1);
  });
  testWidgets(
    'frame actions can copy or move just the selected pixels in one undo',
    (t) async {
      final doc = Sketch(width: 32, height: 32);
      doc.addFrame();
      doc.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)
          ..[1] = 0xff115511
          ..[8] = 0xffaa1122,
      });
      doc.selection = const Rect.fromLTWH(0, 0, 4, 4);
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
      final history = doc.undoCount;
      for (final copy in [true, false]) {
        doc.selection = const Rect.fromLTWH(0, 0, 4, 4);
        await t.tap(find.byTooltip('Frame actions'));
        await t.pumpAndSettle();
        await t.tap(
          find.text(
            copy
                ? 'Copy selection to new layer'
                : 'Move selection to new layer',
          ),
        );
        await t.pumpAndSettle();
        expect(doc.layerCount, 2);
        expect(doc.selectedFrame, 1);
        expect(doc.layerPixel(0, 1, 0), copy ? 0xff115511 : 0);
        expect(doc.layerPixel(0, 8, 0), 0xffaa1122);
        expect(doc.layerPixel(1, 1, 0), 0xff115511);
        expect(doc.layerPixel(1, 8, 0), 0);
        expect(doc.undoCount, history + 1);
        doc.undo();
        expect(doc.layerCount, 1);
        expect(doc.layerPixel(0, 1, 0), 0xff115511);
      }
    },
  );
  testWidgets('timeline thumbnails retain the artwork of their own frame', (
    tester,
  ) async {
    final doc = Sketch(width: 32, height: 32);
    doc.addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xffff0000),
    });
    doc.addFrame();
    doc.addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xff0000ff),
    });
    final cache = FrameThumbnailCache();
    addTearDown(cache.dispose);
    var open = true;
    late VoidCallback refresh;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: StatefulBuilder(
              builder: (_, rebuild) {
                refresh = () => rebuild(() {});
                if (!open) return const SizedBox();
                return TimelinePanel(
                  doc: doc,
                  thumbnails: cache,
                  change: refresh,
                  preview: refresh,
                  playing: (_) {},
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Expand timeline'));
    await tester.pumpAndSettle();
    final first = find.descendant(
      of: find.widgetWithText(ChoiceChip, '1'),
      matching: find.byType(RawImage),
    );
    final second = find.descendant(
      of: find.widgetWithText(ChoiceChip, '2'),
      matching: find.byType(RawImage),
    );
    Future<ui.Image> waitForImage(Finder finder, [ui.Image? previous]) async {
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 4)),
        );
        await tester.pump(const Duration(milliseconds: 16));
        if (finder.evaluate().isNotEmpty) {
          final image = tester.widget<RawImage>(finder).image!;
          if (image != previous) return image;
        }
      }
      throw StateError('Expected a rendered frame');
    }

    Future<int> channel(ui.Image image, int offset) async {
      final bytes = await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
      );
      return bytes!.getUint8(offset);
    }

    final a = await waitForImage(first), b = await waitForImage(second);
    open = false;
    refresh();
    await tester.pump();
    expect(first, findsNothing);
    open = true;
    refresh();
    await tester.pump();
    await tester.tap(find.byTooltip('Expand timeline'));
    await tester.pumpAndSettle();
    expect(tester.widget<RawImage>(first).image, same(a));
    expect(tester.widget<RawImage>(second).image, same(b));
    expect(await channel(a, 0), 255);
    expect(await channel(b, 2), 255);
    doc.addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xff00ff00),
    });
    refresh();
    final updated = await waitForImage(second, b);
    expect(await channel(updated, 1), 255);
    expect(tester.widget<RawImage>(first).image, same(a));
    cache.releaseUnused();
    expect(tester.widget<RawImage>(second).image, same(updated));
    open = false;
    refresh();
    await tester.pump();
    cache.releaseUnused();
    open = true;
    refresh();
    await tester.pump();
    await tester.tap(find.byTooltip('Expand timeline'));
    await tester.pumpAndSettle();
    final rebuilt = await waitForImage(second, updated);
    expect(await channel(rebuilt, 1), 255);
  });

  testWidgets(
    'holding a frame at the edge scrolls through a long timeline before release',
    (t) async {
      final doc = Sketch();
      for (var i = 1; i < 36; i++) {
        doc.addFrame();
      }
      doc.selectFrame(0);
      final source = doc.frameId(0);
      var changes = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TimelinePanel(
              doc: doc,
              change: () => changes++,
              preview: () {},
              playing: (_) {},
            ),
          ),
        ),
      );
      await t.tap(find.byTooltip('Expand timeline'));
      await t.pumpAndSettle();
      final list = find.byType(ListView);
      final scroll = t.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)),
      );
      final drag = await t.startGesture(
        t.getCenter(find.widgetWithText(ChoiceChip, '1')),
      );
      await t.pump(const Duration(milliseconds: 550));
      final edge = t.getRect(list);
      await drag.moveTo(Offset(edge.right - 12, edge.center.dy));
      for (var i = 0; i < 150 && scroll.position.extentAfter > 0; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(scroll.position.extentAfter, 0);
      expect(doc.frameId(0), source);
      await drag.up();
      await t.pumpAndSettle();
      expect(doc.frameId(doc.frameCount - 1), source);
      expect(changes, 1);
      doc.undo();
      expect(doc.frameId(0), source);
    },
  );

  testWidgets('a frame drag shows a target and moves one frame on release', (
    tester,
  ) async {
    final doc = Sketch()
      ..addFrame()
      ..addFrame()
      ..selectFrame(0);
    final initial = [for (var i = 0; i < doc.frameCount; i++) doc.frameId(i)];
    var changed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: StatefulBuilder(
              builder: (_, refresh) => TimelinePanel(
                doc: doc,
                change: () => refresh(() => changed++),
                preview: () {},
                playing: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Expand timeline'));
    await tester.pumpAndSettle();
    final source = find.widgetWithText(ChoiceChip, '1');
    final destination = find.widgetWithText(ChoiceChip, '3');
    final drag = await tester.startGesture(tester.getCenter(source));
    await tester.pump(const Duration(milliseconds: 550));
    await drag.moveTo(tester.getCenter(destination));
    await tester.pump();
    expect(find.byKey(const ValueKey('frame-drop-indicator')), findsOneWidget);
    expect(doc.frameId(0), initial.first);
    await drag.up();
    await tester.pumpAndSettle();
    expect(
      [for (var i = 0; i < 3; i++) doc.frameId(i)],
      [initial[1], initial[2], initial[0]],
    );
    expect(doc.selectedFrame, 2);
    expect(changed, 1);
    doc.undo();
    expect([for (var i = 0; i < 3; i++) doc.frameId(i)], initial);
  });

  testWidgets(
    'animation opens compact and each drawing remembers manual timeline visibility without changing the saved project',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('timeline-preferences');
      addTearDown(() => dir.deleteSync(recursive: true));
      final animation = File('${dir.path}/animation');
      final still = File('${dir.path}/still');
      final imported = File('${dir.path}/single');
      await tester.runAsync(() async {
        await SketchStore(animation).save(Sketch()..addFrame());
        await SketchStore(still).save(Sketch());
        final single = Sketch()
          ..configureImportedTimeline(
            [(id: 'frame-1', exposure: 1)],
            fps: 12,
            mode: PlaybackMode.loop,
            selected: 0,
          );
        await SketchStore(imported).save(single);
      });
      final before = animation.readAsBytesSync();
      Future<void> open(File file) async {
        await tester.pumpWidget(
          MaterialApp(
            home: DrawingPage(
              key: UniqueKey(),
              sketchFile: file,
              brushDirectory: dir,
            ),
          ),
        );
        for (
          var n = 0;
          n < 120 &&
              find.byKey(const ValueKey('drawing-surface')).evaluate().isEmpty;
          n++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump();
        }
        expect(find.byKey(const ValueKey('drawing-surface')), findsOneWidget);
      }

      Future<void> toggle(File file) async {
        await tester.tap(find.byTooltip('Canvas actions'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Animation timeline'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Animation timeline'));
        await tester.pumpAndSettle();
        final pref = File('${file.path}.timeline-visible');
        for (var n = 0; n < 120 && !pref.existsSync(); n++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(pref.existsSync(), isTrue);
      }

      await open(animation);
      expect(find.byTooltip('Play animation'), findsOneWidget);
      expect(find.byTooltip('Delete frame'), findsNothing);
      expect(
        find.byKey(const ValueKey('animation-time-scrubber')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Timeline options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hide scrubber'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('animation-time-scrubber')),
        findsNothing,
      );
      await toggle(animation);
      expect(find.byTooltip('Play animation'), findsNothing);
      expect(animation.readAsBytesSync(), before);
      await open(still);
      expect(find.byTooltip('Play animation'), findsNothing);
      await toggle(still);
      expect(find.byTooltip('Play animation'), findsOneWidget);
      await open(animation);
      expect(find.byTooltip('Play animation'), findsNothing);
      await open(still);
      expect(find.byTooltip('Play animation'), findsOneWidget);
      await open(imported);
      expect(find.byTooltip('Play animation'), findsOneWidget);
    },
  );
  testWidgets('open timeline in editor, duplicate a cel, play and pause', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('timeline-screen');
    addTearDown(() => dir.deleteSync(recursive: true));
    await tester.pumpWidget(
      MaterialApp(home: DrawingPage(sketchFile: File('${dir.path}/canvas'))),
    );
    for (
      var i = 0;
      i < 120 &&
          find.byKey(const ValueKey('drawing-surface')).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('drawing-surface')), findsOneWidget);
    await tester.tap(find.byTooltip('Canvas actions'));
    await tester.pumpAndSettle();
    final timeline = find.text('Animation timeline');
    await tester.ensureVisible(timeline);
    await tester.pumpAndSettle();
    expect(timeline.hitTestable(), findsOneWidget);
    await tester.tap(timeline);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Expand timeline'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Duplicate frame'));
    await tester.pump();
    expect(find.widgetWithText(ChoiceChip, '2'), findsOneWidget);
    await tester.tap(find.byTooltip('Play animation'));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byTooltip('Pause animation'), findsOneWidget);
    final dynamic editor = tester.state(find.byType(DrawingPage));
    final dynamic paper = editor.surface.currentState;
    final center = tester.getCenter(
      find.byKey(const ValueKey('drawing-surface')),
    );
    final beforePan = paper.pan as Offset;
    final beforeZoom = paper.zoom as double;
    await tester.dragFrom(center, const Offset(30, 12));
    await tester.pump();
    expect(paper.pan, isNot(beforePan));
    final left = await tester.startGesture(center - const Offset(30, 0));
    final right = await tester.startGesture(center + const Offset(30, 0));
    await right.moveBy(const Offset(35, 0));
    await tester.pump();
    expect(paper.zoom, greaterThan(beforeZoom));
    expect((editor.doc as Sketch).wetStroke, isFalse);
    await left.up();
    await right.up();
    expect(find.byTooltip('Pause animation'), findsOneWidget);
    final doc = editor.doc as Sketch;
    final history = doc.undoCount;
    final pausedFrame = doc.selectedFrame;
    await tester.tapAt(center);
    await tester.pump();
    expect(find.byTooltip('Play animation'), findsOneWidget);
    expect(doc.undoCount, history);
    await tester.pump(const Duration(milliseconds: 400));
    expect(doc.selectedFrame, pausedFrame);
    await tester.dragFrom(center, const Offset(10, 5));
    await tester.pump();
    expect(doc.undoCount, history + 1);
    expect(doc.selectedFrame, pausedFrame);
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
  });
}
