import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/layer_blend.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/world/world_book.dart';
import 'package:ink_lab/world/paint_patch.dart';

import 'world_adaptive_test.dart' as grid;
import 'world_export_test.dart' as pixel;
import 'world_storage_test.dart' as fixture;

Future<List<LibraryBrush>> _import(String file) async =>
    (await convertProcreate(
      file,
      File('test/fixtures/procreate/$file').readAsBytesSync(),
    )).pack.brushes;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('the dry capability depends on geometry and transfer, never name or provenance', () async {
    final tips = await _import('DepthModes.brushset');
    final moving = tips.singleWhere((b) => b.name == 'Moving');
    expect(gradeOf(moving), WorldGrade.rasterOnly);
    expect(gradeOf(moving, adaptive: true), WorldGrade.hybrid);
    expect(
      adaptiveStampIssue(tips.singleWhere((b) => b.name == 'Pair')),
      'Dual stamp',
    );
    expect(
      adaptiveStampIssue((await _import('Weave.brush')).single),
      'Expanded stamp footprint',
    );
    final copy = LibraryBrush.fromPackage(moving.package());
    copy.dynamics!.wetPaint = true;
    expect(adaptiveStampIssue(copy), 'Wet mixing');
    copy.dynamics!.wetPaint = false;
    copy.transfer = 'Uniform blending';
    expect(adaptiveStampIssue(copy), 'Wet mixing');
    copy.transfer = 'Standard';
    copy.tiltSize = .5;
    expect(adaptiveStampIssue(copy), 'Expanded stamp footprint');
  });

  test('library and imported stamps match every Pixel ARGB sample on the same grid', () async {
    final prefs = await BrushPreferences.load(await fixture.temp());
    final imports = [
      ...await _import('DepthModes.brushset'),
      ...await _import('Spectrum.brush'),
    ];
    final enabled = [
      ...prefs.brushes,
      ...imports,
    ].where((b) => adaptiveStampIssue(b) == null).toList();
    for (final name in [
      'Texturized',
      'Moving',
      'Spectrum',
      'Dry Rake',
      'Watercolor Wash',
      'Flat Bristle',
    ]) {
      expect(enabled.map((b) => b.name), contains(name));
    }
    for (final b in enabled) {
      final previous = jsonEncode(b.package());
      final commands = [
        for (final s in pixel.strokes)
          WorldStroke(
            brush: b,
            samples: s.samples,
            seed: s.seed,
            color: s.color,
            width: 48,
            opacity: .83,
          ),
      ];
      final reference = pixel.native(1, commands: commands);
      final folder = await fixture.temp();
      final book = await WorldBook.open(
        folder,
        adaptive: true,
        tileCapacity: 4,
      );
      try {
        final window = AdaptiveWindow.fit(grid.crop, 1, 48);
        for (final s in commands) {
          await book.wash(s, window: window);
        }
        final actual = (await book.prepareWash(window, () => false))!.base;
        var different = 0, ink = 0;
        for (int y = 0; y < 256; y++) {
          for (int x = 0; x < 256; x++) {
            final p = window.grid.project(Offset(x.toDouble(), y.toDouble()));
            final k = p.dy ~/ 128 * window.grid.columns + p.dx ~/ 128;
            final argb = actual[k]?[(y % 128) * 128 + x % 128] ?? 0;
            if (argb != 0) ink++;
            if (argb != reference.layerPixel(0, x, y)) different++;
          }
        }
        expect(ink, greaterThan(0), reason: b.name);
        expect(different, 0, reason: b.name);
        expect(jsonEncode(b.package()), previous);
      } finally {
        await book.close();
      }
    }
  });

  test('giant imported pigment keeps the detached texture through undo, redo, reopen and repair', () async {
    final b = (await _import('DepthModes.brushset'))
        .singleWhere((b) => b.name == 'Moving');
    final dir = await fixture.temp();
    var book = await WorldBook.open(dir, adaptive: true, tileCapacity: 3);
    addTearDown(() => book.close());
    const scale = 1024.0;
    const region = Rect.fromLTWH(0, 0, 256 * scale, 256 * scale);
    final w = AdaptiveWindow.fit(region, 1 / scale, 65536);
    expect(w.grid.count, lessThanOrEqualTo(64));
    final command = grid.scaled(
      WorldStroke(
        brush: b,
        samples: pixel.strokes.first.samples,
        seed: 761,
        color: 0xff284ebc,
        width: 64,
      ),
      scale,
      Offset.zero,
    );
    b.opacity = 0;
    await book.wash(command, window: w);
    final expected = await grid.export(book, region, 1 / scale, factor: 2);
    await book.undo();
    expect(book.length, 0);
    await book.close();
    book = await WorldBook.open(dir, adaptive: true, tileCapacity: 3);
    await book.redo();
    expect(await grid.export(book, region, 1 / scale, factor: 2), expected);
    await book.repairPigment();
    expect(await grid.export(book, region, 1 / scale, factor: 2), expected);
  });
  test('linear Add with preimage pickup matches Pixel at identical working grids', () async {
    // Use the repository-owned synthetic Moving fixture, not proprietary
    // Procreate mask files. The emission/transfer parameters exercise the
    // Lightpen recipe family while keeping personal imports out of GitHub.
    final source = (await _import('DepthModes.brushset'))
        .singleWhere((b) => b.name == 'Moving');
    final light = LibraryBrush.fromPackage(source.package())
      ..transfer = 'Intense blending'
      ..stampBlend = LayerBlendMode.add
      ..linearEmission = true
      ..spacing = .0203238669;
    light.dynamics!.values['pull'] = .5;
    expect(light.emitsLinearLight, isTrue);
    expect(adaptiveStampIssue(light), isNull);
    final plainAdd = LibraryBrush.fromPackage(light.package())
      ..linearEmission = false;
    expect(adaptiveStampIssue(plainAdd), isNotNull);
    final wet = LibraryBrush.fromPackage(light.package());
    wet.dynamics!.wetPaint = true;
    expect(adaptiveStampIssue(wet), 'Wet mixing');
    final commands = [
      pixel.strokes.first,
      for (final (index, s) in pixel.strokes.indexed)
        WorldStroke(
          brush: light,
          samples: s.samples,
          seed: s.seed,
          color: index == 0 ? 0xff00b42c : 0xffff0033,
          width: 48,
          opacity: .83,
        ),
    ];
    final reference = pixel.native(1, commands: commands);
    for (final scale in [1.0, 8.0, 1024.0]) {
      final folder = await fixture.temp();
      final book = await WorldBook.open(folder, adaptive: true, tileCapacity: 4);
      try {
        final region = Rect.fromLTWH(0, 0, 256 * scale, 256 * scale);
        final window = AdaptiveWindow.fit(region, 1 / scale, 48 * scale);
        for (final s in commands) {
          await book.wash(grid.scaled(s, scale, Offset.zero), window: window);
        }
        final actual = (await book.prepareWash(window, () => false))!.base;
        var differences = 0;
        for (int y = 0; y < 256; y++) {
          for (int x = 0; x < 256; x++) {
            final p = window.grid.project(Offset(x.toDouble(), y.toDouble()));
            final k = p.dy ~/ 128 * window.grid.columns + p.dx ~/ 128;
            final value = actual[k]?[(y % 128) * 128 + x % 128] ?? 0;
            if (value != reference.layerPixel(0, x, y)) differences++;
          }
        }
        expect(differences, 0, reason: 'linear Add at scale $scale');
      } finally {
        await book.close();
      }
    }
  });

  test('linear Add mixed density remains reproducible across undo and repair', () async {
    final source = (await _import('DepthModes.brushset'))
        .singleWhere((b) => b.name == 'Moving');
    final light = LibraryBrush.fromPackage(source.package())
      ..transfer = 'Intense blending'
      ..stampBlend = LayerBlendMode.add
      ..linearEmission = true;
    light.dynamics!.values['pull'] = .5;
    final folder = await fixture.temp();
    var book = await WorldBook.open(folder, adaptive: true, tileCapacity: 4);
    addTearDown(() => book.close());
    await book.wash(pixel.strokes.first, window: AdaptiveWindow.fit(grid.crop, 4, 48));
    final prior = await grid.export(book, grid.crop, 1, factor: 4);
    final lightStroke = WorldStroke(
      brush: light,
      samples: pixel.strokes.last.samples,
      seed: 201,
      color: 0xff00b42c,
      width: 48,
    );
    await book.wash(lightStroke, window: AdaptiveWindow.fit(grid.crop, .5, 48));
    final illuminated = await grid.export(book, grid.crop, 1, factor: 4);
    expect(illuminated, isNot(prior));
    await book.undo();
    expect(await grid.export(book, grid.crop, 1, factor: 4), prior);
    await book.redo();
    expect(await grid.export(book, grid.crop, 1, factor: 4), illuminated);
    await book.close();
    book = await WorldBook.open(folder, adaptive: true, tileCapacity: 4);
    await book.repairPigment();
    expect(await grid.export(book, grid.crop, 1, factor: 4), illuminated);
  });

}
