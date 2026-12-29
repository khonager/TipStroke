import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_configurations.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pack = decodeBrushFile(
    File('assets/brushes/Experimental.tipbrushpack').readAsBytesSync(),
  );
  for (final style in [TipStyle.fire, TipStyle.fur]) {
    final source = pack.brushes.singleWhere((b) => b.style == style);
    test('$style can be built from blank and rejects invalid settings', () {
      final blank = LibraryBrush.parse(
        File('assets/brushes/new_tip_templates.json').readAsStringSync(),
      ).first;
      blank.changeStyle(style);
      expect(blank.plume!.fields, source.plume!.fields);
      expect(
        () => LibraryBrush.fromPackage({
          ...blank.package(),
          'plume': {...blank.plume!.fields, 'length': double.infinity},
        }),
        throwsFormatException,
      );
      blank.changeStyle(TipStyle.pencil);
      expect(blank.package().containsKey('plume'), false);
    });
    test(
      '$style presets survive exchange, sparse input, cancellation and undo',
      () {
        final doc = Sketch(width: 320, height: 190)
          ..tool = DrawingTool.pen
          ..size = 61
          ..color = 0xff80512b;
        List<int> pixels() => [
          for (int i = 0; i < 320 * 190; i++) doc.read(i % 320, i ~/ 320),
        ];
        final marks = <int>{};
        for (final recipe in configurations(source).values) {
          final b = LibraryBrush.fromPackage(source.package())
            ..restore({...source.preferences(), ...recipe});
          doc.libraryBrush = b;
          doc.start(const Offset(40, 120), 1, 0, 0);
          doc.extend(const Offset(260, 120), 1, 0, 0);
          doc.finish();
          final mark = pixels();
          expect(mark.where((v) => v != 0).toSet().length, greaterThan(100));
          marks.add(Object.hashAll(mark));
          doc.undo();
          expect(pixels(), everyElement(0));
          doc.region = PixelSelection.rectangle(
            const Rect.fromLTWH(0, 0, 320, 190),
          );
          doc.libraryBrush = decodeBrushFile(encodeBrushFile([b]))
              .brushes
              .single;
          doc.start(const Offset(40, 120), 1, 0, 0);
          for (int x = 41; x <= 260; x++)
            doc.extend(Offset(x.toDouble(), 120), 1, 0, 0);
          doc.finish();
          expect(pixels(), mark);
          doc.region = null;
          doc.undo();
          doc.start(const Offset(127, 128), 1, 0, 0);
          doc.finish();
          expect(pixels().any((v) => v != 0), true);
          doc.undo();
          doc.start(const Offset(127, 128), 1, 0, 0);
          doc.cancel();
          expect(pixels(), everyElement(0));
        }
        expect(marks.length, configurations(source).length);
      },
    );
  }
  test(
    'compact families retain searchable variants and independent custom tips',
    () async {
      final dir = Directory.systemTemp.createTempSync('tip-families');
      addTearDown(() => dir.deleteSync(recursive: true));
      final shelf = await BrushPreferences.load(dir);
      final all = shelf.brushesIn(null);
      final compact = familyShelf(all, shelf.custom);
      expect(
        compact.map((b) => b.name),
        containsAll(['Pencil', 'Ink', 'Airbrush', 'Fur', 'Fire']),
      );
      expect(compact.map((b) => b.name), isNot(contains('Hard airbrush')));
      final hard = all.singleWhere((b) => b.name == 'Hard airbrush');
      expect(familyShelf(all, {hard.id}), contains(hard));
    },
  );
}
