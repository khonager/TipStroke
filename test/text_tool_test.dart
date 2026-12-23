import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/color_tools.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/font_library.dart';
import 'package:ink_lab/handwriting_font.dart';
import 'package:ink_lab/lettering.dart';
import 'package:ink_lab/text_render.dart';
import 'package:ink_lab/text_tool.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'support/canvas_snapshot.dart';

final class _Typeface extends PlatformFile {
  @override
  String get name => 'MySample.ttf';
  @override
  Stream<Uint8List> readAsByteStream() =>
      Stream.value(File('assets/fonts/Caveat.ttf').readAsBytesSync());
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Uint8List glyph() {
  final mask = img.Image(width: 240, height: 240, numChannels: 4);
  for (int y = 36; y < 192; y++) {
    for (int x = 50; x < 150; x++) {
      if (x < 70 || x >= 130 || y < 56 || y >= 172)
        mask.setPixelRgba(x, y, 255, 255, 255, 255);
    }
  }
  return img.encodePng(mask);
}

Future<void> until(WidgetTester t, bool Function() done) async {
  for (int i = 0; i < 300 && !done(); i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await t.pump(const Duration(milliseconds: 20));
  }
  expect(
    done(),
    isTrue,
    reason: t.widgetList<Text>(find.byType(Text)).map((w) => w.data).join(' '),
  );
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pump(const Duration(milliseconds: 250));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'TrueType proof has a real counter, space, and supplementary character',
    () async {
      final bytes = buildHandwritingFont((
        'Ink Test',
        {79: glyph(), 0x1f315: glyph()},
      ));
      expect(inspectTypeface(bytes, 'a.ttf'), 'Ink Test Regular');
      final root = Directory.systemTemp.createTempSync('font-test');
      addTearDown(() => root.deleteSync(recursive: true));
      final library = FontLibrary(root);
      final f = await library.preview('Test.ttf', bytes);
      expect(library.root.existsSync(), isFalse);
      await library.save(f);
      await library.favorite(f.family);
      final second = FontLibrary(root);
      await second.load();
      expect(second.fonts.last.family, f.family);
      expect(second.favorites, contains(f.family));
      final ink = LetterProof(
        Lettering(
          text: 'O',
          family: f.family,
          center: const Offset(64, 64),
          size: 100,
          color: 0xff010203,
        ),
      );
      final tile = (await ink.rasterize(Sketch(width: 128, height: 128)))[0]!;
      expect(tile[64 * 128 + 64], 0);
      expect(tile.where((p) => p == 0xff010203).length, greaterThan(800));
      ink.dispose();
      expect(
        () => inspectTypeface(Uint8List(20), 'oops.ttf'),
        throwsFormatException,
      );
    },
  );
  test(
    'Text layers survive persistence and editing without the font file',
    () async {
      final dir = Directory.systemTemp.createTempSync('text-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = SketchStore(File('${dir.path}/test'));
      final doc = Sketch(width: 128, height: 128);
      const recipe = Lettering(
        text: 'Hi',
        family: 'UserFont',
        center: Offset(64, 64),
        size: 42,
        rotation: .7,
        color: 0xff123456,
      );
      expect(
        doc.commitText(recipe, {
          0: Uint32List(Sketch.tilePixels)..[1] = 0xff123456,
        }),
        isTrue,
      );
      expect(doc.isLayerLocked(1), isTrue);
      doc.undo();
      expect(doc.layerCount, 1);
      doc.redo();
      expect(doc.layerCount, 2);
      await store.save(doc);
      final loaded = Sketch();
      await store.open(loaded);
      expect(loaded.lettering(1)!.metadata, recipe.metadata);
      expect(loaded.layerPixel(1, 1, 0), 0xff123456);
      loaded.commitText(recipe, {
        0: Uint32List(Sketch.tilePixels)..[1] = 0xff456789,
      }, replace: 1);
      loaded.undo();
      expect(loaded.layerPixel(1, 1, 0), 0xff123456);
      loaded.redo();
      expect(loaded.layerPixel(1, 1, 0), 0xff456789);
      expect(loaded.convertTextToPaint(1), isTrue);
      expect(loaded.isLayerLocked(1), isFalse);
      loaded.undo();
      expect(loaded.lettering(1)!.text, 'Hi');
      final package = File('${dir.path}/type.tipstroke');
      writeNativePackages(package, [
        (name: 'Words', drawing: loaded.snapshotForDisk()),
      ]);
      final shared = (await openNativePackage(package)).single.sketch;
      expect(shared.lettering(1)!.metadata, recipe.metadata);
      expect(shared.layerPixel(1, 1, 0), 0xff456789);
      expect(shared.duplicateLayer(1), isTrue);
      expect(shared.lettering(2)!.metadata, recipe.metadata);
      expect(shared.deleteLayer(2), isTrue);
      expect(shared.resizeCanvas(166, 160, offsetX: 24, offsetY: 6), isTrue);
      expect(shared.lettering(1)!.rotation, .7);
      expect(shared.lettering(1)!.center, const Offset(88, 70));
      expect(shared.layerPixel(1, 25, 6), 0xff456789);
      shared.undo();
      expect(shared.lettering(1)!.metadata, recipe.metadata);
      expect(shared.layerPixel(1, 1, 0), 0xff456789);
      expect(shared.isTimelineBackground(1), isTrue);
      shared.addFrame(duplicate: false);
      expect(shared.layerPixel(1, 1, 0), 0xff456789);
      expect(shared.setTimelineBackground(1, false), isFalse);
      expect(shared.convertTextToPaint(1), isTrue);
      expect(shared.setTimelineBackground(1, false), isTrue);
    },
  );
  testWidgets('Font preview and import are distinct, and Studio lists glyphs', (
    t,
  ) async {
    final dir = Directory.systemTemp.createTempSync('text-picker');
    addTearDown(() => dir.deleteSync(recursive: true));
    await t.pumpWidget(
      MaterialApp(
        home: TextTool(
          doc: Sketch(),
          colors: ArtistColors(),
          support: dir,
          start: const Offset(150, 150),
          initialSize: 24,
          view: (box) => (
            origin: Offset.zero,
            unit: const Offset(1, 0),
            area: Offset.zero & box.size,
          ),
          pick: () async => [_Typeface()],
          editor: (_, _) => const SizedBox(),
        ),
      ),
    );
    await until(
      t,
      () =>
          find.text('Import font').evaluate().isNotEmpty &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty,
    );
    await tap(t, find.text('Import font'));
    await tap(t, find.text('Browse Files…'));
    await until(t, () => find.text('Import & use').evaluate().isNotEmpty);
    expect(FontLibrary(dir).root.existsSync(), isFalse);
    await tap(t, find.text('Preview on canvas'));
    await tap(t, find.byTooltip('Cancel import'));
    expect(FontLibrary(dir).root.existsSync(), isFalse);
    await tap(t, find.text('Import font'));
    await tap(t, find.text('Browse Files…'));
    await until(t, () => find.text('Import & use').evaluate().isNotEmpty);
    await tap(t, find.text('Import & use'));
    await until(t, () => find.text('Font Studio').evaluate().isNotEmpty);
    expect(
      FontLibrary(dir).root.listSync().where((e) => e.path.endsWith('.font')),
      hasLength(1),
    );
    await tap(t, find.text('Font Studio'));
    await until(t, () => find.text('Create font').evaluate().isNotEmpty);
    await tap(t, find.text('Create font'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Personal');
    await tap(t, find.text('Add'));
    await until(
      t,
      () => find.byKey(const ValueKey('glyph-65')).evaluate().isNotEmpty,
    );
    expect(find.text('A'), findsOneWidget);
    expect(find.text('Add characters'), findsOneWidget);
    await tap(t, find.text('Add characters'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, '木木A');
    await tap(t, find.text('Add'));
    await until(t, () => find.text('木').evaluate().isNotEmpty);
    expect(find.text('木'), findsOneWidget);
    await tap(t, find.byTooltip('Close Font Studio'));
    await t.pumpAndSettle();
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(340, 620);
    addTearDown(t.view.reset);
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    await tap(t, find.text('Layout'));
    await tap(t, find.text('Style'));
    await tap(t, find.text('Bold'));
    await tap(t, find.text('Font'));
    await tap(t, find.text('Import font'));
    await tap(t, find.text('Browse Files…'));
    await until(t, () => find.text('Import & use').evaluate().isNotEmpty);
  });
  testWidgets('Tools creates editable text and Layers reopens it', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 512, height: 512));
    await tap(t, find.byKey(const ValueKey('dock-tools')));
    await tap(t, find.text('Text'));
    await until(
      t,
      () =>
          find.byType(TextTool).evaluate().isNotEmpty &&
          find.text('Done').evaluate().isNotEmpty &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty,
    );
    await tap(t, find.text('Font Studio'));
    await until(t, () => find.text('Create font').evaluate().isNotEmpty);
    await tap(t, find.text('Create font'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Personal');
    await tap(t, find.text('Add'));
    final glyphA = find.byKey(const ValueKey('glyph-65'));
    await until(t, () => glyphA.evaluate().isNotEmpty);
    await tap(t, glyphA);
    await until(
      t,
      () =>
          find
              .byWidgetPredicate((w) => w is DrawingPage && w.glyphGuide == 'A')
              .evaluate()
              .isNotEmpty &&
          find.byType(DrawingPage).evaluate().length == 1 &&
          view.canvas.evaluate().length == 1 &&
          find
              .byKey(const ValueKey('tip-button-category:Pens & Pencils'))
              .evaluate()
              .isNotEmpty,
    );
    await t.dragFrom(t.getCenter(view.canvas), const Offset(64, 0));
    await t.pump();
    await t.tap(find.byTooltip('Back'));
    await until(
      t,
      () => find
          .descendant(of: glyphA, matching: find.byType(Image))
          .evaluate()
          .isNotEmpty,
    );
    await t.drag(find.byKey(const ValueKey('glyph-65')), const Offset(0, 320));
    await t.pumpAndSettle();
    await tap(t, find.text('Preview'));
    await until(t, () => find.text('Try your font').evaluate().isNotEmpty);
    expect(
      t.widget<TextField>(find.byType(TextField).last).controller!.text,
      'A',
    );
    await tap(t, find.text('Save & use font'));
    await until(t, () => find.text('Personal Regular').evaluate().isNotEmpty);
    await t.enterText(find.byType(TextField).first, 'A Still Water');
    await t.pump();
    await tap(t, find.text('Done'));
    await until(t, () => find.byType(TextTool).evaluate().isEmpty);
    final Sketch doc = view.paper.widget.doc;
    expect(doc.lettering(1)?.text, 'A Still Water');
    await tap(t, find.bySemanticsIdentifier('editor-layers'));
    await tap(t, find.byTooltip('Options for Text'));
    await tap(t, find.text('Edit text'));
    await until(
      t,
      () =>
          find.text('A Still Water').evaluate().isNotEmpty &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty,
    );
    await tap(t, find.byTooltip('Cancel text'));
    await t.pumpAndSettle();
    expect(doc.layerCount, 2);
    await view.close();
  });
  testWidgets('pan, pinch mid-drag and rotate editable text independently', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 512, height: 512));
    await tap(t, find.byKey(const ValueKey('dock-tools')));
    await tap(t, find.text('Text'));
    final handle = find.byKey(const ValueKey('text-rotation-handle'));
    await until(
      t,
      () =>
          handle.evaluate().isNotEmpty &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty,
    );
    Lettering draft() =>
        (t.state(find.byType(TextTool)) as dynamic).draft as Lettering;
    Offset center() => view.screen(draft().center.dx, draft().center.dy);
    final first = draft();
    final offset = view.paper.origin as Offset;
    await t.dragFrom(const Offset(80, 100), const Offset(20, 12));
    await t.pumpAndSettle();
    expect(view.paper.origin, isNot(offset));
    expect(draft().center, first.center);
    final drag = await t.startGesture(center());
    await drag.moveBy(const Offset(25, 0));
    await t.pump();
    expect(draft().center.dx, greaterThan(first.center.dx));
    final moved = draft();
    final zoom = view.paper.zoom as double;
    final second = await t.startGesture(center() + const Offset(90, 0));
    await second.moveBy(const Offset(45, 0));
    await t.pump();
    await second.up();
    await drag.up();
    await t.pumpAndSettle();
    expect(view.paper.zoom, greaterThan(zoom));
    expect(draft().center, moved.center);
    expect(draft().rotation, 0);
    final turn = await t.startGesture(t.getCenter(handle));
    await turn.moveTo(center() + const Offset(65, 0));
    await turn.up();
    await t.pumpAndSettle();
    expect(draft().rotation, closeTo(1.5708, .02));
    await tap(t, find.text('Layout'));
    expect(find.text('90°'), findsOneWidget);
    await tap(t, find.text('Done'));
    await until(t, () => find.byType(TextTool).evaluate().isEmpty);
    final doc = view.paper.widget.doc as Sketch;
    expect(doc.lettering(1)!.rotation, closeTo(1.5708, .02));
    await view.close();
  });
}
