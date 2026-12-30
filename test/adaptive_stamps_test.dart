import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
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
}
