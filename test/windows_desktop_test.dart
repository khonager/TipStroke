import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/canvas_snapshot.dart';
import 'support/editor_io.dart';

void main() {
  testWidgets(
    'Windows pans with mouse buttons and saves primary ink before exit',
    (tester) async {
      expect(GestureOptions().focusedDrawing, isFalse);
      final view = CanvasSnapshot(tester);
      await view.open(Sketch(width: 512, height: 512));
      try {
        final page = find.byType(DrawingPage);
        final file = tester.widget<DrawingPage>(page).sketchFile!;
        final observer = tester.state(page) as WidgetsBindingObserver;
        final doc = view.paper.widget.doc as Sketch;
        for (final buttons in [kSecondaryMouseButton, kMiddleMouseButton]) {
          final before = view.paper.pan as Offset;
          final pan = await tester.startGesture(
            view.screen(256, 256),
            kind: PointerDeviceKind.mouse,
            buttons: buttons,
          );
          const delta = Offset(12, 9);
          await pan.moveBy(delta);
          await pan.up();
          await tester.pump();
          expect(view.paper.pan, before + delta);
          expect(doc.undoCount, 0);
        }
        final pen = await tester.startGesture(
          view.screen(220, 256),
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        );
        await pen.moveTo(view.screen(292, 256));
        await pen.up();
        await tester.pump();
        expect(doc.undoCount, 1);
        expect(doc.read(256, 256), isNot(0));

        // Read back before unmounting so dispose cannot mask a missed save.
        AppExitResponse? response;
        await pumpUntilSaved(
          tester,
          observer.didRequestAppExit().then<void>((value) => response = value),
        );
        expect(response, AppExitResponse.exit);
        final reopened = Sketch(width: 512, height: 512);
        expect(
          await tester.runAsync(() => SketchStore(file).open(reopened)),
          isTrue,
        );
        for (var tile = 0; tile < doc.tileCount; tile++) {
          expect(reopened.rawPaintTile(tile, 0), doc.rawPaintTile(tile, 0));
        }
      } finally {
        await view.close();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
