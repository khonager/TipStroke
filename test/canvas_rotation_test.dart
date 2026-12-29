import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/drawing_time.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/pending_io.dart';

void main() {
  for (final (size, locked) in [
    (const Size(360, 740), false),
    (const Size(740, 360), true),
  ]) {
    testWidgets(
      'a two-finger quarter turn keeps input on the displayed canvas at $size (locked $locked)',
      (tester) async {
        // A cached asset future belongs to the previous widget test's fake clock.
        rootBundle.evict('assets/brushes/android_presets.json');
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final dir = Directory.systemTemp.createTempSync('tipstroke-rotate');
        addTearDown(() => dir.deleteSync(recursive: true));
        final clock = DrawingTime(dir);
        final file = File('${dir.path}/sketch');
        File('${dir.path}/brushes.json').writeAsStringSync(
          jsonEncode({
            'gestures': {'rotationLocked': locked},
          }),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: DrawingPage(sketchFile: file, brushDirectory: dir, drawingTime: clock),
          ),
        );
        final surface = find.byKey(const ValueKey('drawing-surface'));
        Future<void> cycle() async {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }

        for (var i = 0; i < 100 && surface.evaluate().isEmpty; i++) {
          await cycle();
        }
        final library = find.byKey(const ValueKey('tip-button-category:Pens & Pencils'));
        bool loaded() => library.evaluate().isNotEmpty;
        for (var i = 0; i < 80 && !loaded(); i++) {
          await cycle();
        }
        expect(loaded(), isTrue, reason: 'Brush preferences did not load');
        final center = tester.getCenter(surface),
            area = tester.getSize(surface);
        final factor = math.min(
          area.width / 768,
          area.height / 1024,
        );
        final a = await tester.startGesture(
          center - const Offset(24, 0),
          pointer: 21,
        );
        final b = await tester.startGesture(
          center + const Offset(24, 0),
          pointer: 22,
        );
        await a.moveTo(center - const Offset(0, 24));
        await b.moveTo(center + const Offset(0, 24));
        await a.up();
        await b.up();
        await tester.pump();
        await tester.tapAt(center + Offset(0, 100 * factor));
        await tester.pumpAndSettle();
        final restored = Sketch();
        // The editor drains queued camera and ink revisions in one write loop.
        final dynamic editor = tester.state(find.byType(DrawingPage));
        if (editor.writing case final Future<void> save) {
          await finishIO(tester, save);
        }
        await tester.runAsync(() async {
          expect(await SketchStore(file).open(restored), isTrue);
        });
        expect(restored.galleryRotationQuarterTurns, locked ? 0 : 1);
        expect(restored.read(locked ? 384 : 484, locked ? 612 : 512), isNot(0));
        expect(restored.read(locked ? 484 : 384, locked ? 512 : 612), 0);
        await tester.pumpWidget(const SizedBox.shrink());
        // Disposing the editor starts the last time checkpoint. Wait for the
        // real handles to close before the Windows fixture is removed.
        await finishIO(tester, Future.wait<void>([
          clock.pause(),
          if (editor.writing case final Future<void> save) save,
          editor.preferenceWrite as Future<void>,
          if (editor.recording != null) editor.recording.drained as Future<void>,
          if (editor.brushPrefs != null) editor.brushPrefs.drained as Future<void>,
        ]).then<void>((_) {}));
        await tester.pumpAndSettle();
      },
    );
  }
}
