import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/gallery_inspection.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/page_book.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  late Directory support;
  late GalleryStore gallery;
  late GalleryProject project;
  Future<void> seed() async {
    support = await Directory.systemTemp.createTemp('automatic-preview');
    gallery = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    await gallery.initialize();
    project = await gallery.create(
      'Preview',
      initializeDrawing: (file) async {
        final doc = Sketch(width: 80, height: 40)..setBackground(0xffff0000, 1);
        await SketchStore(file).save(doc);
        await saveGalleryThumbnail(doc, file);
      },
    );
  }

  Future<void> edit() async {
    final doc = Sketch(), store = SketchStore(project.sketchFile);
    await store.open(doc);
    doc
      ..setBackground(0xff0000ff, 1)
      ..galleryRotationQuarterTurns = 1;
    await store.save(doc);
  }

  test(
    'a saved revision replaces an older PNG even with the same timestamp',
    () async {
      await seed();
      addTearDown(() => support.delete(recursive: true));
      final time = DateTime.utc(2025);
      await project.sketchFile.setLastModified(time);
      final before = (await gallery.list()).single;
      await edit();
      await project.sketchFile.setLastModified(time);
      final after = (await gallery.list()).single;
      expect(after.modified, before.modified);
      expect(after.aspectRatio, .5);
      for (final edge in [null, 32, 64]) {
        expect(
          galleryThumbnail(after, maxEdge: edge),
          isNot(galleryThumbnail(before, maxEdge: edge)),
        );
      }
      final file = File('${after.directory.path}/thumbnail.png');
      final bytes = await loadGalleryCover(after.sketchFile);
      final png = img.decodePng(bytes)!;
      expect((png.width, png.height), (40, 80));
      expect(png.getPixel(10, 10).b, 255);
      expect(await file.readAsBytes(), bytes);
      await file.writeAsBytes([1, 2, 3]);
      expect(await loadGalleryCover(after.sketchFile), bytes);
      expect(await file.readAsBytes(), bytes);
      await file.delete();
      expect(await loadGalleryCover(after.sketchFile), bytes);
      expect(await file.exists(), isTrue);
    },
  );

  test(
    'a palette change refreshes a page without resaving its artwork',
    () async {
      final folder = await Directory.systemTemp.createTemp('book-preview');
      addTearDown(() => folder.delete(recursive: true));
      final book = await PageBook.create(folder, 48, 48, PageLayout.left);
      final ink = PageBook.newId();
      book.setColor(ink, (name: 'Ink', rgb: 0xffff0000));
      await book.save();
      final file = book.artwork(book.currentId);
      final store = SketchStore(file);
      final doc = Sketch();
      await store.open(doc);
      doc.addLinkedColorLayer(0xffff0000, name: 'Ink', pageColorId: ink);
      await doc.fillAt(10, 10);
      await store.save(doc);
      final saved = await file.readAsBytes();
      final first = img.decodePng(await loadGalleryCover(file, book: book))!;
      expect(first.getPixel(10, 10).b, 0);
      book.setColor(ink, (name: 'Ink', rgb: 0xff0000ff));
      await book.save();
      final second = img.decodePng(await loadGalleryCover(file, book: book))!;
      expect(second.getPixel(10, 10).b, 255);
      expect(second.getPixel(10, 10).r, 0);
      expect(await file.readAsBytes(), saved);
    },
  );

  testWidgets('a visible card updates on save without entering the editor', (
    t,
  ) async {
    await t.runAsync(seed);
    addTearDown(() => support.delete(recursive: true));
    await t.pumpWidget(
      MaterialApp(
        home: GalleryPage(
          supportDirectory: support,
          editor: (_) => throw StateError('Editor should never open'),
        ),
      ),
    );
    final image = find.descendant(
      of: find.byKey(ValueKey('thumbnail-${project.id}')),
      matching: find.byType(RawImage),
    );
    Future<void> waitFor(int width, int channel) async {
      for (int i = 0; i < 350; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump(const Duration(milliseconds: 16));
        if (image.evaluate().isEmpty) continue;
        final raster = t.widget<RawImage>(image).image;
        if (raster == null || raster.width != width) continue;
        final pixels = await t.runAsync(
          () => raster.toByteData(format: ui.ImageByteFormat.rawRgba),
        );
        expect(pixels!.getUint8(channel), 255);
        return;
      }
      fail('No updated thumbnail of width $width');
    }

    await waitFor(80, 0);
    await t.runAsync(edit);
    await waitFor(40, 2);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
