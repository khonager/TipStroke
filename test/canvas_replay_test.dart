import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/sketch.dart';

import 'support/pending_io.dart';

void main() {
  for (final (size, locked) in [
    (const Size(360, 740), false),
    (const Size(1100, 780), true),
  ]) {
    testWidgets('Canvas actions replays in place at $size (locked $locked)', (
      t,
    ) async {
      rootBundle.evict('assets/brushes/android_presets.json');
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final dir = Directory.systemTemp.createTempSync('tipstroke-replay');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/brushes.json').writeAsStringSync(
        jsonEncode({
          'gestures': {
            'rotationLocked': locked,
            if (locked) 'drag': 'disabled',
          },
        }),
      );
      await t.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: locked),
            child: child!,
          ),
          home: DrawingPage(
            sketchFile: File('${dir.path}/drawing'),
            brushDirectory: dir,
          ),
        ),
      );
      final surface = find.byKey(const ValueKey('drawing-surface'));
      final dynamic editor = t.state(find.byType(DrawingPage));
      Future<void> waitFor(bool Function() ready, [VoidCallback? check]) async {
        for (var i = 0; i < 300 && !ready(); i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
          await t.pump(const Duration(milliseconds: 16));
          check?.call();
        }
        expect(ready(), isTrue);
      }

      await waitFor(
        () =>
            surface.evaluate().isNotEmpty &&
            editor.recording != null &&
            editor.brushPrefs != null,
      );
      final Sketch doc = editor.doc;
      final ProgressRecording history = editor.recording;
      await finishIO(t, history.drained);
      for (final opacity in [0.0, 1.0]) {
        doc.setBackground(0xffcc4411, opacity, surface: PaperSurface.linen);
        history.capture(doc);
        await finishIO(t, history.drained);
      }
      final dynamic paper = editor.surface.currentState;
      final center = t.getCenter(surface);
      Future<void> navigate() async {
        final a = await t.startGesture(
          center - const Offset(45, 0),
          pointer: 21,
        );
        final b = await t.startGesture(
          center + const Offset(45, 0),
          pointer: 22,
        );
        await a.moveTo(center - const Offset(35, 28));
        await b.moveTo(center + const Offset(65, 48));
        await a.up();
        await b.up();
        await t.pump();
      }

      await navigate();
      camera() => (
        paper.origin,
        paper.zoom,
        paper.rotation,
        paper.pan,
        paper.base,
        t.getRect(surface),
      );
      final before = camera();
      expect(paper.zoom, greaterThan(1));
      expect(paper.pan, isNot(Offset.zero));
      expect(paper.rotation, locked ? 0 : isNonZero);
      final original = (
        doc.undoCount,
        doc.undoToken,
        doc.artworkRevision,
        doc.galleryRotationQuarterTurns,
        history.count,
      );
      await t.tap(find.byTooltip('Canvas actions'));
      await t.pumpAndSettle();
      final replay = find.text('Replay drawing progress');
      await t.ensureVisible(replay);
      await t.tap(replay);
      await waitFor(
        () => find.textContaining('1 / 3 steps').evaluate().isNotEmpty,
        () => expect(camera(), before),
      );
      expect(find.byType(InteractiveViewer), findsNothing);
      await t.tap(find.byTooltip('Play'));
      await t.pump();
      await navigate();
      expect(find.byTooltip('Pause'), findsOneWidget);
      expect(paper.zoom, greaterThan(before.$2));
      expect(paper.rotation, locked ? 0 : greaterThan(before.$3));
      await t.tap(find.byTooltip('Pause'));
      await t.pump();
      final paused = camera();
      await t.dragFrom(center, const Offset(36, 0));
      await t.pump();
      expect(camera(), locked ? paused : isNot(paused));
      final pad = await t.createGesture(kind: ui.PointerDeviceKind.trackpad);
      await pad.panZoomStart(center);
      await pad.panZoomUpdate(
        center,
        pan: const Offset(12, 4),
        scale: 1.1,
        rotation: .2,
      );
      await pad.panZoomEnd();
      await t.pump();
      expect(paper.zoom, greaterThan(paused.$2));
      expect(paper.rotation, locked ? 0 : greaterThan(paused.$3));
      final afterTrackpad = camera();
      await t.dragFrom(
        center,
        const Offset(-24, 15),
        kind: ui.PointerDeviceKind.stylus,
      );
      await t.pump();
      expect(camera(), isNot(afterTrackpad));
      final zoom = paper.zoom;
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendEventToBinding(
        PointerScrollEvent(position: center, scrollDelta: const Offset(0, -48)),
      );
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pump();
      expect(paper.zoom, greaterThan(zoom));
      final viewed = camera();
      for (final step in [2, 3]) {
        final slider = find.byType(Slider);
        await t.tapAt(
          step == 2
              ? t.getCenter(slider)
              : t.getTopRight(slider) + const Offset(-10, 20),
        );
        await waitFor(
          () => find.textContaining('$step / 3 steps').evaluate().isNotEmpty,
        );
        final dynamic painter = t
            .widget<CustomPaint>(
              find
                  .descendant(of: surface, matching: find.byType(CustomPaint))
                  .first,
            )
            .painter;
        final ui.Image image = painter.frame.value;
        final bytes = await t.runAsync(() => image.toByteData());
        expect(bytes!.getUint8(3), step == 2 ? 0 : 255);
        if (step == 3) {
          expect(
            {for (int i = 0; i < 400; i += 4) bytes.getUint8(i)}.length,
            greaterThan(1),
          );
        }
        final rendered = await t.runAsync(() async {
          final layer = t.renderObject<RenderRepaintBoundary>(surface);
          final snapshot = await layer.toImage();
          final pixels = await snapshot.toByteData();
          final offset =
              (snapshot.height ~/ 2 * snapshot.width + snapshot.width ~/ 2) * 4;
          snapshot.dispose();
          return pixels!.getUint8(offset) - pixels.getUint8(offset + 1);
        });
        expect(rendered, step == 2 ? lessThan(10) : greaterThan(80));
        expect(camera(), viewed);
      }
      await t.tap(find.byTooltip('Export filename'));
      await t.pumpAndSettle();
      expect(find.text('Export filename'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Canvas actions'), findsOneWidget);
      expect(camera(), viewed);
      expect((
        doc.undoCount,
        doc.undoToken,
        doc.artworkRevision,
        doc.galleryRotationQuarterTurns,
        history.count,
      ), original);
      debugPrint(
        'Replay $size before=$before playing=$paused paused=$viewed exit=${camera()}',
      );
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    });
  }
}
