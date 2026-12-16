import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'native_import.dart';
import 'native_package_picker.dart';
import 'page_book.dart';
import 'sketch_store.dart';
import 'vector_art.dart';
import 'vector_editor.dart';

const _assets = 'assets/samples/';

enum SampleDrawing {
  wisp('Will-o’-the-wisp', 'Animation · 12 frames'),
  beacon('Night watch', 'SVG · Editable paths'),
  moon('Paper moon', 'Manga · Right to left'),
  garden('Moon garden', 'Comic · Left to right'),
  lake('Still water', 'Pixel art · 64 × 64'),
  chart('Star chart', 'Photo · NASA / ISS'),
  tide('High tide', 'GIF · Bubbles'),
  orbit('In orbit', 'Video · NASA / ISS');

  const SampleDrawing(this.title, this.description);
  final String title, description;
  String get cover => 'covers/$name.png';

  // GalleryStore stages a fresh project for each pick, including media files.
  Future<void> initialize(File file) async {
    if (this == beacon) {
      final frame = VectorFrame.parse(
        await rootBundle.loadString('${_assets}beacon.svg'),
      );
      await SketchStore(file).save(await vectorCover([frame.svg()], frame));
      return;
    }
    final data = await rootBundle.load('$_assets$name.tipstroke');
    final source = await File('${file.parent.path}/$name.tipstroke')
        .writeAsBytes(Uint8List.sublistView(data));
    try {
      await visitNativePackage(
        source,
        (_, _, sketch, _) async {
          await persistImportedMedia(sketch, file.parent);
          if (sketch.pendingVideoSources.isNotEmpty)
            sketch.videoDirectory = file.parent;
          await SketchStore(file).save(sketch);
        },
        visitBook: (directory, _) async {
          final book = await PageBook.open(directory);
          await book.copyPublishedTo(file.parent, validate: true);
        },
      );
    } finally {
      await source.delete();
    }
  }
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
