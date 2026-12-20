import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_export.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/motion_export.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/page_book.dart';
import 'package:ink_lab/save_warning.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/timeline_panel.dart';

import 'package:ink_lab/main.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets(
    'A future version cannot be drawn over and Retry reopens repaired data',
    (t) async {
      final root = Directory.systemTemp.createTempSync('retry-open');
      addTearDown(() => root.deleteSync(recursive: true));
      final file = File('${root.path}/sketch.bin');
      await t.runAsync(
        () => SketchStore(file).save(Sketch(width: 64, height: 64)),
      );
      final saved = file.readAsStringSync();
      file.writeAsStringSync(
        jsonEncode((jsonDecode(saved) as Map)..['version'] = 2),
      );
      final view = CanvasSnapshot(t);
      await t.pumpWidget(
        MaterialApp(
          home: DrawingPage(sketchFile: file, brushDirectory: root),
        ),
      );
      for (var i = 0; i < 180 && find.text('Retry').evaluate().isEmpty; i++) {
        await view.cycle();
      }
      expect(view.canvas, findsNothing);
      expect(find.textContaining('newer version'), findsOneWidget);
      file.writeAsStringSync(saved);
      await t.tap(find.text('Retry'));
      for (var i = 0; i < 180 && view.canvas.evaluate().isEmpty; i++) {
        await view.cycle();
      }
      expect(view.canvas, findsOneWidget);
      await view.close();
    },
  );

  testWidgets(
    'A blocked staging write keeps the drawing open and Retry commits the new ink',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final dynamic editor = t.state(find.byType(DrawingPage));
      final file = (editor.store as SketchStore).file;
      final before = file.readAsStringSync();
      final block = Directory('${file.path}.tmp')..createSync();
      await t.dragFrom(view.screen(100, 128), const Offset(90, 0));
      for (
        var i = 0;
        i < 180 && find.byType(SaveWarning).evaluate().isEmpty;
        i++
      ) {
        await view.cycle();
      }
      expect(find.byType(SaveWarning), findsOneWidget);
      expect(file.readAsStringSync(), before);
      await t.tap(find.text('Save a copy'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      expect(find.textContaining('original photos'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.byType(SaveWarning), findsOneWidget);
      block.deleteSync();
      await t.tap(find.text('Retry'));
      for (
        var i = 0;
        i < 180 && find.byType(SaveWarning).evaluate().isNotEmpty;
        i++
      ) {
        await view.cycle();
      }
      expect(find.byType(SaveWarning), findsNothing);
      final saved = Sketch();
      await t.runAsync(() => SketchStore(file).open(saved));
      expect(saved.read(115, 128), isNot(0));
      await view.close();
    },
  );

  testWidgets('Preview renders a real frame and updates format details', (
    t,
  ) async {
    final doc = Sketch(width: 81, height: 77)
      ..addFrame()
      ..setExposure(5);
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  showClipExport(context, timelineSource(doc), 'Clip'),
              child: const Text('Preview'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Preview'));
    await t.pumpAndSettle();
    for (
      var i = 0;
      i < 150 && find.text('Preparing preview…').evaluate().isNotEmpty;
      i++
    ) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 15)));
      await t.pump();
    }
    expect(find.text('Preparing preview…'), findsNothing);
    expect(find.text('Retry preview'), findsNothing);
    expect(
      find.textContaining('81 × 77 px  ·  12 fps  ·  0.50 s'),
      findsOneWidget,
    );
    await t.tap(find.byTooltip('Play preview'));
    await t.pump();
    expect(find.byTooltip('Pause preview'), findsOneWidget);
    await t.tap(find.byTooltip('Pause preview'));
    await t.pumpAndSettle();
    await t.tap(find.text('MP4'));
    await t.pumpAndSettle();
    expect(find.textContaining('Silent MP4'), findsOneWidget);
    expect(find.textContaining('82 × 78 px'), findsOneWidget);
    await t.tap(find.text('PNG ZIP'));
    await t.pumpAndSettle();
    expect(find.textContaining('numbered PNG'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(doc.selectedFrame, 1);
  });

  testWidgets(
    'A loop repeats the chosen holds without trimming or changing export',
    (t) async {
      final doc = Sketch(width: 32, height: 32)
        ..addFrame()
        ..setExposure(3)
        ..addFrame()
        ..addFrame()
        ..setPlaybackMode(PlaybackMode.once)
        ..selectFrame(0);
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
      Future<void> tap(String tip) async {
        final f = find.text(tip);
        if (tip == 'Expand timeline') {
          await t.tap(find.byTooltip(tip));
          await t.pumpAndSettle();
          return;
        }
        await t.tap(find.byTooltip('Frame actions'));
        await t.pumpAndSettle();
        await t.ensureVisible(f);
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap('Expand timeline');

      expect(
        t.getSize(find.widgetWithText(ChoiceChip, '2 ×3')).width,
        3 * t.getSize(find.widgetWithText(ChoiceChip, '1')).width,
      );
      await tap('Loop a frame range');
      t.widget<RangeSlider>(find.byType(RangeSlider)).onChanged!(
        const RangeValues(1, 2),
      );
      await t.pumpAndSettle();
      expect(find.text('Loop 2–3'), findsOneWidget);
      await t.tap(find.byTooltip('Play animation'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 255));
      expect(doc.selectedFrame, 2);
      await t.pump(const Duration(milliseconds: 100));
      expect(doc.selectedFrame, 1);
      t.state<TimelinePanelState>(find.byType(TimelinePanel)).stop();
      await t.pumpAndSettle();
      await tap('Clear preview loop');
      expect(doc.playbackMode, PlaybackMode.once);
      expect(timelineSource(doc).count, 4);
      expect(doc.totalTicks, 6);
      await tap('Equal frame widths');
      final timing = find.byKey(const ValueKey('timeline-fps'));
      await t.ensureVisible(timing);
      await t.tap(timing);
      await t.pumpAndSettle();
      expect(
        t.widget<TextFormField>(find.byType(TextFormField)).controller!.text,
        doc.fps.toString(),
      );
      await t.enterText(find.byType(TextFormField).first, '61');
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(find.text('Enter 1–60'), findsOneWidget);
      await t.enterText(find.byType(TextFormField).first, '19');
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(doc.fps, 19);
    },
  );

  test('GIF repeat can be switched independently of the project', () async {
    final doc = Sketch(width: 32, height: 32)..addFrame();
    final source = timelineSource(doc);
    for (final loop in [false, true]) {
      final bytes = await encodeClip(source, ClipFormat.gif, 0, gifLoop: loop);
      expect(latin1.decode(bytes).contains('NETSCAPE2.0'), loop);
    }
    expect(doc.playbackMode, PlaybackMode.loop);
  });

  test(
    'Mixed book exports translate stack indices into the nested package',
    () async {
      final root = await Directory.systemTemp.createTemp('mixed-book');
      addTearDown(() => root.delete(recursive: true));
      final dir = await Directory('${root.path}/book').create();
      final book = await PageBook.create(dir, 64, 64, PageLayout.down);
      await book.edit('add');
      final now = DateTime.now();
      final projects = [GalleryProject(dir, 'Book', now, book: book)];
      for (final name in ['Apple', 'Pear']) {
        final project = GalleryProject(
          Directory('${root.path}/$name'),
          name,
          now,
        );
        await SketchStore(project.sketchFile)
            .save(Sketch(width: 64, height: 64));
        projects.add(project);
      }
      final result = await encodeGallerySelection(
        projects,
        BatchFormat.editable,
        0,
        (_, _) {},
        stacks: [
          (name: 'Fruit', members: [1, 2]),
        ],
      );
      final file = await File('${root.path}/test.tipstroke')
          .writeAsBytes(result.bytes);
      final actual = <String>[];
      await visitNativePackage(
        file,
        (_, name, _, stack) async {
          actual.add('$stack/$name');
        },
        visitBook: (dir, title) async {
          actual.add('$title/${(await PageBook.open(dir)).count}');
        },
      );
      expect(actual, ['Fruit/Apple', 'Fruit/Pear', 'Book/2']);
    },
  );

  test(
    'Newer formats and unavailable tile files leave the primary untouched',
    () async {
      final root = await Directory.systemTemp.createTemp('newer-format');
      addTearDown(() => root.delete(recursive: true));
      final file = File('${root.path}/sketch.bin');
      final store = SketchStore(file);
      final doc = Sketch(width: 64, height: 64);
      await store.save(doc);
      doc.start(const Offset(5, 5), 1, 0, 0);
      doc.finish();
      await store.save(doc);
      final original = await file.readAsString();
      final newer = jsonDecode(original) as Map;
      newer['version'] = 2;
      await file.writeAsString(jsonEncode(newer));
      await expectLater(
        SketchStore(file).open(Sketch()),
        throwsUnsupportedError,
      );
      expect(await file.readAsString(), jsonEncode(newer));
      await file.writeAsString(original);
      await Directory('${file.path}.tiles').rename('${root.path}/offline');
      await expectLater(
        SketchStore(file).open(Sketch()),
        throwsA(isA<FileSystemException>()),
      );
      expect(await file.readAsString(), original);
    },
  );

  testWidgets('Save warning keeps both actions available with large text', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 540);
    addTearDown(t.view.reset);
    var retries = 0, copies = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: SaveWarning(
              lastSaved: DateTime.now(),
              retry: () => retries++,
              copy: () => copies++,
              page: false,
              busy: false,
            ),
          ),
        ),
      ),
    );
    for (final text in ['Retry', 'Save a copy']) {
      await t.ensureVisible(find.text(text));
      await t.pumpAndSettle();
      await t.tap(find.text(text));
    }
    expect((retries, copies), (1, 1));
  });
}
