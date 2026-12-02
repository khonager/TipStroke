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
    await gallery.move(same, toTrash: true);
    await expectLater(
      gallery.createNativeCopy('source-id', 'Copy', write),
      throwsFormatException,
    );
    expect(await gallery.list(), isEmpty);
    expect((await gallery.list(trash: true)).single.id, copy.id);
  });
}
