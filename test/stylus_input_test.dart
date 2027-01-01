import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/gestures.dart' show kPrimaryStylusButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/photo_layer.dart';
import 'package:image/image.dart' as img;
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
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(StylusHost.channel, null);
    dir.deleteSync(recursive: true);
  });
  test('preview exclusion follows editor focus and rounds outwards', () {
    final handles = <Object?>[];
    messenger.setMockMethodCallHandler(StylusHost.channel, (call) async {
      if (call.method == 'setPreviewHandle') handles.add(call.arguments);
      return null;
    });
    final host = StylusHost((_, _) {});
    const bounds = Rect.fromLTRB(0, 25.5, 88, 121.5);
    host.setPreviewHandle(bounds);
    expect(handles, isEmpty);
    host.setActive(true);
    host.setPreviewHandle(bounds);
    host.setActive(false);
    host.setActive(true);
    final reference = Object();
    host.setPreviewHandle(const Rect.fromLTRB(200, 50, 244, 98), owner: reference);
    host.setPreviewHandle(null);
    host.setPreviewHandle(null, owner: reference);
    host.setActive(false);
    expect(handles, [
      [0, 25, 88, 122],
      [0, 25, 88, 122],
      [0, 25, 88, 122, 200, 50, 244, 98],
      [200, 50, 244, 98],
      null,
    ]);
  });

  Future<void> send(WidgetTester t, String value, {String method = 'shortcut'}) async {
    await messenger.handlePlatformMessage(
      StylusHost.channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(
          method,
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
    final dynamic editor = t.state(find.byType(DrawingPage));
    final prefs = editor.brushPrefs as BrushPreferences;
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
    // Pump the fake clock between IO turns so queued preference saves
    // (including writes scheduled by dispose) finish before teardown.
    var done = false;
    prefs.drained.then((_) => done = true);
    for (var i = 0; !done && i < 250; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump();
    }
    expect(done, isTrue, reason: 'Pen preference writes still pending');
    expect(activations.last, false);
  }

  test(
    'saved Flutter stylus shortcuts override defaults',
    () async {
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

  test('older Flutter gesture preferences continue to load', () async {
    await File('${dir.path}/brushes.json').writeAsString(jsonEncode({
      'gestures': {
        'focusedDrawing': false, 'imageSnapAngle': 30, 'smudge': .8,
        'holdMs': 620, 'drag': 'redo', 'three': 'none', 'rotationLocked': true,
      },
    }));
    final initial = (await BrushPreferences.load(dir)).gestures;
    expect(initial.focusedDrawing, isFalse);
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
    expect(saved.smudge, .2);
    expect(saved.holdMs, GestureOptions().holdMs);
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

  testWidgets('Android exit, lost proximity and moving onto UI clear the rim', (t) async {
    final doc = await open(t);
    final dynamic editor = t.state(find.byType(DrawingPage));
    final paper = editor.surface.currentState;
    final center = t.getCenter(find.byKey(const ValueKey('drawing-surface')));
    final pen = await t.createGesture(kind: PointerDeviceKind.stylus);
    await pen.addPointer(location: center);
    await pen.moveTo(center + const Offset(2, 0));
    await t.pump();
    expect(paper.hoverPoint.value, isNotNull);
    await t.pump(const Duration(milliseconds: 800));
    await send(t, '', method: 'hoverAlive');
    await t.pump(const Duration(milliseconds: 800));
    expect(paper.hoverPoint.value, isNotNull);
    await send(t, '', method: 'hoverExit');
    await send(t, '', method: 'hoverAlive');
    expect(paper.hoverPoint.value, isNull);
    await pen.moveTo(center);
    await t.pump(const Duration(milliseconds: 800));
    await pen.moveTo(center + const Offset(5, 0));
    await t.pump(const Duration(milliseconds: 800));
    expect(paper.hoverPoint.value, isNotNull);
    await t.pump(const Duration(milliseconds: 500));
    expect(paper.hoverPoint.value, isNull);
    await pen.moveTo(center);
    await t.pump();
    expect(paper.hoverPoint.value, isNotNull);
    await pen.moveTo(t.getCenter(find.byKey(const ValueKey('dock-tools'))));
    await t.pump();
    expect(paper.hoverPoint.value, isNull);
    expect(doc.undoCount, 0);
    await pen.removePointer();
    await close(t);
  });

  testWidgets('Android pen exit clears a slider hint but leaves a finger drag active', (t) async {
    final doc = await open(t);
    await t.longPress(find.byKey(const ValueKey('tip-button-category:Pens & Pencils')));
    await t.pumpAndSettle();
    final rail = t.getRect(find.byKey(const ValueKey('tip-Size')));
    final dynamic editor = t.state(find.byType(DrawingPage));
    final value = editor.surface.currentState.widget.tipValue;
    final pen = await t.createGesture(kind: PointerDeviceKind.stylus);
    await pen.addPointer(location: rail.center);
    await pen.moveTo(rail.center + const Offset(2, 0));
    await t.pump();
    expect(value.value, isNotNull);
    await send(t, '', method: 'hoverExit');
    expect(value.value, isNull);
    await pen.moveTo(rail.center);
    final finger = await t.startGesture(rail.center);
    await send(t, '', method: 'hoverExit');
    expect(value.value, isNotNull);
    final before = doc.size;
    await finger.moveBy(rail.width > rail.height ? const Offset(24, 0) : const Offset(0, -24));
    await finger.up();
    await t.pumpAndSettle();
    expect(doc.size, greaterThan(before));
    await pen.removePointer();
    await close(t);
  });

  testWidgets('hover shortcuts switch pins and resize without finger input', (t) async {
    await t.runAsync(() async {
      final prefs = await BrushPreferences.load(dir);
      prefs.gestures
        ..primary = PenShortcut.nextTip
        ..secondary = PenShortcut.tipControls;
      await prefs.save();
    });
    final doc = await open(t);
    final dynamic editor = t.state(find.byType(DrawingPage));
    final pins = (editor.brushPrefs as BrushPreferences).toolbarGroups.values.toList();
    final paper = editor.surface.currentState;
    final center = t.getCenter(find.byKey(const ValueKey('drawing-surface')));
    final pen = await t.createGesture(pointer: 31, kind: PointerDeviceKind.stylus);
    await pen.addPointer(location: center);
    await pen.moveTo(center + const Offset(2, 0));
    await t.pump();
    final hover = paper.hoverPoint.value;
    expect(hover, isNotNull);
    await send(t, 'secondary');
    final rail = find.byKey(const ValueKey('tip-Size'));
    expect(rail, findsOneWidget);
    final index = pins.indexWhere((tip) => tip.id == doc.activeBrush?.id);
    await send(t, 'primary');
    expect(doc.activeBrush?.id, pins[(index + 1) % pins.length].id);
    final before = doc.size;
    await send(t, 'sizeUp');
    expect(doc.size, greaterThan(before));
    await send(t, 'sizeFinished');
    await send(t, 'secondary');
    expect(rail, findsNothing);
    expect(paper.hoverPoint.value, hover);
    expect(doc.undoCount, 0);
    await pen.removePointer();
    await close(t);
  });

  testWidgets('size keys use the mounted rail without interrupting ink', (t) async {
    final doc = await open(t);
    final initial = doc.size;
    await send(t, 'sizeUp');
    expect(doc.size, initial);
    await t.longPress(find.bySemanticsIdentifier('editor-current-tip'));
    await t.pumpAndSettle();
    final center = t.getCenter(find.byKey(const ValueKey('drawing-surface')));
    final pen = await t.startGesture(center, kind: PointerDeviceKind.stylus);
    await send(t, 'sizeUp');
    expect(doc.size, greaterThan(initial));
    expect(doc.wetStroke, isTrue);
    final enlarged = doc.size;
    await send(t, 'sizeDown');
    expect(doc.size, lessThan(enlarged));
    await send(t, 'sizeFinished');
    await pen.moveTo(center + const Offset(45, 0));
    await pen.up();
    await t.pump();
    expect(doc.undoCount, 1);
    await close(t);
  });

  testWidgets('Apple Pencil follows system actions by default', (t) async {
    final doc = await open(t);
    await send(t, 'toggleEraser', method: 'pencilTap');
    expect(doc.tool, DrawingTool.eraser);
    await send(t, 'previousTool', method: 'pencilSqueeze');
    expect(doc.tool, DrawingTool.pen);
    await close(t);
  });

  testWidgets('custom Pencil and Android keyboard pen bindings survive migration', (t) async {
    await t.runAsync(() => File('${dir.path}/brushes.json').writeAsString(
      jsonEncode({
        'gestures': {
          'systemPencilActions': false,
          'primary': 'none',
          'secondary': 'eraser',
          'tabletButtons': {LogicalKeyboardKey.pageUp.keyLabel: 'eraser'},
        },
      }),
    ));
    final doc = await open(t);
    await send(t, 'toggleEraser', method: 'pencilTap');
    expect(doc.tool, DrawingTool.pen);
    await send(t, 'colors', method: 'pencilSqueeze');
    expect(doc.tool, DrawingTool.eraser);
    await t.sendKeyDownEvent(LogicalKeyboardKey.pageUp);
    await t.pump();
    expect(doc.tool, DrawingTool.pen);
    await t.sendKeyRepeatEvent(LogicalKeyboardKey.pageUp);
    await t.sendKeyUpEvent(LogicalKeyboardKey.pageUp);
    await t.pump();
    expect(doc.tool, DrawingTool.pen);
    await close(t);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('previous tool keeps a failed photo move available to retry', (
    t,
  ) async {
    final doc = await open(t);
    await t.tap(find.byKey(const ValueKey('dock-select')));
    await t.pump();
    final bytes = img.encodePng(
      img.Image(width: 8, height: 8)..setPixelRgba(1, 1, 255, 40, 20, 255),
    );
    final photo = PhotoLayer.fromMetadata({
      'width': 8,
      'height': 8,
      'imageBytes': bytes.length,
      'masks': [],
      'x': 4,
      'y': 4,
      'scale': 1,
      'angle': 0,
      'stretchX': 1,
      'stretchY': 1,
      'filtered': false,
    }, bytes);
    expect(
      await t.runAsync(() => doc.placePhoto(0, photo, importing: true)),
      true,
    );
    doc.selection = const Rect.fromLTWH(0, 0, 8, 8);
    expect(doc.beginFloatingMove(), true);
    doc.previewFloatingMove(const Offset(10, 0));
    final before = doc.undoCount;
    final original = Uint8List.fromList(photo.original);
    photo.original.fillRange(0, original.length, 0);
    await send(t, 'previousTool');
    for (
      var i = 0;
      i < 80 &&
          find.textContaining('Could not place the image').evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    expect(find.textContaining('Could not place the image'), findsOneWidget);
    expect(doc.tool, DrawingTool.select);
    expect(doc.hasFloatingMove, true);
    expect(doc.undoCount, before);
    photo.original.setAll(0, original);
    await send(t, 'previousTool');
    for (var i = 0; i < 100 && doc.hasFloatingMove; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
    }
    expect(doc.hasFloatingMove, false);
    expect(doc.tool, DrawingTool.pen);
    expect(doc.undoCount, before + 1);
    expect(doc.layerPixel(0, 11, 1), 0xffff2814);
    await close(t);
  });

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

  testWidgets('smudge coalesces move bursts, flushes on lift and rolls back on cancel', (t) async {
    final doc = await open(t);
    final surface = find.byKey(const ValueKey('drawing-surface'));
    final center = t.getCenter(surface);
    final paper = t.state(find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Paper')) as dynamic;
    final start = paper.logical(center - t.getTopLeft(surface)) as Offset;
    doc.tool = DrawingTool.pen;
    doc.size = 12;
    doc.start(start, 1, 0, 0);
    doc.finish();
    final before = doc.encode();
    doc.tool = DrawingTool.smudge;
    doc.size = 32;
    final pen = await t.createGesture(kind: PointerDeviceKind.stylus);
    await pen.down(center);
    for (var x = 1; x <= 20; x++) {
      await pen.moveTo(center + Offset(x.toDouble(), 0));
    }
    expect(doc.encode(), before);
    await pen.up();
    await t.pump();
    expect(doc.encode(), isNot(before));
    expect(doc.undoCount, 2);
    doc.undo();
    expect(doc.encode(), before);
    await pen.down(center);
    await pen.moveTo(center + const Offset(15, 0));
    await t.pump();
    expect(doc.encode(), isNot(before));
    await pen.moveTo(center + const Offset(20, 0));
    await pen.cancel();
    await t.pump();
    expect(doc.encode(), before);
    expect(doc.undoCount, 1);
    await close(t);
  });

  testWidgets(
    'lifting either end of the pen or hovering outside removes its preview',
    (t) async {
      final doc = await open(t);
      final surface = find.byKey(const ValueKey('drawing-surface'));
      final dynamic paper = t.state(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Paper'),
      );
      final center = t.getCenter(surface);
      await t.pumpAndSettle();
      final artwork = find.descendant(of: surface, matching: find.byType(CustomPaint)).first;
      final initialPainter = t.widget<CustomPaint>(artwork).painter;
      final boundary = t.renderObject<RenderRepaintBoundary>(
        find.ancestor(of: artwork, matching: find.byType(RepaintBoundary)).first,
      );
      final recordedArtwork = boundary.debugLayer!.firstChild;
      expect(recordedArtwork, isNotNull);
      for (final kind in [
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      ]) {
        final pen = await t.createGesture(kind: kind);
        await pen.addPointer(location: center);
        await pen.moveTo(center + const Offset(3, 0));
        await t.pump();
        expect(paper.hoverPoint.value, isNotNull);
        await pen.moveTo(t.getTopLeft(surface) - const Offset(2, 2));
        await t.pump();
        expect(paper.hoverPoint.value, isNull);
        await pen.moveTo(center);
        await t.pump();
        expect(paper.hoverPoint.value, isNotNull);
        await pen.removePointer();
        await t.pump();
        expect(paper.hoverPoint.value, isNull);
      }
      expect(t.widget<CustomPaint>(artwork).painter, same(initialPainter),
          reason: 'Moving the brush cursor should leave the artwork painter in place');
      expect(boundary.debugLayer!.firstChild, same(recordedArtwork),
          reason: 'Hovering should reuse the recorded artwork');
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
      await t.tap(find.bySemanticsIdentifier('editor-current-tip'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Open tip library'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Collapse library'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('expanded-Pens & Pencils-pencil-v1')));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsIdentifier('editor-current-tip'));
      await t.pumpAndSettle();
      await t.pump();
      expect(doc.activeBrush?.id, 'pencil-v1');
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
      expect(doc.activeBrush?.id, 'pencil-v1');
      await send(t, 'previousTool');
      expect(doc.tool, DrawingTool.eraser);
      await t.tap(find.bySemanticsIdentifier('editor-current-tip'));
      await t.pump();
      expect(doc.activeBrush?.id, 'pencil-v1');
      expect(find.byTooltip('Open tip library'), findsNothing);
      await t.tap(find.bySemanticsIdentifier('editor-current-tip'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Open tip library'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Collapse library'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('expanded-Pens & Pencils-ink-v1')));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsIdentifier('editor-current-tip'));
      await t.pumpAndSettle();
      expect(doc.activeBrush?.id, 'ink-v1');
      await send(t, 'previousTool');
      expect(doc.activeBrush?.id, 'pencil-v1');
      await send(t, 'previousTool');
      expect(doc.activeBrush?.id, 'ink-v1');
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
      expect(find.byKey(const ValueKey('color-palette')), findsOneWidget);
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
