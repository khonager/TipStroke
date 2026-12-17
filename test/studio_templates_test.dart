import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_configurations.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_performance.dart';
import 'package:ink_lab/brush_shelf.dart';
import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late BrushPreferences shelf;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('studio-factory');
    shelf = await BrushPreferences.load(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'every factory template survives creation, exchange and reopening',
    () async {
      final catalog = await shelf.factoryShelf();
      final blank = LibraryBrush.parse(
        File('assets/brushes/new_tip_templates.json').readAsStringSync(),
      ).first;
      final originals = <String, LibraryBrush>{};
      for (final source in catalog.brushes) {
        blank.restore(source.preferences());
        final copy = shelf.create('My ${source.name}', blank);
        originals[copy.id] = source;
        expect(copy.id, isNot(source.id));
        final decoded = decodeBrushFile(encodeBrushFile([copy])).brushes.single;
        expect(
          await renderBrushSample(decoded),
          await renderBrushSample(source),
          reason: source.name,
        );
        expect(
          decoded.preferences(),
          source.preferences(),
          reason: source.name,
        );
      }
      await shelf.save();
      final loaded = await BrushPreferences.load(dir);
      expect(loaded.custom.length, originals.length);
      for (final b in loaded.brushes.where(
        (b) => loaded.custom.contains(b.id),
      )) {
        final source = originals[b.id]!;
        expect(b.preferences(), source.preferences(), reason: b.name);
      }
    },
  );

  test('searchable fluid tips match their Glass recipes', () {
    final tips = shelf.brushesIn(BrushPreferences.experimentalSection);
    final glass = tips.singleWhere((b) => b.name == 'Glass');
    for (final name in ['Blood', 'Sweat', 'Urine', 'Semen']) {
      final tip = tips.singleWhere((b) => b.name == name);
      expect(tip.preferences(), {
        ...glass.preferences(),
        ...configurations(glass)[name]!,
      }, reason: name);
    }
  });

  test(
    'independent pixel tips match built-in pixels and keep their own settings',
    () {
      for (final mode in PixelTip.values) {
        final brush = shelf.create(
          'Mine',
          shelf.brushes.singleWhere((b) => b.id == mode.id),
        );
        expect(shelf.pixelTool(brush), isNull);
        expect(BrushProbe.library(brush).sizes, [1, 8, 32]);
        final doc = Sketch(width: 64, height: 64)
          ..tool = DrawingTool.pen
          ..libraryBrush = brush;
        expect(doc.activePixelTip, mode);
        expect(doc.adjustmentId, contains(brush.id));
        doc.changeTipSize(500);
        expect(brush.size, 32);
        final original = Sketch(width: 64, height: 64)
          ..tool = DrawingTool.pen
          ..pixelTip = mode;
        for (final sketch in [doc, original]) {
          sketch.changeTipSize(4);
          sketch.tipOpacity = .6;
          sketch.start(const Offset(6, 6), .2, 0, 0);
          sketch.extend(const Offset(48, 22), .6, .6, 0);
          sketch.extend(const Offset(16, 54), 1, 0, 0);
          sketch.finish();
        }
        expect(doc.tiles, isNotEmpty);
        expect(doc.tiles, original.tiles);
        doc.pixelTip = mode;
        expect(doc.preferredSize, 1);
        expect(doc.tipOpacity, 1);
        doc.pixelTip = null;
        expect(doc.preferredSize, 4);
        expect(doc.tipOpacity, .6);
      }
    },
  );

  testWidgets('a new Studio tip can start from a searched factory brush', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushShelf(library: shelf, active: shelf.brushes.first),
        ),
      ),
    );
    Future<void> tap(Finder target) async {
      await t.tap(target);
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
    }

    await tap(find.byTooltip('Create tip'));
    await tap(find.text('Start from brush'));
    for (int i = 0; i < 100 && find.byType(Dialog).evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(Dialog), findsOneWidget);
    await t.enterText(
      find
          .descendant(of: find.byType(Dialog), matching: find.byType(TextField))
          .last,
      'dith',
    );
    await t.pump();
    await tap(find.text('Dither').last);
    expect(find.text('Pixel'), findsOneWidget);
    await tap(find.text('Done'));
    expect(shelf.brushes.last.pixelMode, 'dither');
    expect(shelf.custom, contains(shelf.brushes.last.id));
  });
}
