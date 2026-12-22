import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_configurations.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_performance.dart';

import 'support/grouped_library.dart';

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

  test('upgrades remove retired tips and keep independent copies', () async {
    final glass = shelf.brushes.singleWhere((b) => b.name == 'Glass');
    expect(configurations(glass).keys, [
      'Clear glass',
      'Soap',
      'Water',
      'Chrome',
      'Gel',
    ]);
    const ids = [
      'experimental-blood-v1',
      'experimental-sweat-v1',
      'experimental-urine-v1',
      'experimental-semen-v1',
    ];
    final copy = shelf.create('My drop', glass);
    await shelf.save();
    final saved = jsonDecode(shelf.file.readAsStringSync());
    for (final id in ids) {
      saved['presets'][id] = glass.preferences();
    }
    final imported = {...glass.package(), 'id': ids.last};
    saved['custom'].add(imported);
    saved['pins'] = [ids.first];
    saved['penId'] = ids[1];
    saved['eraserId'] = ids[2];
    saved['favorites'].add(ids.last);
    saved['categories']['Fluids'] = ids;
    saved['categories']['Mine'] = [ids.last, copy.id];
    shelf.file.writeAsStringSync(jsonEncode(saved));
    var upgraded = await BrushPreferences.load(dir);
    for (var pass = 0; pass < 2; pass++) {
      expect(upgraded.custom, {copy.id});
      expect(upgraded.categories['Mine'], {copy.id});
      expect(upgraded.categories.containsKey('Fluids'), isFalse);
      expect(upgraded.penId, isNull);
      expect(upgraded.eraserId, isNull);
      expect(upgraded.favorites.intersection(ids.toSet()), isEmpty);
      expect(upgraded.brushes.any((b) => ids.contains(b.id)), isFalse);
      expect(
        upgraded.toolbarGroups.values.any((b) => ids.contains(b.id)),
        isFalse,
      );
      expect(
        () => upgraded.importFile(
          encodeBrushFile([LibraryBrush.fromPackage(imported)]),
        ),
        throwsFormatException,
      );
      await upgraded.save();
      upgraded = await BrushPreferences.load(dir);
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
          body: libraryMenu(library: shelf, active: shelf.brushes.first),
        ),
      ),
    );
    Future<void> tap(Finder target) async {
      await t.tap(target);
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
    }

    await libraryAction(t, 'Create tip');
    await tap(find.text('Start from tip'));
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
    expect(find.widgetWithText(ChoiceChip, 'Pixel pencil'), findsOneWidget);
    await tap(find.text('Done'));
    expect(shelf.brushes.last.pixelMode, 'dither');
    expect(shelf.custom, contains(shelf.brushes.last.id));
  });
}
