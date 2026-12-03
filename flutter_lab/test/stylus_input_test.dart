import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/gestures.dart' show kPrimaryStylusButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/stylus_input.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final activations = <bool>[];
  final focusChanges = <bool?>[];
  setUp(() {
    dir = Directory.systemTemp.createTempSync('tipstroke-stylus-');
    activations.clear();
    focusChanges.clear();
    messenger.setMockMethodCallHandler(StylusHost.channel, (call) async {
      if (call.method == 'setEditorActive')
        activations.add(call.arguments as bool);
      if (call.method == 'setDrawingFocus')
        focusChanges.add(call.arguments as bool?);
      if (call.method == 'legacyDrawingPreferences') {
        return {
          'focusedDrawing': false,
          'holdToolPicker': false,
          'imageSnapAngle': 30,
          'smudge': .8,
          'holdMs': 620,
          'drag': 'redo',
          'three': 'none',
          'rotationLocked': true,
        };
      }
      if (call.method == 'legacyButtons') return {'secondary': 'redo'};
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(StylusHost.channel, null);
    dir.deleteSync(recursive: true);
  });
  Future<void> send(WidgetTester t, String value) async {
    await messenger.handlePlatformMessage(
      StylusHost.channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(
          'shortcut',
          [
                'primary',
                'secondary',
                'motionPrimary',
                'motionSecondary',
              ].contains(value)
              ? {'action': value, 'timeMs': 0}
              : value,
        ),
      ),
      (_) {},
    );
    await t.pump();
  }

  Future<Sketch> open(WidgetTester t) async {
    final file = File('${dir.path}/sketch');
    await t.runAsync(
      () => SketchStore(file).save(Sketch(width: 512, height: 512)),
    );
    await t.pumpWidget(
      MaterialApp(
        home: DrawingPage(sketchFile: file, brushDirectory: dir),
      ),
    );
    final surface = find.byKey(const ValueKey('drawing-surface'));
    for (int i = 0; i < 80 && surface.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump();
    }
    expect(surface, findsOneWidget);
    expect(activations.last, true);
    final paint = t.widget<CustomPaint>(
      find.descendant(of: surface, matching: find.byType(CustomPaint)).first,
    );
    return (paint.painter as dynamic).doc as Sketch;
  }

  Future<void> close(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 180)),
    );
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
    expect(activations.last, false);
  }

  test(
    'legacy Android button mapping fills only missing shared preferences',
    () async {
      expect(
        (await BrushPreferences.load(dir)).gestures.secondary,
        PenShortcut.redo,
      );
      await File('${dir.path}/brushes.json').writeAsString(
        jsonEncode({
          'gestures': {'secondary': 'none'},
        }),
      );
      expect(
        (await BrushPreferences.load(dir)).gestures.secondary,
        PenShortcut.none,
      );
    },
  );

  test('native drawing settings fill only missing shared choices', () async {
    final initial = (await BrushPreferences.load(dir)).gestures;
    expect(initial.focusedDrawing, isFalse);
    expect(initial.holdToolPicker, isFalse);
    expect(initial.imageSnapAngle, 30);
    expect(initial.smudge, .8);
    expect(initial.holdMs, 620);
    expect(initial.rotationLocked, isTrue);
    expect(initial.drag, FingerDrag.redo);
    expect(initial.three, PenShortcut.none);
    await File('${dir.path}/brushes.json').writeAsString(
      jsonEncode({
        'gestures': {'focusedDrawing': true, 'smudge': .2},
      }),
    );
    final saved = (await BrushPreferences.load(dir)).gestures;
    expect(saved.focusedDrawing, isTrue);
    expect(saved.holdToolPicker, isFalse);
    expect(saved.smudge, .2);
    expect(saved.holdMs, 620);
    await File(
      '${dir.path}/brushes.json',
    ).writeAsString(jsonEncode({'finger': false}));
    expect(
      (await BrushPreferences.load(dir)).gestures.drag,
      FingerDrag.navigate,
    );
  });

  test(
    'closing a replaced editor preserves the current drawing focus',
    () async {
      final previous = StylusHost((_, _) {});
      final current = StylusHost((_, _) {});
      await previous.setDrawingFocus(true);
      await current.setDrawingFocus(false);
      await previous.setDrawingFocus(null);
      expect(focusChanges, [true, false]);
      await current.setDrawingFocus(null);
      expect(focusChanges, [true, false, null]);
    },
  );

  testWidgets('drawing focus stays active in overlays and restores on exit', (
    t,
  ) async {
    await t.runAsync(
      () => File('${dir.path}/brushes.json').writeAsString(
        jsonEncode({
          'gestures': {'focusedDrawing': true},
        }),
      ),
    );
    await open(t);
    for (int i = 0; i < 60 && focusChanges.isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    expect(focusChanges, [true]);
    await send(t, 'tools');
    await t.pumpAndSettle();
    expect(find.text('Drawing tools'), findsWidgets);
    expect(focusChanges, [true]);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await close(t);
    expect(focusChanges, [true, null]);
  });

  testWidgets(
    'inverted regular pen erases one stroke, cancellation restores ink and selected tip',
    (t) async {
      final doc = await open(t);
      final surface = find.byKey(const ValueKey('drawing-surface')),
          center = t.getCenter(surface);
      final pen = await t.createGesture(
        kind: PointerDeviceKind.stylus,
        pointer: 19,
      );
      await pen.down(center);
      await pen.up();
      await t.pump();
      final original = doc.read(256, 256);
      expect(original >>> 24, greaterThan(0));
      final tip = doc.tool, size = doc.size, nib = doc.nib;
      final inverse = await t.createGesture(
        kind: PointerDeviceKind.invertedStylus,
        pointer: 20,
      );
      await inverse.down(center);
      await t.pump();
      expect(doc.tool, DrawingTool.eraser);
      await inverse.cancel();
      await t.pump();
      expect(doc.read(256, 256), original);
      expect((doc.tool, doc.size, doc.nib), (tip, size, nib));
      final eraser = await t.createGesture(
        kind: PointerDeviceKind.invertedStylus,
        pointer: 21,
      );
      await eraser.down(center);
      await eraser.up();
      await t.pump();
      expect((doc.tool, doc.size, doc.nib), (tip, size, nib));
      expect(doc.read(256, 256) >>> 24, lessThan(original >>> 24));
      expect(doc.undoCount, 2);
      doc.undo();
      expect(doc.read(256, 256), original);
      await close(t);
    },
  );

  testWidgets(
    'lifting either end of the pen or hovering outside removes its preview',
    (t) async {
      final doc = await open(t);
      final surface = find.byKey(const ValueKey('drawing-surface'));
      final dynamic paper = t.state(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Paper'),
      );
      final center = t.getCenter(surface);
      for (final kind in [
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      ]) {
        final pen = await t.createGesture(kind: kind);
        await pen.addPointer(location: center);
        await pen.moveTo(center + const Offset(3, 0));
        await t.pump();
        expect(paper.hoverPoint, isNotNull);
        await pen.moveTo(t.getTopLeft(surface) - const Offset(2, 2));
        await t.pump();
        expect(paper.hoverPoint, isNull);
        await pen.moveTo(center);
        await t.pump();
        expect(paper.hoverPoint, isNotNull);
        await pen.removePointer();
        await t.pump();
        expect(paper.hoverPoint, isNull);
      }
      expect(doc.undoCount, 0);
      await close(t);
    },
  );
  testWidgets(
    'hardware key and Flutter motion toggle only once, Pencil gestures preserve active routes',
    (t) async {
      final doc = await open(t),
          surface = find.byKey(const ValueKey('drawing-surface'));
      final center = t.getCenter(surface);
      await t.tap(find.text('Pencil'));
      await t.pump();
      expect(doc.tool, DrawingTool.pencil);
      await send(t, 'primary');
      expect(doc.tool, DrawingTool.eraser);
      final hover = await t.createGesture(
        kind: PointerDeviceKind.stylus,
        pointer: 25,
        buttons: kPrimaryStylusButton,
      );
      await hover.addPointer(location: center);
      await hover.moveTo(center + const Offset(2, 0));
      await send(t, 'motionPrimary');
      expect(doc.tool, DrawingTool.eraser);
      await hover.removePointer();
      await send(t, 'toggleEraser');
      expect(doc.tool, DrawingTool.pencil);
      await send(t, 'previousTool');
      expect(doc.tool, DrawingTool.eraser);
      await t.tap(find.text('Pen'));
      await t.pump();
      await t.tap(find.byTooltip('Pen brushes'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(CheckedPopupMenuItem<Object>, 'Chisel'));
      await t.pumpAndSettle();
      expect(doc.nib, InkNib.chisel);
      await send(t, 'previousTool');
      expect(doc.nib, InkNib.direct);
      await send(t, 'previousTool');
      expect(doc.nib, InkNib.chisel);
      await send(t, 'tools');
      await t.pumpAndSettle();
      expect(find.text('Drawing tools'), findsWidgets);
      expect(activations.last, false);
      await send(t, 'primary');
      expect(doc.tool, DrawingTool.pen);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(activations.last, true);
      await send(t, 'colors');
      await t.pumpAndSettle();
      expect(find.text('Colors'), findsWidgets);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await send(t, 'adjustTip');
      await t.pumpAndSettle();
      expect(activations.last, false);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await close(t);
    },
  );
}
