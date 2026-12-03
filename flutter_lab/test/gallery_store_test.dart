import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_store.dart';

void main() {
  late Directory root;
  late GalleryStore gallery;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('tipstroke-gallery');
    gallery = GalleryStore(root);
  });
  tearDown(() => root.delete(recursive: true));

  test(
    'creates, renames, duplicates and restores independent project directories',
    () async {
      await gallery.initialize();
      final original = await gallery.create(
        'First',
        initializeDrawing: (file) async {
          await file.writeAsString('manifest');
          final tiles = await Directory('${file.path}.tiles').create();
          await File('${tiles.path}/tile').writeAsString('original');
        },
      );
      final copy = await gallery.duplicate(original);
      expect(copy.name, 'First copy');
      final copyTile = File('${copy.sketchFile.path}.tiles/tile');
      expect(await copyTile.readAsString(), 'original');
      await copyTile.writeAsString('copy');
      expect(
        await File('${original.sketchFile.path}.tiles/tile').readAsString(),
        'original',
      );
      await gallery.rename(original, '  Name / safe  ');
      final trashed = await gallery.move(original, toTrash: true);
      expect((await gallery.list()).single.id, copy.id);
      expect((await gallery.list(trash: true)).single.name, 'Name / safe');
      await gallery.move(trashed, toTrash: false);
      expect(
        (await gallery.list()).map((p) => p.name),
        unorderedEquals(['Name / safe', 'First copy']),
      );
    },
  );

  test(
    'old Flutter canvas is recovered once, even when moved to trash',
    () async {
      final source = File('${root.path}/sketch.bin');
      await source.writeAsBytes([1, 2, 3]);
      await gallery.initialize();
      final recovered = (await gallery.list()).single;
      expect(recovered.name, 'Lab sketch');
      expect(await recovered.sketchFile.readAsBytes(), [1, 2, 3]);
      expect(await source.readAsBytes(), [1, 2, 3]);
      await gallery.move(recovered, toTrash: true);
      await GalleryStore(root).initialize();
      expect(await gallery.list(), isEmpty);
      expect((await gallery.list(trash: true)).single.id, recovered.id);
    },
  );

  test('gallery uses saved orientation before a rotated cover exists', () async {
    await gallery.initialize();
    final doc = Sketch(width: 80, height: 20)..galleryRotationQuarterTurns = 1;
    for (var i = 0; i < 12; i++) {
      doc.addLayer();
    }
    final p = await gallery.create('Rotated', initializeDrawing: (f) => SketchStore(f).save(doc));
    expect(p.aspectRatio, .25);
    await p.sketchFile.rename('${p.sketchFile.path}.previous');
    expect((await gallery.list()).single.aspectRatio, .25);
  });

  test('recovers a backup-only lab drawing with its media and replay', () async {
    final files = [
      'sketch.bin.previous',
      'sketch.bin.tiles/brush.z',
      'sketch.bin.progress/frame-000000.json',
      'sketch.bin.progress/current.tiles/first.z',
      'media/film.mp4',
    ];
    for (final name in files) {
      final file = File('${root.path}/$name');
      await file.parent.create(recursive: true);
      await file.writeAsString(name);
    }
    await gallery.initialize();
    final recovered = (await gallery.list()).single;
    for (final name in files) {
      expect(await File('${recovered.directory.path}/$name').readAsString(), name);
    }
  });

  test(
    'vault preserves whole projects and excludes them from gallery and trash after restart',
    () async {
      final old = File('${root.path}/sketch.bin');
      await old.writeAsBytes([1, 2, 3]);
      await gallery.initialize();
      final recovered = (await gallery.list()).single;
      final media = File('${recovered.directory.path}/media/film.mp4');
      await media.parent.create();
      await media.writeAsBytes([4, 5]);
      final hidden = await gallery.moveVault(recovered, intoVault: true);
      final reopened = GalleryStore(root);
      await reopened.initialize();
      expect(await reopened.list(), isEmpty);
      expect(await reopened.list(trash: true), isEmpty);
      expect((await reopened.listVault()).single.id, recovered.id);
      final restored = await reopened.moveVault(hidden, intoVault: false);
      expect(await restored.sketchFile.readAsBytes(), [1, 2, 3]);
      expect(await media.readAsBytes(), [4, 5]);
      expect(await reopened.listVault(), isEmpty);
    },
  );

  test('incomplete imports stay outside the gallery', () async {
    await gallery.initialize();
    await expectLater(
      gallery.create(
        'broken',
        initializeDrawing: (file) async {
          await file.writeAsString('partial');
          throw const FormatException('Failed');
        },
      ),
      throwsFormatException,
    );
    expect(await gallery.list(), isEmpty);
    expect(await Directory('${root.path}/projects').list().toList(), isEmpty);
  });

  test('identified legacy copies are reused without restoring Trash', () async {
    await gallery.initialize();
    Future<void> write(File file) => file.writeAsString('source');
    final copy = await gallery.createNativeCopy('source-id', 'Copy', write);
    await copy.sketchFile.writeAsString('edited');
    final same = await GalleryStore(
      root,
    ).createNativeCopy('source-id', 'Copy', write);
    expect(same.id, copy.id);
    expect(await same.sketchFile.readAsString(), 'edited');
    expect(await gallery.copiedNativeIds(), {'source-id'});
    final hidden = await gallery.moveVault(same, intoVault: true);
    expect(await gallery.copiedNativeIds(), {'source-id'});
    await expectLater(gallery.reusableNativeCopy('source-id'), throwsFormatException);
    expect(await gallery.list(), isEmpty);
    final restored = await gallery.moveVault(hidden, intoVault: false);
    await gallery.move(restored, toTrash: true);
    expect(await gallery.copiedNativeIds(), {'source-id'});
    await expectLater(
      gallery.createNativeCopy('source-id', 'Copy', write),
      throwsFormatException,
    );
    expect(await gallery.list(), isEmpty);
    expect((await gallery.list(trash: true)).single.id, copy.id);
  });
}
