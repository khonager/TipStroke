import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'gallery_store.dart';
import 'native_import.dart';
import 'native_package_picker.dart';
import 'page_book.dart';
import 'sketch_store.dart';
import 'vector_art.dart';
import 'vector_editor.dart';

const _assets = 'assets/samples/';

enum SampleDrawing {
  wisp('Will-o’-the-wisp', 'Animation · 12 frames', 1),
  beacon('Night watch', 'SVG · Editable paths', 1),
  moon('Paper moon', 'Manga · Right to left', 1),
  garden('Moon garden', 'Comic · Left to right', 1),
  lake('Still water', 'Pixel art · 64 × 64', 1),
  chart('Star chart', 'Photo · NASA / ISS', 1),
  tide('High tide', 'GIF · Bubbles', 1),
  orbit('In orbit', 'Video · NASA / ISS', 1);

  const SampleDrawing(this.title, this.description, this.revision);
  final String title, description;
  // Bump only the changed sample when publishing new artwork.
  final int revision;
  String get id => 'sample-$name-v$revision';
  AssetImage get cover => AssetImage('${_assets}covers/$name.png');
  double get ratio => switch (this) {
    moon || garden => 512 / 704,
    chart || orbit => 16 / 9,
    _ => 1,
  };

  // Unpack media into the same staging directory as the editable project.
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

/// Working copies live beside projects so the editor still finds the shared
/// brush library. They never enter user ordering, selection, Trash or vault.
class SampleLibrary {
  SampleLibrary(this.store);
  final GalleryStore store;
  static const stackId = 'builtin-samples';
  final entries = {
    for (final sample in SampleDrawing.values) sample.id: sample,
  };
  final opened = <String, GalleryProject>{};
  Directory get _root => Directory('${store.root.path}/samples');
  File get _removed => File('${store.root.path}/samples.removed');
  bool visible = false;

  Future<void> load() async {
    visible = !await _removed.exists();
    opened.clear();
    if (!await _root.exists()) return;
    if (!visible) {
      await _root.delete(recursive: true);
      return;
    }
    await for (final entry in _root.list(followLinks: false)) {
      if (entry is! Directory) continue;
      final id = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (entries.containsKey(id)) {
        try {
          opened[id] = await store.readProject(entry);
        } on Exception catch (error) {
          debugPrint('Could not read sample $id: $error');
        }
      } else if (id.startsWith('.creating-') || id.startsWith('sample-')) {
        await entry.delete(recursive: true);
      }
    }
  }

  Future<GalleryProject> open(SampleDrawing sample) async {
    final target = Directory('${_root.path}/${sample.id}');
    if (!await target.exists()) {
      await _root.create(recursive: true);
      final staging = await _root.createTemp('.creating-');
      try {
        await sample.initialize(File('${staging.path}/sketch.bin'));
        await File('${staging.path}/name.txt').writeAsString(sample.title);
        await staging.rename(target.path);
      } finally {
        if (await staging.exists()) await staging.delete(recursive: true);
      }
    }
    return opened[sample.id] = await store.readProject(target);
  }

  Future<GalleryProject> saveCopy(SampleDrawing sample) async {
    if (await Directory('${_root.path}/${sample.id}').exists()) {
      return store.duplicate(await open(sample));
    }
    return store.create(
      '${sample.title} copy',
      initializeDrawing: sample.initialize,
    );
  }

  Future<void> remove() async {
    await _removed.create();
    await load();
  }

  Future<void> restore() async {
    if (await _removed.exists()) await _removed.delete();
    await load();
  }
}
