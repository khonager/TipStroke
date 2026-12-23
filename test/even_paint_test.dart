import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/sketch.dart';

final tips = LibraryBrush.parse(
  File('assets/brushes/android_presets.json').readAsStringSync(),
);

LibraryBrush tip(String id) =>
    LibraryBrush.fromPackage(tips.firstWhere((b) => b.id == id).package());

Sketch page(LibraryBrush brush, {bool painted = false}) {
  final doc = Sketch(width: 256, height: 96)..tool = DrawingTool.pen;
  if (painted) {
    doc
      ..libraryBrush = tip('jetpack-round-v1')
      ..tipOpacity = 1
      ..size = 420
      ..color = 0xffecd4ab;
    doc.start(const Offset(128, 48), 1, 0, 0);
    doc.finish();
    expect(doc.read(127, 48), 0xffecd4ab);
  }
  return doc
    ..libraryBrush = brush
    ..size = 58
    ..color = 0xff203869;
}

List<int> pixels(Sketch doc) => [
  for (var y = 0; y < doc.height; y++)
    for (var x = 0; x < doc.width; x++) doc.read(x, y),
];

bool stroke(
  Sketch doc, {
  double y = 48,
  double pressure = .74,
  double tilt = 1.1,
}) {
  doc.start(Offset(82, y), pressure, tilt, .3);
  doc.extend(Offset(172, y), pressure, tilt, .3);
  return doc.finish();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final id in [
    'pencil-v1',
    'airbrush-v1',
    'hard-airbrush-v1',
    'jetpack-round-v1',
    'jetpack-graphite-v1',
    'ink-v1',
  ]) {
    test(
      '$id keeps grain and coverage across pen lifts on clear and painted tiles',
      () {
        final brush = tip(id);
        expect(brush.studio.buildUp, isTrue);
        brush.studio.buildUp = false;
        if (id == 'ink-v1') brush.grainType = 'GRAPHITE';
        final copy = decodeBrushFile(encodeBrushFile([brush])).brushes.single;
        final restored = tip(id)..restore(copy.preferences());
        expect(restored.studio.buildUp, isFalse);
        expect(restored.style, brush.style);
        for (final background in [false, true]) {
          for (final opacity in [.43, 1.0]) {
            final doc = page(restored, painted: background)
              ..tipOpacity = opacity;
            final blank = pixels(doc);
            expect(stroke(doc), isTrue);
            final first = pixels(doc);
            expect(first, isNot(blank));
            expect(stroke(doc), isFalse, reason: '$background $opacity');
            expect(pixels(doc), first);
            doc.undo();
            expect(pixels(doc), blank);
            doc.redo();
            expect(stroke(doc), isFalse);
            expect(pixels(doc), first);
          }
        }
      },
    );
  }

  test('crossing graphite ink strokes keep the same canvas texture', () {
    final brush = tip('ink-v1')
      ..grainType = 'GRAPHITE'
      ..grainOnCanvas = true
      ..grainDepth = .4
      ..minOpacity = 1;
    brush.studio.buildUp = false;
    for (final painted in [false, true]) {
      final doc = page(brush, painted: painted)..tipOpacity = 1;
      List<int> crossing() => [
        for (var y = 41; y < 55; y++)
          for (var x = 121; x < 135; x++) doc.read(x, y),
      ];
      stroke(doc, pressure: 1, tilt: 0);
      final before = crossing();
      expect(before.toSet().length, greaterThan(1), reason: 'Visible grain');
      doc.start(const Offset(128, 4), .42, 0, 0);
      doc.extend(const Offset(128, 92), .42, 0, 0);
      expect(doc.finish(), isTrue);
      expect(crossing(), before);
    }
  });

  test('alpha lock and feathered reference edges keep their coverage', () {
    for (final reference in [false, true]) {
      final doc = page(tip('jetpack-round-v1'))
        ..tipOpacity = .5
        ..size = 80;
      stroke(doc, pressure: 1, tilt: 0);
      final alpha = doc.read(127, 48) >>> 24;
      expect(alpha, inInclusiveRange(126, 129));
      if (reference) {
        doc.setReferenceLayer(0, true);
        doc.addLayer();
      } else {
        doc.setAlphaLocked(0, true);
      }
      final brush = tip('airbrush-v1');
      brush.studio.buildUp = false;
      doc
        ..libraryBrush = brush
        ..color = 0xffac3322
        ..tipOpacity = .7;
      expect(stroke(doc, pressure: 1), isTrue);
      final first = pixels(doc);
      expect(doc.read(127, 48) >>> 24, reference ? lessThan(alpha) : alpha);
      expect(stroke(doc, pressure: 1), isFalse);
      expect(pixels(doc), first);
    }
  });

  test(
    'a stronger pass replaces weaker coverage and another colour still paints',
    () {
      for (final painted in [false, true]) {
        final b = tip('airbrush-v1')
          ..minOpacity = .04
          ..minWidth = 1;
        b.studio.buildUp = false;
        final doc = page(b, painted: painted);
        stroke(doc, pressure: .19);
        final weak = pixels(doc);
        stroke(doc, pressure: 1);
        final strong = pixels(doc);
        expect(weak, isNot(strong));
        final single = page(b, painted: painted);
        stroke(single, pressure: 1);
        expect(strong, pixels(single));
        expect(stroke(doc, pressure: .19), isFalse);
        doc.color = 0xffcc2670;
        expect(stroke(doc, pressure: .7), isTrue);
        final second = pixels(doc);
        expect(second, isNot(strong));
        expect(stroke(doc, pressure: .7), isFalse);
        expect(pixels(doc), second);
        doc.undo();
        expect(pixels(doc), strong);
      }
    },
  );

  test('default stacks, flat passes survive cancellation, undo and editable replay', () async {
    final b = tip('pencil-v1')..opacity = .58;
    final layered = page(b);
    stroke(layered);
    final one = pixels(layered);
    expect(stroke(layered), isTrue);
    expect(pixels(layered), isNot(one));
    b.studio.buildUp = false;
    final doc = page(b, painted: true)..retainLastStroke = true;
    stroke(doc);
    final first = pixels(doc);
    doc.start(const Offset(120, 50), 1, .9, 0);
    doc.cancel();
    expect(stroke(doc), isFalse);
    expect(pixels(doc), first);
    expect(stroke(doc, y: 62), isTrue);
    final second = pixels(doc);
    final edit = doc.editLastStroke()!;
    expect(await edit.preview(), isTrue);
    expect(pixels(doc), second);
    edit.cancel();
    doc.undo();
    expect(pixels(doc), first);
    expect(stroke(doc), isFalse);
  });
  test('unrelated marks on the same tile and layer switches keep coverage independent', () {
    final brush = tip('airbrush-v1')..opacity = .56;
    brush.studio.buildUp = false;
    final doc = page(brush, painted: true);
    stroke(doc);
    final first = pixels(doc);
    final ink = doc.color;
    doc
      ..libraryBrush = tip('ink-v1')
      ..size = 6
      ..color = 0xff12ef32;
    doc.start(const Offset(9, 8), 1, 0, 0);
    expect(doc.finish(), isTrue);
    final marked = pixels(doc);
    expect(marked, isNot(first));
    doc
      ..libraryBrush = brush
      ..size = 58
      ..color = ink;
    expect(stroke(doc), isFalse);
    expect(pixels(doc), marked);
    doc.addLayer();
    expect(stroke(doc), isTrue);
    expect(stroke(doc), isFalse);
    doc.selectLayer(0);
    expect(stroke(doc), isFalse);
    expect(pixels(doc), marked);
  });
}
