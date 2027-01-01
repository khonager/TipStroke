import 'package:ink_lab/tip_group_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';

import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/studio_icon.dart';
import 'package:ink_lab/tip_adjustment_stamp.dart';

import 'support/canvas_snapshot.dart';

void main() {
  setUp(() => rootBundle.evict('assets/brushes/android_presets.json'));
  testWidgets('Adjust tip opens presets first and can continue into Studio', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256), inkGroup: true);
    await t.tap(find.byKey(const ValueKey('dock-tools')));
    await t.pumpAndSettle();
    expect(find.text('Adjust tip'), findsNothing);
    await t.tapAt(const Offset(2, 2));
    await t.pumpAndSettle();
    await t.longPress(find.byKey(const ValueKey('tip-button-category:Inking')));
    await t.pumpAndSettle();
    final adjust = find.byKey(const ValueKey('tip-adjust'));
    expect(find.ancestor(of: adjust, matching: find.byType(CanvasDock)), findsOneWidget);
    await t.tap(adjust);
    await t.pumpAndSettle();
    expect(find.text('Tip Studio'), findsNothing);
    expect(find.byKey(const ValueKey('quick-tip-adjustments')), findsOneWidget);
    final Sketch doc = view.paper.widget.doc;
    final double scale = view.paper.base * view.paper.zoom;
    final original = doc.size;
    final opacity = doc.tipOpacity;
    await t.tap(find.byKey(const ValueKey('lock-screen')));
    await t.pumpAndSettle();
    expect(doc.tips.useScreenSize, isTrue);
    expect(doc.diameterAtScale(scale), closeTo(original, 1e-8));
    expect(doc.diameterAtScale(scale * 2), closeTo(original / 2, 1e-8));
    expect(doc.tipOpacity, opacity);
    await t.tap(find.byKey(const ValueKey('lock-canvas')));
    await t.pumpAndSettle();
    expect(doc.diameterAtScale(scale * 2), closeTo(original, 1e-8));
    await t.tap(find.text('Flex'));
    await t.pumpAndSettle();
    expect((view.paper.widget.doc as Sketch).activeBrush!.size, 26);
    await t.ensureVisible(find.text('Open Tip Studio'));
    await t.tap(find.text('Open Tip Studio'));
    await t.pumpAndSettle();
    expect(find.text('Tip Studio'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(adjust, findsOneWidget);
    await view.close();
  });

  testWidgets('moving pen hover leaves pinned tips and size drag available', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256), inkGroup: true);
    final doc = view.paper.widget.doc as Sketch;
    final pencil = find.byKey(const ValueKey('tip-button-category:Pens & Pencils'));
    for (var i = 0; i < 80 && pencil.hitTestable().evaluate().isEmpty; i++) {
      await view.cycle();
    }
    await t.longPress(find.byKey(const ValueKey('tip-button-category:Inking')));
    await t.pumpAndSettle();
    final pen = await t.createGesture(pointer: 31, kind: PointerDeviceKind.stylus);
    await pen.addPointer(location: view.screen(42, 128));
    await pen.moveTo(view.screen(44, 128));
    await t.pump();
    expect(view.paper.hoverPoint.value, isNotNull);
    final tap = await t.startGesture(t.getCenter(pencil));
    await pen.moveTo(view.screen(54, 128));
    await t.pump();
    await tap.up();
    await t.pumpAndSettle();
    expect(doc.activeBrush?.id, 'pencil-v1');
    expect(find.byType(TipAdjustmentStamp), findsNothing);
    final before = doc.size;
    final rail = t.getRect(find.byKey(const ValueKey('tip-Size')));
    final finger = await t.startGesture(rail.center);
    for (var i = 0; i < 4; i++) {
      await pen.moveTo(view.screen(64 + i * 5.0, 128));
      await finger.moveBy(const Offset(6, 0));
      await t.pump();
    }
    expect(doc.size, greaterThan(before));
    await finger.up();
    await pen.moveTo(view.screen(94, 128));
    await t.pump();
    expect(view.paper.hoverPoint.value.dx, closeTo(94, .01));
    expect(doc.undoCount, 0);
    await pen.removePointer();
    await view.close();
  });

  testWidgets('hover cannot take over a pinch, toolbox tap or tool choice', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256));
    final doc = view.paper.widget.doc as Sketch;
    final pen = await t.createGesture(pointer: 31, kind: PointerDeviceKind.stylus);
    final center = t.getCenter(view.canvas);
    await pen.addPointer(location: center);
    await pen.moveTo(center + const Offset(4, 0));
    await t.pump();
    expect(view.paper.hoverPoint.value, isNotNull);
    final zoom = view.paper.zoom as double;
    final a = await t.startGesture(center - const Offset(60, 0));
    final b = await t.startGesture(center + const Offset(60, 0));
    await pen.moveTo(center);
    await b.moveBy(const Offset(60, 0));
    await t.pump();
    expect(view.paper.hoverPoint.value, isNull);
    expect(view.paper.zoom, greaterThan(zoom));
    await a.up();
    await b.up();
    await t.pumpAndSettle();
    await pen.moveTo(center + const Offset(10, 0));
    await t.pump();
    expect(view.paper.hoverPoint.value, isNotNull);
    final tools = await t.startGesture(t.getCenter(find.byKey(const ValueKey('dock-tools'))));
    await pen.moveTo(center);
    await tools.up();
    await t.pumpAndSettle();
    expect(view.paper.hoverPoint.value, isNull);
    final smudge = await t.startGesture(t.getCenter(find.text('Smudge')));
    await pen.moveTo(center + const Offset(8, 0));
    await smudge.up();
    await t.pumpAndSettle();
    expect(doc.tool, DrawingTool.smudge);
    expect(doc.undoCount, 0);
    await pen.removePointer();
    await view.close();
  });

  testWidgets('a finger on Size can resize hover and a wet pen without lifting it', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256), inkGroup: true);
    final doc = view.paper.widget.doc as Sketch;
    await t.binding.setSurfaceSize(const Size(360,780));
    await t.pump();
    await t.longPress(find.byKey(const ValueKey('tip-button-category:Inking')));
    await t.pumpAndSettle();
    final rail = t.getRect(find.byKey(const ValueKey('tip-Size')));
    final pen = await t.createGesture(pointer: 31, kind: PointerDeviceKind.stylus);
    await pen.addPointer(location: view.screen(42,128));
    await pen.moveTo(view.screen(44,128));
    await t.pump();
    final hover = view.paper.hoverPoint.value;
    expect(hover, isNotNull);
    await t.tapAt(rail.centerLeft + Offset(rail.width*.24,0));
    await t.pump();
    final small = doc.size;
    expect(view.paper.hoverPoint.value, hover);
    await pen.down(view.screen(44,128));
    await pen.moveTo(view.screen(90,128), timeStamp: const Duration(milliseconds: 80));
    await t.pump();
    await t.tapAt(rail.centerLeft + Offset(rail.width*.46,0));
    await t.pump();
    expect(doc.size, greaterThan(small));
    expect(doc.wetStroke, isTrue);
    await pen.moveTo(view.screen(199,128), timeStamp: const Duration(milliseconds: 160));
    await pen.up();
    await t.pump();
    expect(doc.undoCount,1);
    expect(doc.read(56,138),0);
    expect(doc.read(175,138),isNot(0));
    await pen.removePointer();
    await view.close();
  });

  testWidgets('tapping the previous or a different tip returns from Tools to Draw', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256), inkGroup: true);
    final doc = view.paper.widget.doc as Sketch;
    Future<void> choose(String name) async {
      await t.tap(find.byKey(const ValueKey('dock-tools')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text(name));
      await t.tap(find.text(name));
      await t.pumpAndSettle();
    }

    Future<void> tip(String id) async {
      await t.tap(find.byKey(ValueKey('tip-button-category:${id == 'ink-v1' ? 'Inking' : id == 'pencil-v1' ? 'Pens & Pencils' : 'Digital'}')));
      await t.pumpAndSettle();
      expect(doc.libraryBrush?.id, id);
    }

    await tip('pencil-v1');
    await choose('Smudge');
    expect(doc.tool, DrawingTool.smudge);
    final pencil = find.byKey(const ValueKey('tip-button-category:Pens & Pencils'));
    bool selected() => t.widget<Semantics>(
      find.ancestor(of: pencil, matching: find.byType(Semantics)).first,
    ).properties.selected == true;
    expect(selected(), isFalse);
    await tip('pencil-v1');
    expect(selected(), isTrue);
    expect(doc.tool, DrawingTool.pen);
    await choose('Color push');
    doc.changeTipSize(42);
    doc.tipOpacity = .86;
    await tip('ink-v1');
    expect(doc.tool, DrawingTool.pen);
    expect(doc.colorPushTip, isFalse);
    await choose('Color push');
    expect(doc.size, 42);
    expect(doc.tipOpacity, .86);
    await choose('Hand');
    await tip('ink-v1');
    expect(view.paper.widget.drawingAction, isNull);
    await choose('Bucket fill');
    await tip('pencil-v1');
    expect(view.paper.widget.onColorPoint, isNull);
    expect(doc.tool, DrawingTool.pen);
    await view.close();
  });

  testWidgets('Smudge and Color push remember their tips and share the dock controls', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width:256,height:256));
    final doc = view.paper.widget.doc as Sketch;
    final tools = find.byKey(const ValueKey('dock-tools'));
    final strength = find.byKey(const ValueKey('tip-Strength'));
    Future<void> choose(String name, Finder icon) async {
      await t.tap(tools);
      await t.pumpAndSettle();
      await t.tap(find.text(name));
      await t.pumpAndSettle();
      expect(find.descendant(of:tools,matching:icon),findsOneWidget);
    }
    Finder glyph(StudioGlyph kind) => find.byWidgetPredicate((w) => w is StudioIcon && w.glyph == kind);
    await choose('Smudge',glyph(StudioGlyph.smudge));
    expect(doc.tool,DrawingTool.smudge);
    await t.longPress(tools);
    await t.pumpAndSettle();
    expect(strength,findsOneWidget);
    expect(find.byKey(const ValueKey('tip-Size')),findsOneWidget);
    expect(find.byType(BottomSheet),findsNothing);
    doc.changeTipSize(66);
    doc.tipOpacity=.37;
    await t.longPress(tools);
    await t.pumpAndSettle();
    expect(strength,findsNothing);
    await choose('Color push',glyph(StudioGlyph.push));
    expect(doc.colorPushTip,isTrue);
    expect(doc.tipOpacity,1);
    doc.changeTipSize(42);
    doc.tipOpacity=.86;
    await t.tap(find.byKey(const ValueKey('dock-eraser')));
    await t.pumpAndSettle();
    await t.longPress(tools);
    await t.pumpAndSettle();
    expect(strength,findsOneWidget);
    expect(doc.size,42);
    expect(doc.tipOpacity,.86);
    await choose('Smudge',glyph(StudioGlyph.smudge));
    expect(strength,findsOneWidget);
    expect(doc.size,66);
    expect(doc.tipOpacity,.37);
    await choose('Bucket fill',find.byIcon(Icons.format_color_fill_outlined));
    expect(strength, findsNothing);
    await t.tap(find.byKey(const ValueKey('dock-eraser')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('tip-Opacity')), findsOneWidget);
    await view.close();
  });

  testWidgets('one-stroke eraser ignores cancellation and returns after erasing ink', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256));
    final doc = view.paper.widget.doc as Sketch;
    final original = (doc.tool, doc.libraryBrush, doc.nib);
    final center = t.getCenter(view.canvas);
    await t.tapAt(center, kind: PointerDeviceKind.stylus);
    await t.pump();
    final eraser = find.byKey(const ValueKey('dock-eraser'));
    await t.tap(eraser);
    await t.pumpAndSettle();
    view.paper.widget.gestures
      ..oneStrokeEraser = true
      ..returnOnEmptyErase = false;
    await (await t.startGesture(center, kind: PointerDeviceKind.stylus)).cancel();
    await t.pump();
    expect(doc.tool, DrawingTool.eraser);
    await t.tapAt(center, kind: PointerDeviceKind.stylus);
    await t.pump();
    expect(doc.undoCount, 2);
    expect((doc.tool, doc.libraryBrush, doc.nib), original);
    await view.close();
  });

  testWidgets('only a completed empty erase returns to the previous tip', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256));
    final doc = view.paper.widget.doc as Sketch;
    final original = (doc.tool, doc.libraryBrush, doc.nib);
    final center = t.getCenter(view.canvas);
    await t.tapAt(center, kind: PointerDeviceKind.stylus);
    await t.pump();
    final eraser = find.byKey(const ValueKey('dock-eraser'));
    await t.tap(eraser);
    await t.pumpAndSettle();
    await t.tapAt(center, kind: PointerDeviceKind.stylus);
    await t.pump();
    expect(doc.tool, DrawingTool.eraser);
    final blank = center + const Offset(165, 165);
    await (await t.startGesture(blank, kind: PointerDeviceKind.stylus)).cancel();
    await t.pump();
    expect(doc.tool, DrawingTool.eraser);
    await t.tapAt(blank, kind: PointerDeviceKind.stylus);
    await t.pump();
    expect((doc.tool, doc.libraryBrush, doc.nib), original);
    final dynamic editor = t.state(find.byType(DrawingPage));
    for (final mode in ['fill', 'pick']) {
      editor.colorAction = mode;
      await t.tap(eraser);
      await t.pumpAndSettle();
      await t.tapAt(blank, kind: PointerDeviceKind.stylus);
      await t.pump();
      expect(editor.colorAction, mode);
    }
    final totals = editor.brushPrefs.activity.totals() as Map<String, int>;
    expect(totals['tool:Eraser'], 1);
    expect(totals['tool:Brush'], 1);
    await t.tap(eraser);
    await t.pumpAndSettle();
    view.paper.widget.gestures.returnOnEmptyErase = false;
    await t.tapAt(blank, kind: PointerDeviceKind.stylus);
    await t.pump();
    expect(doc.tool, DrawingTool.eraser);
    await view.close();
  });

  testWidgets('blank taps return from eraser in the margin and with finger drawing off', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 128));
    final doc = view.paper.widget.doc as Sketch;
    final original = doc.tool;
    final center = t.getCenter(view.canvas);
    final margin = center + const Offset(0, 245);
    expect(view.paper.canvasBounds.contains(view.paper.logical(
        t.renderObject<RenderBox>(view.canvas).globalToLocal(margin))), isFalse);
    await t.tapAt(center, kind: PointerDeviceKind.stylus);
    await t.pump();
    final eraser = find.byKey(const ValueKey('dock-eraser'));
    await t.tap(eraser);
    await t.pumpAndSettle();
    await (await t.startGesture(margin)).cancel();
    await t.dragFrom(margin, const Offset(32, 0));
    await t.pump();
    expect(doc.tool, DrawingTool.eraser);
    view.paper.widget.gestures.returnOnEmptyErase = false;
    await t.tapAt(margin);
    await t.pump();
    expect(doc.tool, DrawingTool.eraser);
    view.paper.widget.gestures.returnOnEmptyErase = true;
    await t.tapAt(margin, kind: PointerDeviceKind.stylus);
    await t.pump();
    expect(doc.tool, original);
    await t.tap(eraser);
    await t.pumpAndSettle();
    view.paper.widget.gestures.drag = FingerDrag.navigate;
    await t.tapAt(center);
    await t.pump();
    expect(doc.tool, DrawingTool.eraser);
    await t.tapAt(center + const Offset(85, 0));
    await t.pump();
    expect(doc.tool, original);
    await view.close();
  });

  testWidgets('eraser hover stays an outline after lifting the pen and pausing', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 128, height: 128));
    final center = t.getCenter(view.canvas);
    final pen = await t.startGesture(center, kind: PointerDeviceKind.stylus);
    await pen.up();
    await t.pump();
    await t.tap(find.byKey(const ValueKey('dock-eraser')));
    await t.pumpAndSettle();
    final doc = view.paper.widget.doc as Sketch;
    await pen.down(center);
    await pen.up();
    await t.pump();
    expect(doc.tool, DrawingTool.eraser);
    final revision = doc.artworkRevision;
    await pen.moveTo(center + const Offset(12, 0));
    await t.pump();
    expect(view.paper.hoverPoint.value, isNotNull);
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(TipAdjustmentStamp), findsNothing);
    expect(view.paper.hoverPoint.value, isNotNull);
    expect(doc.artworkRevision, revision);
    await pen.removePointer();
    await t.pump();
    expect(view.paper.hoverPoint.value, isNull);
    await view.close();
  });

  testWidgets('Eraser shares the dock sliders and keeps its own settings', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    final seed = Sketch(width: 128, height: 128)..setBackground(0xffffffff, 1);
    await view.open(seed, inkGroup: true);
    await t.binding.setSurfaceSize(const Size(360, 780));
    await t.pump();
    final doc = view.paper.widget.doc as Sketch;
    final eraser = find.byKey(const ValueKey('dock-eraser'));
    final brush = find.bySemanticsIdentifier('editor-current-tip');
    final size = find.byKey(const ValueKey('tip-Size'));
    final opacity = find.byKey(const ValueKey('tip-Opacity'));
    final brushSettings = (doc.size, doc.tipOpacity);
    final eraserBounds = t.getRect(eraser);
    expect(
      t.getSemantics(eraser),
      containsSemantics(
        isButton: true,
        hasTapAction: true,
        hasLongPressAction: true,
      ),
    );
    Finder readout(String value) =>
        find.descendant(of: eraser, matching: find.text(value));

    await t.tap(eraser);
    await t.pump();
    expect(doc.tool, DrawingTool.eraser);
    expect(size, findsNothing);
    await t.tap(brush);
    await t.pump();
    final held = await t.startGesture(t.getCenter(eraser));
    await t.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await t.pump();
    expect(doc.tool, DrawingTool.eraser);
    expect(t.getRect(eraser), eraserBounds);
    final adjust = t.getRect(find.byKey(const ValueKey('tip-adjust')));
    expect(t.getRect(size).right, adjust.left);
    expect(adjust.right, t.getRect(opacity).left);
    expect(find.byTooltip('Close search'), findsNothing);
    final oldSize = doc.size;
    await held.moveTo(t.getCenter(size));
    await t.pump();
    expect(doc.size, greaterThan(oldSize));
    expect(readout('${doc.size.round()} px'), findsOneWidget);
    expect(find.byType(TipAdjustmentStamp), findsOneWidget);
    final center = t.getCenter(view.canvas);
    final image = await view.pixels();
    expect(image(center.dx.floor(), center.dy.floor()), 0xffffffff);
    expect(doc.read(64, 64), 0);
    await held.up();
    await t.pump();

    await t.tap(opacity);
    await t.pump();
    expect(doc.tipOpacity, inInclusiveRange(.51, .54));
    expect(readout('${(doc.tipOpacity * 100).round()}%'), findsOneWidget);
    final eraserSettings = (doc.size, doc.tipOpacity);
    await t.pump(const Duration(milliseconds: 301));
    expect(find.text('Eraser'), findsNothing);
    expect(find.byType(TipAdjustmentStamp), findsNothing);
    await t.longPress(eraser);
    await t.pump();
    expect(size, findsNothing);

    await t.tap(brush);
    await t.pump();
    expect((doc.size, doc.tipOpacity), brushSettings);
    await t.longPress(eraser);
    await t.pump();
    expect((doc.size, doc.tipOpacity), eraserSettings);
    expect(size, findsOneWidget);
    await t.binding.setSurfaceSize(const Size(1024, 768));
    await t.pump();
    final landscapeDock = t.getRect(find.byType(CanvasDock));
    expect(t.getRect(size).top, landscapeDock.top);
    expect(t.getRect(opacity).bottom, landscapeDock.bottom);
    expect(t.getRect(size).center.dx, t.getRect(opacity).center.dx);
    expect(t.getRect(size).bottom, lessThanOrEqualTo(t.getRect(opacity).top));
    await t.tap(brush);
    await t.pump();
    expect(size, findsOneWidget);
    expect((doc.size, doc.tipOpacity), brushSettings);
    await t.tap(eraser);
    await t.pump();
    expect((doc.size, doc.tipOpacity), eraserSettings);
    for (
      var i = 0;
      i < 80 &&
          find.byKey(const ValueKey('tip-button-category:Inking')).evaluate().isEmpty;
      i++
    ) {
      await view.cycle();
    }
    await t.tap(eraser);
    await t.pumpAndSettle();
    expect(t.widget<TipGroupPicker>(find.byType(TipGroupPicker)).groupData.erasing, isTrue);
    expect(size, findsOneWidget);
    await view.close();
  });

  testWidgets('a tap equips a group representative and its chevron opens the expanded library', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 128, height: 128), inkGroup: true);
    final doc = view.paper.widget.doc as Sketch;
    Finder tip(String id) => find.byKey(ValueKey('tip-button-category:${id == 'ink-v1' ? 'Inking' : id == 'pencil-v1' ? 'Pens & Pencils' : 'Digital'}'));
    final ink = tip('ink-v1'), pencil = tip('pencil-v1');
    for (var i = 0; i < 80 && pencil.hitTestable().evaluate().isEmpty; i++) {
      await view.cycle();
    }

    await t.tap(ink);
    await t.pump();
    expect(doc.activeBrush?.id, 'ink-v1');
    await t.longPress(ink);
    await t.pump();
    final size = find.byKey(const ValueKey('tip-Size'));
    expect(size, findsOneWidget);
    final samples = [
      for (final swatch in [ink, pencil])
        find.descendant(of: swatch, matching: find.byType(RawImage)),
    ];
    for (var i = 0; i < 80; i++) {
      if (samples.every((sample) => t.widget<RawImage>(sample).image != null)) {
        break;
      }
      await view.cycle();
    }
    final images = [
      for (final sample in samples) t.widget<RawImage>(sample).image,
    ];
    final bounds = [for (final sample in samples) t.getRect(sample)];
    expect(images, everyElement(isNotNull));

    await t.tap(pencil);
    await t.pump();
    expect(doc.activeBrush?.id, 'pencil-v1');
    expect(size, findsOneWidget);
    expect(find.byTooltip('Close search'), findsNothing);
    expect(t.getSemantics(pencil), containsSemantics(isSelected: true));
    for (final (index, sample) in samples.indexed) {
      expect(
        identical(t.widget<RawImage>(sample).image, images[index]),
        isTrue,
      );
      expect(t.getRect(sample), bounds[index]);
    }

    await t.pumpAndSettle();
    expect(find.byTooltip('Open tip library'), findsNothing);
    await t.tap(pencil);
    await t.pumpAndSettle();
    final compact = t.getCenter(find.byKey(const ValueKey('group-tip-pencil-v1')));
    await t.tap(find.byTooltip('Open tip library'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Close search'), findsNothing);
    final expanded = find.byKey(const ValueKey('expanded-Pens & Pencils-pencil-v1'));
    expect(expanded.hitTestable(), findsOneWidget);
    expect((t.getCenter(expanded) - compact).distance, lessThan(1));
    expect(find.byTooltip('Collapse library'), findsOneWidget);
    await t.tap(find.byTooltip('Manage library'));
    await t.pumpAndSettle();
    expect(find.text('Other library tools'), findsNothing);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Search tips'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'dither');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('expanded-Digital-pixel-dither-v1')).hitTestable());
    await t.pumpAndSettle();
    expect(doc.activePixelTip?.id, 'pixel-dither-v1');
    expect(ink, findsOneWidget);
    expect(pencil, findsOneWidget);
    expect(tip('pixel-dither-v1'), findsOneWidget);
    await t.tap(tip('pixel-dither-v1'));
    await t.pumpAndSettle();
    expect(size.hitTestable(), findsOneWidget);
    await t.tap(size);
    await t.pump();
    expect(doc.size, 6);
    await t.longPress(tip('pixel-dither-v1'));
    await t.pump();
    expect(size, findsNothing);

    await view.close();
  });

  testWidgets('tip adjustments stay through ink and close on a desk tap', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 128, height: 128), inkGroup: true);
    await t.binding.setSurfaceSize(const Size(360, 780));
    await t.pump();
    final ink = find.byKey(const ValueKey('tip-button-category:Inking'));
    for (var i = 0; i < 80 && ink.hitTestable().evaluate().isEmpty; i++) {
      await view.cycle();
    }
    expect(ink.hitTestable(), findsOneWidget);
    final tip = find.bySemanticsIdentifier('editor-current-tip');
    final button = t.getSemantics(tip);
    expect(button.label, isNotEmpty);
    expect(button.label, isNot(startsWith('Tips · ')));
    expect(
      button,
      containsSemantics(isButton: true, isImage: false, hasTapAction: true),
    );
    final size = find.byKey(const ValueKey('tip-Size'));
    final opacity = find.byKey(const ValueKey('tip-Opacity'));
    expect(size, findsNothing);
    expect(
      t.getCenter(tip).dy,
      closeTo(t.getCenter(find.byKey(const ValueKey('dock-eraser'))).dy, 2),
    );
    final held = await t.startGesture(t.getCenter(tip));
    await t.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await t.pump();
    final dock = t.getRect(find.byType(CanvasDock));
    final sizeTrack = t.getRect(size);
    final track = t.getRect(opacity);
    expect(sizeTrack.top, dock.top);
    expect(sizeTrack.left, dock.left);
    expect(track.right, dock.right);
    final adjust = t.getRect(find.byKey(const ValueKey('tip-adjust')));
    expect(sizeTrack.right, adjust.left);
    expect(adjust.right, track.left);
    expect(sizeTrack.size, track.size);
    expect(find.text('Size'), findsNothing);
    expect(find.text('Opacity'), findsNothing);
    expect(
      t.getSemantics(find.bySemanticsLabel('Size')),
      containsSemantics(hasIncreaseAction: true, hasDecreaseAction: true),
    );
    expect(opacity, findsOneWidget);
    await held.moveTo(track.centerLeft + Offset(track.width * .35, 0));
    await t.pump();
    await held.up();
    await t.pump();
    expect(view.paper.widget.doc.tipOpacity, inInclusiveRange(.2, .5));

    expect(size, findsOneWidget);
    expect(opacity, findsOneWidget);
    expect(find.byTooltip('Close search'), findsNothing);

    final pen = await t.startGesture(
      view.screen(50, 50),
      kind: PointerDeviceKind.stylus,
    );
    await pen.moveTo(view.screen(75, 50));
    await pen.up();
    await t.pump();
    expect(view.paper.widget.doc.canUndo, isTrue);
    expect(size, findsOneWidget);
    await t.tapAt(view.screen(60, 60), kind: PointerDeviceKind.stylus);
    await t.pump();
    expect(size, findsOneWidget);

    final desk = view.screen(64, 0) - const Offset(0, 25);
    await t.dragFrom(desk, const Offset(30, 0));
    await t.pump();
    expect(size, findsOneWidget);
    await t.tapAt(desk);
    await t.pump();
    expect(size, findsNothing);
    final inkSample = find.descendant(of: ink, matching: find.byType(RawImage));
    for (
      var i = 0;
      i < 80 && t.widget<RawImage>(inkSample).image == null;
      i++
    ) {
      await view.cycle();
    }
    final inkImage = t.widget<RawImage>(inkSample).image;
    expect(inkImage, isNotNull);
    final inactive = await t.startGesture(t.getCenter(ink));
    await t.pump(kLongPressTimeout + const Duration(milliseconds: 20));
    await t.pump();
    final doc = view.paper.widget.doc as Sketch;
    expect(doc.activeBrush?.id, 'ink-v1');
    final opacityRect = t.getRect(opacity);
    await inactive.moveTo(
      opacityRect.centerLeft + Offset(opacityRect.width * .7, 0),
    );
    await inactive.up();
    await t.pump();
    expect(doc.tipOpacity, inInclusiveRange(.6, .9));
    await t.pump(const Duration(milliseconds: 301));
    expect(identical(t.widget<RawImage>(inkSample).image, inkImage), isTrue);
    await t.longPress(tip);
    await t.pump();
    expect(size, findsNothing);
    await t.tap(tip);
    await t.pumpAndSettle();
    expect(find.byTooltip('Open tip library'), findsOneWidget);
    await view.close();
  });
}
