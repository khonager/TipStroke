import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/quick_crop.dart';
import 'package:image/image.dart' as img;

import 'support/photo_picker.dart';

void main() {
  test('EXIF rotation uses displayed dimensions and pixels', () async {
    final source = img.decodePng(twoColors())!;
    source.exif.imageIfd.orientation = 6;
    final photo = await ImportPhoto.open(img.encodeJpg(source));
    expect((photo.bounds.width, photo.bounds.height), (64, 128));
    final result = img.decodePng(
      await photo.cropped(const Crop(0, 0, 64, 64)),
    )!;
    expect(result.getPixel(32, 32).r, greaterThan(240));
  });
  for (final size in [const Size(390, 844), const Size(1180, 820)]) {
    testWidgets('Gallery Import Photo crops before resolution on $size', (
      t,
    ) async {
      await t.binding.setSurfaceSize(size);
      addTearDown(() => t.binding.setSurfaceSize(null));
      final dir = Directory.systemTemp.createTempSync('crop');
      addTearDown(() => dir.deleteSync(recursive: true));
      final bytes = twoColors();
      setupPicker(dir.path).result = FixturePhoto(bytes);
      GalleryProject? project;
      await t.pumpWidget(
        MaterialApp(
          home: GalleryPage(
            supportDirectory: dir,
            editor: (p) {
              project = p;
              return const SizedBox();
            },
          ),
        ),
      );
      await waitFor(t, () => find.byTooltip('Import').evaluate().isNotEmpty);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.byTooltip('Import'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Photo'));
      await cropLeftHalf(t);
      await t.tap(find.text('Reset'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('128 × 64 px'), findsOneWidget);
      await cropLeftHalf(t);
      await t.tap(find.text('Next'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('64 × 64 → 64 × 64 px'), findsOneWidget);
      t.widget<Slider>(find.byType(Slider)).onChanged!(50);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('64 × 64 → 32 × 32 px'), findsOneWidget);
      await t.tap(find.text('Create'));
      await waitFor(t, () => project != null);
      final doc = Sketch();
      await t.runAsync(() async {
        expect(await SketchStore(project!.sketchFile).open(doc), isTrue);
      });
      expect((doc.width, doc.height), (32, 32));
      expect((doc.layerPhoto(0)!.width, doc.layerPhoto(0)!.height), (64, 64));
      expect(doc.compositePixel(16, 16), 0xffff0000);
      expect(bytes, orderedEquals(twoColors()));
      await t.pumpWidget(const SizedBox());
    });
  }
}
