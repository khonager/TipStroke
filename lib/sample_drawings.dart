import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;

import 'media_import.dart';
import 'page_book.dart';
import 'photo_import.dart';
import 'sketch.dart';
import 'sketch_store.dart';
import 'vector_art.dart';
import 'vector_editor.dart';

const _assets = 'assets/samples/';

Future<Uint8List> _bytes(String name) async =>
    Uint8List.sublistView(await rootBundle.load('$_assets$name'));

enum SampleDrawing {
  wisp('Will-o’-the-wisp', 'Animation · 12 frames', 'covers/ghost.png'),
  beacon('Night watch', 'SVG · Editable paths', 'covers/beacon.png'),
  crane('Paper moon', 'Manga · Right to left', 'crane1.jpg'),
  seed('Moon garden', 'Comic · Left to right', 'seed0.jpg'),
  lake('Still water', 'Pixel art · 64 × 64', 'covers/pixel.png'),
  cafe('Lemon light', 'Image · Gouache', 'cafe.jpg'),
  tide('High tide', 'GIF · Jellyfish', 'covers/sea0.png'),
  flight('Drift', 'Video · Balloon ride', 'covers/flight0.png');

  const SampleDrawing(this.title, this.description, this.cover);
  final String title, description, cover;

  // GalleryStore stages a fresh project for each pick, including media files.
  Future<void> initialize(File file) async {
    final Sketch sketch;
    switch (this) {
      case crane:
      case seed:
        final manga = this == crane;
        final book = await PageBook.create(
          file.parent,
          768,
          1024,
          manga ? PageLayout.left : PageLayout.right,
        );
        for (var index = 0; index < 2; index++) {
          if (index > 0) await book.edit('add');
          final page = manga ? 1 - index : index;
          final doc = await photoDrawingBytes(
            await _bytes('$name$page.jpg'),
            title,
          );
          doc.convertPhotoToPaint(0);
          final store = SketchStore(book.artwork(book.currentId));
          await store.open(Sketch());
          await store.save(doc);
        }
        await book.select(0);
        await book.finishSession();
        return;
      case beacon:
        final frame = VectorFrame.parse(
          await rootBundle.loadString('${_assets}beacon.svg'),
        );
        sketch = await vectorCover([frame.svg()], frame);
      case lake:
      case wisp:
        sketch = await _pixelDrawing(animated: this == wisp);
      case cafe:
        sketch = await photoDrawingBytes(await _bytes(cover), title);
      case tide:
      case flight:
        final filename = this == tide ? 'tide.gif' : 'flight.mp4';
        final source = await File('${file.parent.path}/$filename')
            .writeAsBytes(await _bytes(filename));
        final clip = await ImportedClip.read(source, filename);
        await clip.copyInto(file.parent);
        await source.delete();
        sketch = clip.newDrawing()..videoDirectory = file.parent;
    }
    await SketchStore(file).save(sketch);
  }
}

// Each 64×64 cel fits in the upper left of one sparse paint tile.
Future<Sketch> _pixelDrawing({required bool animated}) async {
  final doc = Sketch(width: 64, height: 64);
  if (animated) {
    doc.configureImportedTimeline(
      [for (var i = 0; i < 12; i++) (id: 'wisp-$i', exposure: 1)],
      fps: 12,
      mode: PlaybackMode.loop,
      selected: 0,
    );
  }
  Future<void> paint(String asset, String label, int frames) async {
    final sheet = img.decodePng(await _bytes('$asset.png'))!;
    doc.renameLayer(doc.activeLayer, label);
    for (var i = 0; i < frames; i++) {
      doc.selectFrame(i);
      final tile = Uint32List(Sketch.tilePixels);
      for (var y = 0; y < 64; y++) {
        for (var x = 0; x < 64; x++) {
          final p = sheet.getPixel(x, y + i * 64);
          tile[y * Sketch.tileSize + x] =
              (p.a.toInt() << 24) |
              (p.r.toInt() << 16) |
              (p.g.toInt() << 8) |
              p.b.toInt();
        }
      }
      doc.addImportedTiles(doc.activeLayer, {0: tile});
    }
  }

  if (animated) {
    await paint('night', 'Night sky', 1);
    doc.setTimelineBackground(0, true);
    doc.addLayer();
    await paint('wisp', 'Wisp', doc.frameCount);
    doc.selectFrame(0);
  } else {
    await paint('lake', 'Sunset', 1);
    doc.addLayer();
    await paint('pines', 'Pines', 1);
  }
  doc.resetHistory();
  return doc;
}

Future<SampleDrawing?> chooseSampleDrawing(BuildContext context) =>
    showDialog<SampleDrawing>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Sample drawings'),
        children: [
          for (final sample in SampleDrawing.values)
            ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  '$_assets${sample.cover}',
                  width: 48,
                  height: 48,
                  cacheWidth: 128,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.none,
                ),
              ),
              title: Text(sample.title),
              subtitle: Text(sample.description),
              onTap: () => Navigator.pop(context, sample),
            ),
        ],
      ),
    );
