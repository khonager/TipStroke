import 'dart:ui' show AppExitResponse, PointerDeviceKind;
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
    'Windows saves mouse ink before allowing the window to close',
    (tester) async {
      expect(GestureOptions().focusedDrawing, isFalse);
      final view = CanvasSnapshot(tester);
      await view.open(Sketch(width: 512, height: 512));
      final page = find.byType(DrawingPage);
      final file = tester.widget<DrawingPage>(page).sketchFile!;
      final observer = tester.state(page) as WidgetsBindingObserver;
      final mouse = await tester.startGesture(
        view.screen(220, 256),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveTo(view.screen(292, 256));
      await mouse.up();
      await tester.pump();
      expect(view.paper.widget.doc.undoCount, 1);

      AppExitResponse? response;
      await pumpUntilSaved(
        tester,
        observer.didRequestAppExit().then<void>((value) => response = value),
      );
      expect(response, AppExitResponse.exit);
      final reopened = Sketch(width: 512, height: 512);
      await tester.runAsync(() => SketchStore(file).open(reopened));
      expect(reopened.read(256, 256), isNot(0));
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
