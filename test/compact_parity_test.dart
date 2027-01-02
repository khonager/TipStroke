import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/adaptive_tip_picker.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/hybrid_editor.dart';
import 'package:ink_lab/main.dart' show DrawingPage;
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/tip_group_picker.dart';

import 'support/canvas_snapshot.dart';

void main() {
  testWidgets('Pixel and Hybrid paint matching compact specimens at phone DPR', (t) async {
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(780, 1688);
    addTearDown(t.view.reset);
    var theme = tipStrokeTheme();
    if (Platform.environment['CANVAS_CAPTURE'] == '1') {
      await t.runAsync(() async {
        for (final entry in {
          'Label': '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
          'MaterialIcons': 'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
        }.entries) {
          final loader = FontLoader(entry.key)
            ..addFont(File(entry.value).readAsBytes().then((b) => b.buffer.asByteData()));
          await loader.load();
        }
      });
      theme = theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: 'Label'));
    }
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 390, height: 844), theme: theme);
    final dir = t.widget<DrawingPage>(find.byType(DrawingPage)).brushDirectory!;
    final dynamic editor = t.state(find.byType(DrawingPage));
    Future<void> wait(bool Function() ok, String label) async {
      for (var i = 0; i < 700; i++) {
        await view.cycle();
        if (ok()) return;
      }
      fail(label);
    }

    await wait(() => editor.brushPrefs != null, 'pixel library');
    final prefs = editor.brushPrefs as BrushPreferences;
    final ids = AdaptiveTips.from(prefs).rows
        .where((r) => r.$2 == null && r.$1.pixelMode == null &&
            !r.$1.stampPreview && !r.$1.name.contains('Watercolor'))
        .take(6).map((r) => r.$1.id).toSet();
    expect(ids.length, 6);
    prefs.favorites.clear();
    prefs.categories..clear()..['Study'] = ids;
    prefs.categoryDefaults['Study'] = ids.first;
    prefs.showTipNames = false;
    bool saved = false;
    final write = prefs.save().then((_) => saved = true);
    await wait(() => saved, 'library save');
    await write;
    await t.binding.setSurfaceSize(const Size(390,844));
    await t.pumpAndSettle();
    final pages = find.byType(CompactTipPages);
    Finder key(String k) => find.byKey(ValueKey(k));
    Future<void> tap(Finder target) async {
      await t.tap(target);
      await t.pumpAndSettle();
    }

    Future<List<Object>> read(String name) async {
      expect(find.byType(CompactTipPopup), findsOneWidget);
      final samples = find.descendant(of: pages, matching: find.byType(BrushSpecimen));
      await wait(() => samples.evaluate().length == 6 &&
          t.widgetList<RawImage>(find.descendant(of: pages, matching: find.byType(RawImage))).where((w) => w.image != null).length == 6, 'specimens $name');
      final surface = find.ancestor(of: pages, matching: find.byWidgetPredicate(
        (w) => w is Material && w.color == const Color(0xff303136))).first;
      expect(t.getSize(surface), compactTipSize);
      expect(t.widget<CompactTipPages>(pages).tips.map((b) => b.id), orderedEquals(ids));
      final pointer = find.ancestor(of: surface, matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.foregroundPainter != null)).first;
      expect(t.getSize(pointer), t.getSize(surface));
      final result = <Object>[];
      for (final id in ids) {
        final f = find.descendant(of: key('group-tip-$id'), matching: find.byType(RawImage));
        result.add(t.getSize(f));
        final image = t.widget<RawImage>(f).image!;
        result.add((await t.runAsync(() => image.toByteData()))!.buffer.asUint8List());
      }
      if (Platform.environment['CANVAS_CAPTURE'] == '1') {
        final b = find.ancestor(of: surface, matching: find.byType(RepaintBoundary)).first;
        final boundary = t.renderObject<RenderRepaintBoundary>(b);
        final rect = t.getRect(surface).inflate(12).shift(-t.getTopLeft(b));
        await t.runAsync(() async {
          final image = await (boundary.debugLayer! as OffsetLayer).toImage(rect, pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('/tmp/$name-compact.png').writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
      return result;
    }

    final button = key('tip-button-category:Study');
    await tap(button);
    if (pages.evaluate().isEmpty) await tap(button);
    final pixel = await read('pixel');
    await tap(key('group-tip-${ids.last}'));
    await view.close();
    final world = Directory('${dir.path}/world')..createSync();
    await t.pumpWidget(MaterialApp(theme: theme, home: HybridEditor(
        directory: world, title: 'Study', adaptive: true, brushDirectory: dir)));
    final quick = key('adaptive-quick-${ids.first}');
    await wait(() => quick.hitTestable().evaluate().isNotEmpty, 'hybrid shelf');
    await tap(quick);
    if (pages.evaluate().isEmpty) await tap(quick);
    expect(await read('hybrid'), equals(pixel));
    await tap(key('group-tip-${ids.last}'));
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
  });
}
