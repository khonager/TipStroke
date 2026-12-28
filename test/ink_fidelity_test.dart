import 'dart:ui' show Size;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/main.dart' show DrawingPage;
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'wet_paint_test.dart' show paintTip;
import 'mask_path_test.dart' show roundStamp;
import 'image_stamp_test.dart' show texturedTip;
import 'studio_texture_test.dart' show pixels;
import 'support/canvas_snapshot.dart';

void _sameLayer(Sketch doc, List<int> expected, String phase) {
  expect(doc.width * doc.height, expected.length);
  for (int y = 0; y < doc.height; y++) {
    for (int x = 0; x < doc.width; x++) {
      final want = expected[y * doc.width + x];
      final actual = doc.read(x, y);
      if (actual != want) {
        fail(
          '$phase at ($x, $y) expected ${want.toRadixString(16)}, '
          'got ${actual.toRadixString(16)}',
        );
      }
    }
  }
}

// A single input packet exceeds the 32-sample bound. Fixed time deltas
// and turn points drive the real canvas speed filter and stabilized endpoint.
Future<void> _burst(
  WidgetTester t,
  CanvasSnapshot view, {
  bool hold = false,
}) async {
  const kind = PointerDeviceKind.stylus;
  const id = 37;
  var position = view.screen(68, 112);
  var time = const Duration(seconds: 1);
  await t.sendEventToBinding(
    PointerDownEvent(
      pointer: id,
      kind: kind,
      position: position,
      pressureMin: 0,
      pressureMax: 1,
      pressure: .94,
      tilt: .14,
      timeStamp: time,
    ),
  );
  for (int i = 1; i <= 48; i++) {
    final next = view.screen(68 + i * 6.0, 72 + (i % 10 - 5).abs() * 16.0);
    time += Duration(
      milliseconds: i == 48
          ? 23
          : i.isOdd
          ? 3
          : 11,
    );
    await t.sendEventToBinding(
      PointerMoveEvent(
        pointer: id,
        kind: kind,
        position: next,
        delta: next - position,
        pressureMin: 0,
        pressureMax: 1,
        pressure: .48 + (i % 8) * .07,
        tilt: .15 + (i % 5) * .08,
        timeStamp: time,
      ),
    );
    position = next;
  }
  if (hold) {
    final dynamic paper = view.paper;
    final speed = paper.filter.speed;
    await t.pump(const Duration(milliseconds: 700));
    expect(paper.shapeHold.fitted, isNotNull);
    final List<RevealPoint> fit = paper.shapeHold.adjust(
      const Offset(390, 115),
    );
    expect(fit.last.speed, speed);
  }
  await t.sendEventToBinding(
    PointerUpEvent(
      pointer: id,
      kind: kind,
      position: position,
      timeStamp: time + const Duration(milliseconds: 1),
    ),
  );
}

Future<void> _menu(WidgetTester t) async {
  await t.tap(find.byTooltip('Canvas actions'));
  await t.pumpAndSettle();
  await _choose(t, 'Brush rendering');
}

Future<void> _choose(WidgetTester t, String text) async {
  final target = find.text(text);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'a layer action at release fences deferred strokes on their own layer',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 424, height: 224));
      await t.binding.setSurfaceSize(const Size(1152, 720));
      await t.pumpAndSettle();
      final Sketch doc = view.paper.widget.doc;
      final tip = (await t.runAsync(texturedTip))!
        ..spacing = .23
        ..minWidth = .65;
      doc
        ..tool = DrawingTool.pen
        ..libraryBrush = tip
        ..size = 96
        ..color = 0xffe51e16;
      await t.pump();
      await _menu(t);
      await _choose(t, InkMode.frame.label);
      await _burst(t, view);
      expect(doc.wetStroke, isTrue);
      expect(
        doc.tiles,
        isEmpty,
        reason: 'burst should still be queued before frame',
      );
      await t.tap(find.byTooltip('Layers'));
      expect(doc.wetStroke, isFalse);
      expect(doc.hasPendingStamps, isFalse);
      await t.pumpAndSettle();
      final painted = pixels(doc);
      expect(painted.any((x) => x != 0), isTrue);
      await _choose(t, 'Add layer');
      expect(doc.activeLayer, 1);
      expect(doc.tiles, isEmpty);
      await _choose(t, '一');
      expect(doc.activeLayer, 0);
      _sameLayer(doc, painted, 'layer after switch');
      await t.tap(find.byTooltip('Close layers'));
      await t.pumpAndSettle();
      await _menu(t);
      expect(find.text('Compare last stroke'), findsNothing);
      await _choose(t, 'Standard');
      await view.close();
    },
  );

  test('private counter detects a missing stroke and additional scratch-only paint', () async {
    final doc = Sketch(width: 300, height: 256)
      ..tool = DrawingTool.pen
      ..libraryBrush = await texturedTip()
      ..size = 45
      ..retainLastStroke = true
      ..start(const Offset(55, 55), 1, 0, 0)
      ..finish();
    final original = pixels(doc);
    final replay = InkReplay.last(doc, doc.contactId, doc.artworkRevision)!;
    final scratch = replay.scratch(InkMode.baseline);
    final skipped = replay.measure(scratch);
    expect(skipped.changed, greaterThan(0));
    expect(skipped.different, skipped.changed);
    scratch
      ..start(const Offset(210, 210), 1, 0, 0)
      ..finish();
    expect(replay.measure(scratch).different, greaterThan(skipped.different));
    _sameLayer(doc, original, 'scratch only');
    doc.undo();
    expect(replay.valid, isFalse);
  });

  testWidgets('elastic fit reads the newest input after queue backpressure', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 424, height: 224));
    final Sketch doc = view.paper.widget.doc;
    doc
      ..tool = DrawingTool.pen
      ..inkMode = InkMode.preview
      ..libraryBrush = (await t.runAsync(texturedTip))!
      ..size = 150;
    doc.aids.elasticLine = true;
    await t.pump();
    await _burst(t, view, hold: true);
    await t.pumpAndSettle();
    expect(doc.wetStroke, isFalse);
    await view.close();
  });

  testWidgets(
    'compare a captured wet dual on its original pigment, privately',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(
        Sketch(width: 424, height: 224)
          ..tool = DrawingTool.pen
          ..size = 50
          ..color = 0xff4141ee
          ..start(const Offset(110, 60), 1, 0, 0)
          ..extend(const Offset(110, 190), 1, 0, 0)
          ..finish(),
      );
      await t.binding.setSurfaceSize(const Size(390, 844));
      await t.pumpAndSettle();
      final Sketch doc = view.paper.widget.doc;
      final tip = (await t.runAsync(paintTip))!
        ..secondary = (await t.runAsync(() => roundStamp(15, .31)))!
        ..independentMask = true
        ..stabilization = .18;
      tip.dynamics!.values.addAll({
        'speedSpacing': .1,
        'spacingJitter': .2,
        'wetVariation': .4,
      });
      doc
        ..tool = DrawingTool.pen
        ..libraryBrush = tip
        ..size = 25
        ..color = 0xffef1717;
      await t.pump();
      await _menu(t);
      expect(find.text('Compare last stroke'), findsNothing);
      await _choose(t, InkMode.preview.label);
      final base = pixels(doc);
      await _burst(t, view);
      await t.pumpAndSettle();
      final after = pixels(doc);
      final revision = doc.artworkRevision;
      final token = doc.undoToken;
      expect(after, isNot(base));
      await _menu(t);
      await t.tap(find.text('Compare last stroke'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 250));
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(doc.undoToken, same(token));
      _sameLayer(doc, after, 'cancelled check');
      await _choose(t, 'Compare last stroke');
      final report = find.textContaining('Different pixels vs painted layer');
      expect(report, findsOneWidget);
      expect(
        find.textContaining('48 moves · 50 accepted points'),
        findsOneWidget,
      );
      expect(find.textContaining('Pressure 0.48–0.97'), findsOneWidget);
      expect(
        find.textContaining('Input order and values match'),
        findsOneWidget,
      );
      for (final mode in InkMode.values) {
        expect(find.textContaining('${mode.label}   0'), findsOneWidget);
      }
      expect(find.text('Copy results'), findsOneWidget);
      await _choose(t, 'Close');
      await _choose(t, 'Standard');
      expect(doc.artworkRevision, revision);
      expect(doc.undoToken, same(token));
      expect(doc.undoCount, 1);
      _sameLayer(doc, after, 'private compare');
      doc.undo();
      _sameLayer(doc, base, 'undo');
      await t.pumpAndSettle();
      await _menu(t);
      expect(find.text('Compare last stroke'), findsNothing);
      await _choose(t, 'Standard');
      await view.close();
    },
  );

  testWidgets(
    'switching mode at lift preserves seeded additive ink, replay and autosave',
    (t) async {
      List<int>? reference;
      for (final mode in InkMode.values) {
        // Opening a fresh editor resets the color sequence for each mode.
        final view = CanvasSnapshot(t);
        await view.open(
          Sketch(width: 424, height: 224)
            ..tool = DrawingTool.pen
            ..size = 36
            ..color = 0xffff0000
            ..start(const Offset(212, 10), 1, 0, 0)
            ..extend(const Offset(212, 214), 1, 0, 0)
            ..finish(),
        );
        final file = t
            .widget<DrawingPage>(find.byType(DrawingPage))
            .sketchFile!;
        final Sketch doc = view.paper.widget.doc;
        final before = pixels(doc);
        final tip = (await t.runAsync(texturedTip))!
          ..linearEmission = true
          ..stampBlend = LayerBlendMode.add
          ..spacing = .15
          ..minWidth = .84
          ..stabilization = .22;
        tip.studio.buildUp = true;
        tip.dynamics!.values.addAll({
          'spacingJitter': .2,
          'speedSpacing': .25,
          'speedOpacity': .4,
        });
        expect(tip.emitsLinearLight, isTrue);
        doc
          ..inkMode = mode
          ..tool = DrawingTool.pen
          ..libraryBrush = tip
          ..size = 256
          ..color = 0xff00dc00;
        await t.pump();
        expect(doc.inkMode, mode);
        await _burst(t, view);

        // No pump between lift and the next command. Viewport and large
        // orange-guide contacts may open a passive menu without draining.
        // A mutating action still has to wait for the exact transaction.
        final next = InkMode.values[(mode.index + 1) % InkMode.values.length];
        if (doc.wetStroke) {
          doc.inkMode = next;
          expect(doc.inkMode, mode);
        }
        final buffered =
            mode == InkMode.viewport ||
            mode == InkMode.baseline ||
            mode == InkMode.sliced ||
            mode == InkMode.visible ||
            mode == InkMode.throughput;
        final stillDrawing = buffered && doc.wetStroke;
        await t.tap(find.byTooltip('Canvas actions'));
        expect(doc.wetStroke, stillDrawing);
        expect(doc.undoCount, stillDrawing ? 0 : 1);
        await view.settleInk();
        expect(doc.wetStroke, isFalse);
        expect(doc.hasPendingStamps, isFalse);
        expect(doc.undoCount, 1);
        await t.ensureVisible(find.text('Brush rendering'));
        await t.pumpAndSettle();
        await t.tap(find.text('Brush rendering'));
        await t.pumpAndSettle();
        await t.ensureVisible(find.text(next.label));
        await t.pumpAndSettle();
        await t.tap(find.text(next.label));
        await t.pumpAndSettle();
        expect(doc.inkMode, next);
        expect(doc.undoCount, 1);
        expect(doc.editableStrokeCount, 1);
        expect(
          [for (int y = 40; y < 184; y++) doc.read(212, y)]
              .any((p) => (p & 0xff0000) != 0 && (p & 0xff00) != 0),
          isTrue,
        );

        final expected = reference ??= pixels(doc);
        _sameLayer(doc, expected, '$mode after switch');
        final edit = doc.editLastStroke()!;
        final replay = edit.preview();
        await t.pumpAndSettle();
        expect(await replay, isTrue);
        _sameLayer(doc, expected, '$mode replay');
        edit.cancel();
        doc.undo();
        _sameLayer(doc, before, '$mode undo');
        doc.redo();
        _sameLayer(doc, expected, '$mode redo');
        await view.close();

        final reopened = Sketch();
        expect(await t.runAsync(() => SketchStore(file).open(reopened)), true);
        _sameLayer(reopened, expected, '$mode saved layer');
      }
    },
  );
}
