import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/color_tools.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/palette_import.dart';
import 'package:ink_lab/quick_crop.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';
import 'support/photo_picker.dart';

final gpl = utf8.encode(
  'GIMP Palette\nName: Ocean\nColumns: 2\n#\n0 0 255 Blue\n0 255 0 Green\n',
);

void main() {
  test('GPL, RGB ASE and hex lists validate complete files', () {
    final ase = Uint8List.fromList([
      ...ascii.encode('ASEF'),
      0,
      1,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
      1,
      0,
      0,
      0,
      22,
      0,
      1,
      0,
      0,
      ...ascii.encode('RGB '),
      0x3f,
      0x80,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      2,
    ]);
    expect(parsePalette('Red.ase', ase).colors, [0xffff0000]);
    for (var i = 0; i < ase.length; i++) {
      expect(
        () => parsePalette('Red.ase', ase.sublist(0, i)),
        throwsFormatException,
      );
    }
    expect(parsePalette('a.gpl', gpl).name, 'Ocean');
    expect(
      parsePalette('x.HEX', utf8.encode('#FF00cc, 112233\nff00cc')).colors,
      [0xffff00cc, 0xff112233],
    );
    for (final (name, data) in [
      ('a.gpl', 'GIMP Palette\n256 0 1'),
      ('b.txt', '#112233 INVALID'),
      ('c.swatches', 'ffffff'),
      (
        'd.hex',
        List.generate(65, (n) => n.toRadixString(16).padLeft(6, '0')).join(' '),
      ),
    ]) {
      expect(
        () => parsePalette(name, utf8.encode(data)),
        throwsFormatException,
      );
    }
  });
  test('alpha weighted sampling ignores invisible colors', () async {
    final source = img.Image(width: 20, height: 20, numChannels: 4);
    final photo = await ImportPhoto.open(img.encodePng(source));
    await expectLater(photoPalette(photo, photo.bounds), throwsFormatException);
    for (final p in source) {
      if (p.x < 5)
        p.setRgba(255, 0, 0, 255);
      else if (p.x < 16)
        p.setRgba(0, 0, 255, 51);
      else
        p.setRgba(0, 255, 0, 0);
    }
    final mixed = await ImportPhoto.open(img.encodePng(source));
    expect(await photoPalette(mixed, mixed.bounds), [0xffff0000, 0xff0000ff]);
  });
  for (final size in [const Size(390, 844), const Size(1180, 820)]) {
    testWidgets(
      'Colors > Palettes imports, edits and saves cropped colors on $size',
      (t) async {
        final view = CanvasSnapshot(t);
        await view.open(Sketch(width: 128, height: 128));
        await t.binding.setSurfaceSize(size);
        await t.pumpAndSettle();
        final page = t.widget<DrawingPage>(find.byType(DrawingPage));
        final Directory dir = page.brushDirectory!;
        final picker = setupPicker(dir.path);
        final dynamic state = t.state(find.byType(DrawingPage));
        final ArtistColors shelf = state.colors;
        final Sketch doc = view.paper.widget.doc;
        final before = (doc.color, doc.layerCount, doc.undoCount);
        shelf.toggle(0xffabcdef);
        Future<void> tap(Finder item) async {
          await t.ensureVisible(item);
          await t.tap(item);
          await t.pumpAndSettle();
        }

        await tap(find.byTooltip('Colors'));
        await tap(find.byTooltip('Palettes'));
        picker.result = FixturePhoto(gpl, 'my.gpl');
        await tap(find.text('Import palette'));
        expect(find.text('Ocean'), findsOneWidget);
        await tap(find.byTooltip('Toggle #00FF00'));
        await tap(find.text('Save palette'));
        expect(shelf.palette, [0xff0000ff]);
        picker.result = FixturePhoto(twoColors(), 'Sun.png');
        await tap(find.text('From image'));
        await cropLeftHalf(t);
        await tap(find.text('Cancel'));
        expect(shelf.palettes.length, 2);
        await tap(find.text('From image'));
        await cropLeftHalf(t);
        await tap(find.text('Generate'));
        await waitFor(
          t,
          () => find.text('Preview palette').evaluate().isNotEmpty,
        );
        await t.pumpAndSettle();
        expect(find.byTooltip('Toggle #FF0000'), findsOneWidget);
        expect(find.byTooltip('Toggle #0000FF'), findsNothing);
        await t.enterText(find.byType(TextFormField), 'Red half');
        t.testTextInput.hide();
        await tap(find.text('Save palette'));
        expect((doc.color, doc.layerCount, doc.undoCount), before);
        final reopened = ArtistColors();
        var done = false;
        shelf.flush().then((_) => reopened.load(dir)).then((_) => done = true);
        await waitFor(t, () => done);
        expect(reopened.palettes.map((p) => p.name), [
          'My palette',
          'Ocean',
          'Red half',
        ]);
        expect(reopened.palettes.first.colors, [0xffabcdef]);
        expect(reopened.palette, [0xffff0000]);
        await tap(find.byTooltip('Close colors'));
        await view.close();
      },
    );
  }
}
