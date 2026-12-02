import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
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
        find
            .byType(Slider)
            .evaluate()
            .where((e) => (e.widget as Slider).divisions == 1),
        isEmpty,
      );
      await tester.tap(find.byTooltip('Timeline options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show scrubber'));
      await tester.pumpAndSettle();
      expect(
        find
            .byType(Slider)
            .evaluate()
            .where((e) => (e.widget as Slider).divisions == 1),
        isNotEmpty,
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('Animation timeline'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byTooltip('Duplicate frame'));
    await tester.pump();
    expect(find.widgetWithText(ChoiceChip, '2'), findsOneWidget);
    await tester.tap(find.byTooltip('Play animation'));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byTooltip('Pause animation'), findsOneWidget);
    await tester.tap(find.byTooltip('Pause animation'));
    await tester.pump();
    expect(find.byTooltip('Play animation'), findsOneWidget);
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
  });
}
