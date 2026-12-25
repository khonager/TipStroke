import 'dart:ui' show PointerDeviceKind;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/drawing_time.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_facts.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/studio_activity.dart';
import 'package:ink_lab/year_review.dart';

import 'support/canvas_snapshot.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Duration elapsed;
  final start = DateTime(2025, 12, 31, 23, 59, 50);
  DrawingTime clock(Directory path) =>
      DrawingTime(path, elapsed: () => elapsed, now: () => start.add(elapsed));
  setUp(() {
    dir = Directory.systemTemp.createTempSync('drawing-time');
    elapsed = Duration.zero;
  });
  tearDown(() => dir.deleteSync(recursive: true));
  test(
    'local midnight split, overlapping saves, idle, reopen and switch',
    () async {
      final a = clock(dir);
      await a.restore();
      expect(a.seconds.value, 0);
      a.interact();
      elapsed = const Duration(seconds: 16);
      final save = a.checkpoint();
      elapsed += const Duration(seconds: 5);
      await a.pause();
      await save;
      expect(await DrawingTime.read(dir), {2025: 10000, 2026: 11000});
      elapsed += const Duration(hours: 3);
      final b = clock(dir);
      await b.restore();
      expect(b.seconds.value, 21);
      b.interact();
      elapsed += const Duration(minutes: 10);
      b.interact();
      elapsed += const Duration(seconds: 3);
      await b.pause();
      expect(b.seconds.value, 144);
      final other = dir.createTempSync('next');
      final c = clock(other)..interact();
      elapsed += const Duration(seconds: 8);
      await c.pause();
      expect(await DrawingTime.read(other), {2026: 8000});
      expect(await DrawingTime.read(dir), {2025: 10000, 2026: 134000});
    },
  );
  test('gallery info and duplicate keep independent project time', () async {
    final gallery = GalleryStore(dir);
    await gallery.initialize();
    final p = await gallery.create(
      'One',
      initializeDrawing: (f) => SketchStore(f).save(Sketch()),
    );
    final a = clock(p.directory)..interact();
    elapsed = const Duration(seconds: 72);
    await a.pause();
    final copy = await gallery.duplicate(p);
    expect(await DrawingTime.read(copy.directory), isEmpty);
    final facts = await GalleryInspector(
      metadata: true,
      storage: false,
    ).read(p);
    expect(facts.label(GalleryField.time), '1m 12s');
  });
  testWidgets(
    'header follows live pen input and waits for interaction after resume',
    (t) async {
      final view = CanvasSnapshot(t);
      final time = clock(dir);
      await view.open(Sketch(width: 512, height: 512), drawingTime: time);
      final timer = find.bySemanticsIdentifier('editor-active-time');
      expect(timer, findsOneWidget);
      final paper = view.paper;
      Future<void> draw(double x) async {
        final pen = await t.startGesture(
          view.screen(x, 200),
          kind: PointerDeviceKind.stylus,
        );
        await pen.moveTo(view.screen(x + 50, 200));
        await pen.up();
        await t.pump();
      }

      await draw(140);
      expect(paper.widget.doc.canUndo, isTrue);
      elapsed = const Duration(seconds: 11);
      await t.pump(const Duration(seconds: 1));
      expect(find.text('0:11'), findsOneWidget);
      expect(view.paper, same(paper));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      elapsed += const Duration(minutes: 6);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      elapsed += const Duration(minutes: 3);
      await t.pump(const Duration(seconds: 1));
      expect(time.seconds.value, 11);
      await draw(230);
      elapsed += const Duration(minutes: 5);
      await t.pump(const Duration(seconds: 1));
      expect(time.seconds.value, 131);
      expect(find.text('2:11'), findsOneWidget);
      await view.close();
      Map<int, int>? values;
      DrawingTime.read(dir).then((v) => values = v);
      for (int i = 0; values == null && i < 200; i++) {
        await view.cycle();
      }
      expect(values, {2025: 10000, 2026: 121000});
    },
  );
  testWidgets('year review credits older projects only for work that year', (
    t,
  ) async {
    final old = GalleryProject(dir, 'Old', DateTime(2019));
    final newer = GalleryProject(dir, 'Next', DateTime(2020));
    final hidden = GalleryProject(dir, 'Hidden', DateTime(2020));
    await t.pumpWidget(
      MaterialApp(
        home: YearReview(
          projects: {old: DateTime(2019), newer: DateTime(2020)},
          names: const {},
          activity: StudioActivity(File('${dir.path}/activity')),
          times: {
            old: {2024: 72000, 2025: 9000},
            newer: {2024: 11000},
            hidden: {2024: 999999},
          },
        ),
      ),
    );
    await t.tap(find.byTooltip('Choose year'));
    await t.pumpAndSettle();
    await t.tap(find.text('2024'));
    await t.pumpAndSettle();
    expect(find.text('1m 23s'), findsOneWidget);
    expect(find.text('Most time spent · Old · 1m 12s'), findsOneWidget);
  });
}
