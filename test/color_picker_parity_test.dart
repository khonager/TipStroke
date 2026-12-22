import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/photo_layer.dart';
import 'package:ink_lab/color_tools.dart';
import 'package:ink_lab/drawing_palette.dart';
import 'package:ink_lab/hsv_surface.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/tool_dock.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/sketch.dart';
import 'support/canvas_snapshot.dart';
import 'support/pending_io.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('choosing ink while erasing restores the last ink tool', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256));
    final Sketch doc = view.paper.widget.doc;
    final eraser = find.byKey(const ValueKey('dock-eraser'));
    Future<void> erase() async {
      await t.tap(eraser);
      await t.pumpAndSettle();
      expect(doc.tool, DrawingTool.eraser);
    }

    Future<void> choose(String name) async {
      await t.tap(find.byKey(const ValueKey('dock-tools')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text(name));
      await t.tap(find.text(name));
      await t.pumpAndSettle();
    }

    final pencil = find.byKey(const ValueKey('tip-button-category:Pens & Pencils'));
    for (var i = 0; i < 80 && pencil.hitTestable().evaluate().isEmpty; i++) {
      await view.cycle();
    }
    await t.tap(pencil);
    await t.pumpAndSettle();
    expect(doc.libraryBrush?.id, 'pencil-v1');
    await erase();
    await t.tap(find.byTooltip('Colors'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Close colors'));
    await t.pumpAndSettle();
    expect(doc.tool, DrawingTool.eraser);
    view.paper.widget.onShortcut(PenShortcut.pick, const Offset(12, 12));
    await t.pumpAndSettle();
    expect(doc.tool, DrawingTool.pen);
    expect(doc.libraryBrush?.id, 'pencil-v1');

    await choose('Lasso fill');
    await choose('Blur');
    await erase();
    await t.tap(find.byTooltip('Colors'));
    await t.pumpAndSettle();
    await t.enterText(find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Hex',
    ), 'CA5030');
    t.testTextInput.hide();
    await t.tap(find.byTooltip('Close colors'));
    await t.pumpAndSettle();
    expect(doc.color, 0xffca5030);
    expect(view.paper.widget.drawingAction, DrawingAction.lassoFill);

    await choose('Bucket fill');
    await erase();
    final shelf = t.widget<QuickColorShelf>(find.byType(QuickColorShelf));
    shelf.onSelected(0xff00cc99);
    await t.pumpAndSettle();
    expect(doc.color, 0xff00cc99);
    expect(view.paper.widget.onColorPoint, isNotNull);
    expect(doc.tool, DrawingTool.pen);

    await t.tap(find.byTooltip('Cancel'));
    await t.pumpAndSettle();
    await erase();
    shelf.onSelected(0xff001122);
    await t.pumpAndSettle();
    expect(doc.tool, DrawingTool.pen);
    expect(view.paper.widget.onColorPoint, isNull);
    expect(doc.libraryBrush?.id, 'pencil-v1');
    await view.close();
  });

  testWidgets('Colors creates a linked layer and recolors visible paint through the editor', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 48, height: 48));
    final Sketch doc = view.paper.widget.doc;
    final hex = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Hex');
    Future<void> pick(String value, Finder button) async {
      await t.tap(find.byTooltip('Colors'));
      await t.pumpAndSettle();
      await t.enterText(hex, value);
      t.testTextInput.hide();
      if (button.evaluate().isEmpty) {
        await t.tap(find.byTooltip('Expand color history'));
        await t.pumpAndSettle();
      }
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
    }
    await pick('C04020', find.text('New linked color layer'));
    await t.enterText(find.widgetWithText(TextField, 'Color name'), 'Jacket');
    await t.tap(find.text('Create layer'));
    await t.pumpAndSettle();
    expect(doc.layerName(doc.activeLayer), 'Jacket');
    expect(doc.layerLinkedColor(doc.activeLayer), 0xffc04020);
    doc.tool = DrawingTool.pen;
    doc.nib = InkNib.direct;
    doc.size = 9;
    doc.start(const Offset(24, 24), 1, 0, 0);
    doc.finish();
    final center = view.screen(24, 24);
    await pick('1040A0', find.byTooltip('Close colors'));
    expect(doc.layerLinkedColor(doc.activeLayer), 0xff1040a0);
    expect((await view.pixels())(center.dx.floor(), center.dy.floor()), 0x1040a0ff);
    await t.pumpWidget(const SizedBox.shrink());
    await view.cycle();
  });
  for (final platform in ['Android', 'iOS']) {
    test('$platform saved palette and quick colors migrate once', () async {
      final dir = await Directory.systemTemp.createTemp('artist-colors');
      addTearDown(() => dir.delete(recursive: true));
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'legacyArtistColors');
        calls++;
        return {
          'palette': '0.5,0,1,0.5;broken;1,1,0,1;0.5,0,1,0.5',
          if (platform == 'Android')
            'recentHex': 'ff112233,80010203,invalid'
          else
            'recentChannels': '0,1,0,1;NaN,0,1,1;1,0,1,0.5',
          'slots': 16,
          'recentSource': true,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final colors = ArtistColors();
      await colors.load(dir);
      expect(colors.palette, [0x808000ff, 0xffffff00]);
      expect(
        colors.recent,
        platform == 'Android'
            ? [0xff112233, 0x80010203]
            : [0xff00ff00, 0x80ff00ff],
      );
      expect(colors.slots, 16);
      expect(colors.quickColors([]), colors.recent);
      colors.clearRecent();
      colors.toggle(0xffffff00);
      await colors.flush();
      final reopened = ArtistColors();
      await reopened.load(dir);
      expect(reopened.recent, isEmpty);
      expect(reopened.palette, [0x808000ff]);
      expect(calls, 1);
    });
  }
  test('saved colors and independent toolbar sources survive reopening', () async {
    final directory = await Directory.systemTemp.createTemp('tipstroke-colors');
    addTearDown(() => directory.delete(recursive: true));
    await File(
      '${directory.path}/colors.json',
    ).writeAsString('{"palette":[1],"recent":[9]}');
    final shelf = ArtistColors();
    await shelf.load(directory);
    expect(shelf.slots, 4);
    expect(shelf.drawingCount, 3);
    shelf.toggle(2);
    shelf.record(5);
    shelf.record(2);
    shelf.configureSlots(0);
    expect(shelf.quickColors([2, 4, 3]), [2, 4, 3]);
    shelf.configureSlots(100);
    expect(shelf.quickColors([2, 4, 3]), [2, 4, 3]);
    shelf.switchSource();
    shelf.changeMode('Classic');
    shelf.setDrawingCount(6);
    await shelf.flush();
    final restored = ArtistColors();
    await restored.load(directory);
    expect(restored.slots, 16);
    expect(restored.drawingCount, 6);
    expect(restored.mode, 'Classic');
    expect(restored.quickColors([2, 4, 3]), [2, 5, 9]);
    await restored.load(directory);
    expect(restored.palette, [1, 2]);
    expect(restored.recent, [2, 5, 9]);
  });

  test(
    'drawing palette samples visible ink, ordered by painted area',
    () async {
      final doc = Sketch(width: 24, height: 24);
      expect(drawingPalette(doc, 3), isEmpty);
      doc.color = 0xff0000ff;
      await doc.fillAt(0, 0);
      doc.color = 0xffff0000;
      doc.selection = const Rect.fromLTWH(0, 0, 8, 24);
      await doc.fillAt(0, 0);
      expect(drawingPalette(doc, 3), [0xff0000ff, 0xffff0000]);
      doc.setLayerVisible(0, false);
      expect(drawingPalette(doc, 3), isEmpty);
    },
  );

  test(
    'background palette matches the picker on a multicolor photograph',
    () async {
      final doc = Sketch(width: 72, height: 72);
      final image = img.Image(width: 72, height: 72, numChannels: 4);
      for (final p in image) {
        p.setRgba(p.x * 3, p.y * 3, (p.x + p.y) % 256, 255);
      }
      final bytes = img.encodePng(image);
      final photo = PhotoLayer.fromMetadata({
        'width': 72,
        'height': 72,
        'imageBytes': bytes.length,
        'masks': [],
        'x': 36,
        'y': 36,
        'scale': 1,
        'angle': 0,
        'stretchX': 1,
        'stretchY': 1,
        'filtered': false,
      }, bytes);
      await doc.placePhoto(0, photo, importing: true);
      final expected = drawingPalette(doc, 8);
      expect(expected, hasLength(8));
      expect(
        await backgroundDrawingPalette(
          doc,
          8,
          originalImageColors: false,
          cancelled: () => false,
        ),
        expected,
      );
      expect(
        await backgroundDrawingPalette(
          doc,
          8,
          originalImageColors: false,
          cancelled: () => true,
        ),
        isNull,
      );
    },
  );

  test(
    'original image colors ignore photo opacity and respect visibility',
    () async {
      final doc = Sketch(width: 8, height: 8);
      final image = img.Image(width: 8, height: 8, numChannels: 4)
        ..clear(img.ColorRgba8(0, 0, 255, 255));
      final bytes = img.encodePng(image);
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
      await doc.placePhoto(0, photo, importing: true);
      doc.setLayerOpacity(0, 0);
      expect(drawingPalette(doc, 3), isEmpty);
      expect(drawingPalette(doc, 3, originalImageColors: true), [0xff0000ff]);
      expect(doc.compositePixel(4, 4, originalImageColors: true), 0xff0000ff);
      doc.setLayerVisible(0, false);
      expect(drawingPalette(doc, 3, originalImageColors: true), isEmpty);
    },
  );

  testWidgets(
    'RGB and HSV stay in sync and removing a saved swatch keeps the chosen ink',
    (tester) async {
      final shelf = ArtistColors()
        ..changeMode('Values')
        ..toggle(0xff0000ff);
      int? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = await chooseArtistColor(context, 0xffff0000, shelf);
              },
              child: const Text('Open picker'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open picker'));
      await tester.pumpAndSettle();
      Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      String value(String label) =>
          tester.widget<TextField>(field(label)).controller!.text;
      await tester.ensureVisible(field('G'));
      await tester.enterText(field('G'), '255');
      await tester.pump();
      expect(value('H'), '60');
      await tester.ensureVisible(field('H'));
      await tester.enterText(field('H'), '120');
      await tester.pump();
      expect(value('R'), '0');
      expect(value('G'), '255');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.tap(find.byTooltip('Expand color history'));
      await tester.pumpAndSettle();
      final remove = find.byTooltip('Remove #0000FF from palette');
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(shelf.palette, isEmpty);
      await tester.tap(find.byTooltip('Close colors'));
      await tester.pumpAndSettle();
      expect(selected, 0xff00ff00);
    },
  );

  testWidgets('color drags stay on the field and the surrounding panel scrolls', (t) async {
    await t.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final shelf = ArtistColors();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => chooseArtistColor(context, 0xffff0000, shelf),
            child: const Text('Open picker'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('Open picker'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Expand color history'));
    await t.pumpAndSettle();
    final surface = find.byType(HsvSurface);
    for (final mode in ['Wheel', 'Harmony', 'Classic']) {
      if (mode != shelf.mode) {
        await t.ensureVisible(find.byType(ColorModeButtons));
        await t.tap(find.byTooltip(mode));
        await t.pumpAndSettle();
      }
      await t.ensureVisible(surface);
      await t.pumpAndSettle();
      final box = t.getRect(surface);
      final scroll = Scrollable.of(t.element(surface)).position;
      final initial = scroll.pixels;
      final drag = await t.startGesture(box.center);
      await t.pump();
      for (var i = 0; i < 10; i++) {
        await drag.moveBy(const Offset(0, -12));
        await t.pump();
      }
      expect(scroll.pixels, initial, reason: mode);
      expect(t.widget<HsvSurface>(surface).color.value, closeTo(1, .001));
      await drag.moveTo(box.bottomCenter + const Offset(0, 30));
      await t.pump();
      expect(t.widget<HsvSurface>(surface).color.value, closeTo(0, .001));
      await drag.up();
      await t.pumpAndSettle();
      expect(scroll.pixels, initial);
      await t.dragFrom(box.centerLeft - const Offset(12, 0), const Offset(0, -100));
      await t.pumpAndSettle();
      expect(scroll.pixels, greaterThan(initial));
    }
  });

  for (final size in [const Size(360, 640), const Size(640, 360)]) {
    testWidgets(
      'wheel and classic edit the returned color on ${size.width} wide view',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final shelf = ArtistColors();
        int? result;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  child: const Text('Open picker'),
                  onPressed: () async {
                    result = await chooseArtistColor(
                      context,
                      0xffff0000,
                      shelf,
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open picker'));
        await tester.pumpAndSettle();
        final surface = find
            .descendant(
              of: find.byType(HsvSurface),
              matching: find.byType(CustomPaint),
            )
            .first;
        await tester.ensureVisible(surface);
        await tester.pumpAndSettle();
        final rect = tester.getRect(surface);
        // The top of the ring is 270 degrees. Keep close to the visible top
        // on short landscape screens where the wheel scrolls vertically.
        await tester.tapAt(
          Offset(rect.center.dx, rect.top + rect.height * .05),
        );
        await tester.pump();
        final hex = tester
            .widget<TextField>(find.byType(TextField))
            .controller!;
        expect(hex.text, '8000FF');
        await tester.ensureVisible(find.byType(ColorModeButtons));
        await tester.pumpAndSettle();
        final centers = ArtistColors.modes
            .map((name) => tester.getCenter(find.byTooltip(name)))
            .toList();
        expect(centers.map((p) => p.dy).toSet().length, 1);
        for (var i = 1; i < centers.length; i++) {
          expect(centers[i].dx - centers[i - 1].dx, greaterThanOrEqualTo(48));
        }
        await tester.tap(find.byTooltip('Classic'));
        await tester.pumpAndSettle();
        expect(shelf.mode, 'Classic');
        await tester.ensureVisible(surface);
        await tester.pumpAndSettle();
        final square = tester.getRect(surface);
        await tester.tapAt(square.topLeft + const Offset(2, 2));
        await tester.pump();
        expect(hex.text, isNot('8000FF'));
        final expected = int.parse('ff${hex.text}', radix: 16);
        await tester.tap(find.byTooltip('Close colors'));
        await tester.pumpAndSettle();
        expect(result, expected);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'dropping the current color fills the document in one undo step',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('tipstroke-drop');
      addTearDown(() => directory.deleteSync(recursive: true));
      final file = File('${directory.path}/sketch');
      await tester.runAsync(
        () => SketchStore(file).save(Sketch(width: 24, height: 24)),
      );
      await tester.pumpWidget(MaterialApp(home: DrawingPage(sketchFile: file)));
      final surface = find.byKey(const ValueKey('drawing-surface'));
      for (int i = 0; i < 60 && surface.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(surface, findsOneWidget);
      await tester.pumpAndSettle();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final viewport in [const Size(320, 568), const Size(640, 320)]) {
        tester.view.physicalSize = viewport;
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('dock-tools')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bucket fill'));
        await tester.pumpAndSettle();
        final cancel = find.byTooltip('Cancel');
        final rowY = tester.getCenter(cancel).dy;
        expect(
          surface.hitTestable(at: Alignment(-.99, 2 * rowY / viewport.height - 1)),
          findsOneWidget,
        );
        expect(cancel.hitTestable(), findsOneWidget);
        expect(
          find.byTooltip('Close outline gaps').hitTestable(),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Close outline gaps'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Close up to 2 px'));
        await tester.pumpAndSettle();
        expect(find.text('Gaps 2 px'), findsOneWidget);
        await tester.tap(cancel);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      final swatch = find.byTooltip('Colors');
      Future<TestGesture> hover() async {
        final start = tester.getCenter(swatch), end = tester.getCenter(surface);
        final gesture = await tester.startGesture(start);
        await gesture.moveTo(Offset.lerp(start, end, .25)!);
        await tester.pump();
        await gesture.moveTo(end);
        await tester.pump(const Duration(milliseconds: 300));
        return gesture;
      }

      final undo = find.widgetWithIcon(IconButton, Icons.undo);
      final canceled = await hover();
      expect(tester.widget<IconButton>(undo).onPressed, isNull);
      await canceled.cancel();
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(undo).onPressed, isNull);
      final drag = await hover();
      await drag.up();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo))
            .onPressed,
        isNotNull,
      );
      final restored = Sketch();
      await finishIO(tester, SketchStore(file).open(restored));
      expect(restored.read(0, 0), 0xff25232b);
      expect(restored.read(23, 23), 0xff25232b);
      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo))
            .onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    },
  );

  for (final vertical in [false, true]) {
    testWidgets(
      'all sixteen shelf slots are reachable with vertical = $vertical',
      (tester) async {
        final shelf = ArtistColors()..configureSlots(16)..switchSource();
        final swatches = List.generate(16, (i) => 0xff000000 + i);
        for (final value in swatches) {
          shelf.recent.add(value);
        }
        int? chosen;
        await tester.pumpWidget(
          MaterialApp(
            home: Material(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: vertical ? 84 : 108,
                  child: QuickColorShelf(
                    vertical: vertical,
                    colors: shelf,
                    drawn: const [],
                    selected: swatches.first,
                    openPicker: () {},
                    onSourceChanged: () {},
                    onSelected: (c) => chosen = c,
                  ),
                ),
              ),
            ),
          ),
        );
        final picker = tester.getRect(find.byTooltip('Colors'));
        final first = tester.getRect(find.byTooltip('Quick color 1'));
        final fourth = tester.getRect(find.byTooltip('Quick color 4'));
        expect(
          first.top,
          vertical
              ? greaterThanOrEqualTo(picker.bottom)
              : lessThan(picker.bottom),
        );
        expect(fourth.right, lessThanOrEqualTo(vertical ? 84 : 108));
        expect(find.descendant(of: find.byType(QuickColorShelf), matching: find.byType(Scrollable)), findsNothing);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Quick color 16'));
        await tester.pump();
        expect(chosen, swatches.last);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
