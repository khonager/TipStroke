import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_source.dart';
import 'package:ink_lab/brush_source_controls.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'opaque images use brightness, transparent images use alpha and retain padding',
    () async {
      for (final a in [128, 255]) {
        final image = im.Image(width: 8, height: 4, numChannels: 4);
        im.fill(image, color: im.ColorRgba8(255, 0, 0, a));
        final source = await decodeBrushSource(im.encodePng(image));
        expect((source.width, source.height), (256, 256));
        expect(source.coverage[128 * 256 + 128], a == 255 ? 53 : 128);
        expect(source.coverage[32 * 256 + 128], 0);
      }
    },
  );
  test('texture rotation, inversion, exchange, and studio rollback', () {
    final stock = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    );
    final brush = stock.firstWhere(
      (b) => b.dynamics != null && b.shapePixels == null && b.mask == null,
    );
    final previous = brush.preferences();
    final source = (
      width: 3,
      height: 2,
      coverage: Uint8List.fromList([1, 2, 3, 4, 5, 6]),
    );
    final rotated = rotateBrushSource(source);
    expect((rotated.width, rotated.height), (2, 3));
    expect(rotated.coverage, [4, 1, 5, 2, 6, 3]);
    setBrushSource(brush, rotated, grain: false);
    setBrushSource(brush, invertBrushSource(source), grain: true);
    final serialized = brush.package();
    rotated.coverage[0] = 0;
    expect(brush.shapePixels!.first, 4);
    expect(() => brush.shapePixels![0] = 0, throwsUnsupportedError);
    final copy = LibraryBrush.fromPackage(serialized);
    expect(copy.shapePixels, [4, 1, 5, 2, 6, 3]);
    expect(copy.mask, [254, 253, 252, 251, 250, 249]);
    brush.restore(previous);
    expect(brush.shapePixels, isNull);
    expect(brush.mask, isNull);
  });
  testWidgets('draw a tip, erase part and cancel a later edit', (tester) async {
    BrushSource? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => BrushSourceControls(
              grain: false,
              source: saved,
              onChanged: (v) => update(() => saved = v),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Draw shape source'));
    await tester.pumpAndSettle();
    final pad = find.byKey(const ValueKey('brush-source-pad'));
    final center = tester.getCenter(pad);
    await tester.dragFrom(center - const Offset(42, 0), const Offset(84, 0));
    await tester.tap(find.byTooltip('Erase to black'));
    await tester.tapAt(center);
    await tester.runAsync(() async {
      await tester.tap(find.text('Use source'));
      for (var i = 0; saved == null && i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pumpAndSettle();
    expect(saved, isNotNull);
    expect(saved!.coverage[128 * 256 + 128], 0);
    expect(saved!.coverage[128 * 256 + 155], greaterThan(240));
    final original = saved;
    await tester.tap(find.byTooltip('Draw shape source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(saved, same(original));
  });
}
