import 'package:ink_lab/cel_tiles.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/layer_filters.dart';

void mark(Sketch doc, int x, int y, int color) {
  doc.tool = DrawingTool.pen;
  doc.color = color;
  doc.start(Offset(x.toDouble(), y.toDouble()), 1, 0, 0);
  doc.finish();
}

void main() {
  late Directory dir;
  late File file;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('sketch-store-test');
    file = File('${dir.path}/sketch.bin');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, dynamic> manifest() =>
      jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  Map<String, dynamic> tileNames() =>
      (manifest()['layers'] as List).first['tiles'] as Map<String, dynamic>;

  test('four painted layers survive queued saves around 32 undos and redos', () async {
    final doc = Sketch(width: 1024, height: 1024)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..size = 4;
    final store = SketchStore(file);
    final writes = <Future<void>>[];
    const colors = [0xff112233, 0xff224466, 0xff336699, 0xff4488cc];
    for (var layer = 0; layer < colors.length; layer++) {
      if (layer > 0) expect(doc.addLayer(), isTrue);
      mark(doc, 70, 50, colors[layer]);
      writes.add(store.save(doc));
    }
    for (var i = 0; i < 32; i++) {
      final y = (80 + i * 7).toDouble();
      doc.start(Offset(120, y), 1, 0, 0);
      doc.extend(Offset(200, y), 1, 0, 0);
      expect(doc.finish(), isTrue);
    }
    for (var i = 0; i < 32; i++) doc.undo();
    expect(doc.read(160, 80), 0);
    writes.add(store.save(doc));
    for (var i = 0; i < 32; i++) doc.redo();
    writes.add(store.save(doc));
    await Future.wait(writes);
    final reopened = Sketch();
    await SketchStore(file).open(reopened);
    expect((reopened.width, reopened.height, reopened.layerCount), (1024, 1024, 4));
    for (var layer = 0; layer < colors.length; layer++) {
      expect(reopened.layerPixel(layer, 70, 50), colors[layer]);
    }
    for (var i = 0; i < 32; i++) {
      expect(reopened.layerPixel(3, 160, 80 + i * 7), colors.last);
    }
  });

  test('drawing onion ghosts keeps neighboring saved frames pageable', () async {
    final doc = Sketch(width: 128, height: 128);
    mark(doc, 32, 32, 0xff225588);
    doc.addFrame();
    final store = SketchStore(file);
    await store.save(doc);
    final reopened = Sketch();
    await store.open(reopened);
    reopened.setOnionPreview(true);
    final ghost = reopened.compositeTile(0, showOnions: true)![32 * 128 + 32];
    expect(ghost, 0x4def626c);
    expect(reopened.read(32, 32), 0);
    final prepare = reopened.prepareFrame(0, () => true);
    expect(prepare, isNotNull);
    await prepare;
    reopened.selectFrame(0);
    expect(reopened.read(32, 32), 0xff225588);
  });

  test('a scrub cancelled between layers releases newly decoded paint', () async {
    final packed = Uint8List.fromList(zlib.encode(Uint8List(Sketch.tilePixels * 4)));
    final first = EncodedCelTile(packed), second = EncodedCelTile(packed);
    final a = CelTiles({0: first}), b = CelTiles({0: second});
    await CelTiles.prepareFrame([a, b], () => first.cached == null);
    expect(a.residentBuffers, isEmpty);
    expect(b.residentBuffers, isEmpty);
    await CelTiles.prepareFrame([a, b], () => true);
    expect(a.needsPreparation, isFalse);
    expect(b.needsPreparation, isFalse);
  });

  test('filter previews on a saved cel decode only in the worker and reject superseded paint', () async {
    final doc = Sketch(width: 128, height: 128);
    mark(doc, 32, 32, 0xff225588);
    doc.addFrame();
    final store = SketchStore(file);
    await store.save(doc);
    final reopened = Sketch();
    await store.open(reopened);
    final dormant = reopened.snapshotForDisk().layers.single.cels.values.single as CelTiles;
    final cold = dormant.encoded.values.single;
    reopened.selectFrame(0);
    expect(cold.cached, isNull);
    const settings = FilterSettings(radius: 2);
    final preview = await reopened.renderFilterPreview(0, settings);
    expect(preview![0]!.any((p) => p != 0), isTrue);
    expect(cold.cached, isNull);
    final stale = reopened.renderFilterPreview(0, settings);
    mark(reopened, 48, 48, 0xffaa3300);
    expect(await stale, isNull);
  });

  test('duplicating a saved layer and frame keeps compressed paint lazy and editable independently', () async {
    final doc = Sketch(width: 128, height: 128);
    mark(doc, 32, 32, 0xff225588);
    doc.addFrame();
    final store = SketchStore(file);
    await store.save(doc);
    final reopened = Sketch();
    await store.open(reopened);
    final dormant = reopened.snapshotForDisk().layers.single.cels.values.single as CelTiles;
    final cold = dormant.encoded.values.single;
    expect(reopened.duplicateLayer(0), isTrue);
    expect(cold.cached, isNull);
    reopened.selectFrame(0);
    expect(reopened.duplicateLayer(1), isTrue);
    expect(reopened.addFrame(duplicate: true), isTrue);
    expect(cold.cached, isNull);
    mark(reopened, 32, 32, 0xffaa3300);
    expect(reopened.layerPixel(2, 32, 32), 0xffaa3300);
    expect(reopened.layerPixel(1, 32, 32), 0xff225588);
    reopened.selectFrame(0);
    expect(reopened.layerPixel(2, 32, 32), 0xff225588);
  });

  test('moving cold animation paint to a layer preserves its frame on undo and redo', () async {
    final doc = Sketch(width: 128, height: 128);
    mark(doc, 32, 32, 0xff225588);
    doc.addFrame();
    final store = SketchStore(file);
    await store.save(doc);
    final reopened = Sketch();
    await store.open(reopened);
    final dormant = reopened.snapshotForDisk().layers.single.cels.values.single as CelTiles;
    final cold = dormant.encoded.values.single;
    reopened.selectFrame(0);
    expect(reopened.copyCelToLayer(move: true), isTrue);
    expect(cold.cached, isNull);
    expect(reopened.layerPixel(0, 32, 32), 0);
    reopened.selectFrame(1);
    reopened.undo();
    expect(reopened.layerCount, 1);
    expect(reopened.layerPixel(0, 32, 32), 0);
    reopened.redo();
    reopened.selectFrame(0);
    expect(cold.cached, isNull);
    expect(reopened.layerPixel(0, 32, 32), 0);
    expect(reopened.layerPixel(1, 32, 32), 0xff225588);
    reopened.undo();
    expect(reopened.layerPixel(0, 32, 32), 0xff225588);
  });

  test('unopened editable frames survive save, eviction, edits and a new store', () async {
    final doc = Sketch(width: 128, height: 128);
    for (var i = 0; i < 3; i++) {
      if (i > 0) doc.addFrame();
      mark(doc, 32, 32, 0xff003300 + i);
    }
    final store = SketchStore(file);
    await store.save(doc);
    final reopened = Sketch();
    await store.open(reopened);
    final dormant = reopened.snapshotForDisk().layers.single.cels.values;
    expect(dormant, hasLength(2));
    expect(dormant.every((cel) => cel is CelTiles && cel.encoded.length == 1), isTrue);
    var needed = true;
    final canceled = reopened.prepareFrame(0, () => needed);
    needed = false;
    await canceled;
    expect(reopened.selectedFrame, 2);
    final loading = reopened.prepareFrame(0, () => true);
    expect(loading, isNotNull);
    await loading;
    expect(reopened.prepareFrame(0, () => true), isNull);
    final cold = (reopened.snapshotForDisk().layers.single.cels[reopened.frameId(1)] as CelTiles).encoded.values.single;
    expect(cold.cached, isNull);
    final copy = SketchStore(File('${file.path}-portable'));
    await copy.save(reopened);
    expect(cold.cached, isNull);
    reopened.renameLayer(0, 'Saved while inactive');
    await store.save(reopened);
    reopened.selectFrame(0);
    expect(reopened.read(32, 32), 0xff003300);
    mark(reopened, 32, 32, 0xff990011);
    reopened.selectFrame(1);
    reopened.reportMemoryPressure();
    reopened.selectFrame(0);
    expect(reopened.read(32, 32), 0xff990011);
    reopened.undo();
    expect(reopened.read(32, 32), 0xff003300);
    reopened.redo();
    await store.save(reopened);
    for (final entry in [(copy, 0xff003300), (store, 0xff990011)]) {
      final loaded = Sketch();
      await entry.$1.open(loaded);
      loaded.selectFrame(0);
      expect(loaded.read(32, 32), entry.$2);
      loaded.selectFrame(1);
      expect(loaded.read(32, 32), 0xff003301);
      loaded.selectFrame(2);
      expect(loaded.read(32, 32), 0xff003302);
    }
  });

  test(
    'gallery skips invisible paint but retains hidden clipping sources',
    () async {
      final doc = Sketch(width: 128, height: 128);
      mark(doc, 20, 20, 0xff000000);
      doc.addLayer();
      mark(doc, 20, 20, 0xffff0000);
      expect(doc.setLayerClip(1, 0), isTrue);
      doc.setLayerVisible(0, false);
      doc.addLayer();
      mark(doc, 50, 50, 0xff00ff00);
      doc.setLayerOpacity(2, 0);
      doc.addLayer();
      mark(doc, 90, 90, 0xff0000ff);
      doc.setLayerVisible(3, false);
      await SketchStore(file).save(doc);
      final preview = Sketch();
      await SketchStore(file).readArtwork(preview);
      expect(preview.allocatedTileCount, 2);
      for (final point in [20, 50, 90]) {
        expect(
          preview.compositePixel(point, point),
          doc.compositePixel(point, point),
        );
      }
      expect(preview.compositePixel(20, 20), 0xffff0000);
      final editable = Sketch();
      await SketchStore(file).open(editable);
      expect(editable.allocatedTileCount, 4);
      editable.setLayerVisible(3, true);
      expect(editable.compositePixel(90, 90), 0xff0000ff);
    },
  );

  test(
    'animation export holds one saved generation and reads only requested cels',
    () async {
      final doc = Sketch(width: 128, height: 128);
      for (var i = 0; i < 32; i++) {
        if (i > 0) doc.addFrame();
        mark(doc, 32, 32, 0xff110000 + i);
      }
      final store = SketchStore(file);
      await store.save(doc);
      Future<void>? saving;
      var saved = false;
      await store.withAnimationFrames((selected, read) async {
        expect(read, isNotNull);
        expect(selected.snapshotForDisk().layers.first.cels, isEmpty);
        mark(doc, 32, 32, 0xff005511);
        saving = store.save(doc).then((_) => saved = true);
        for (final i in [31, 0, 15, 31]) {
          final frame = await read!(i);
          expect(frame.allocatedTileCount, 1);
          expect(frame.snapshotForDisk().layers.first.cels, isEmpty);
          expect(frame.read(32, 32), 0xff110000 + i);
        }
        expect(saved, isFalse);
      });
      await saving;
      final reopened = Sketch();
      await store.open(reopened);
      expect(reopened.read(32, 32), 0xff005511);
    },
  );
  for (final animation in [false, true]) {
    test(
      'gallery read (animation: $animation) retains all backup cels on the next save',
      () async {
        final doc = Sketch(width: 128, height: 128);
        final store = SketchStore(file);
        mark(doc, 32, 32, 0xffee0000);
        doc.addFrame();
        mark(doc, 32, 32, 0xff0000ee);
        await store.save(doc);
        // Both cels belong to the primary and the backup.
        doc.renameLayer(0, 'Ink');
        await store.save(doc);
        if (animation) {
          await store.withAnimationFrames((selected, read) async {
            expect((await read!(0)).read(32, 32), 0xffee0000);
          });
          doc.selectFrame(1);
        } else {
          await store.readArtwork(Sketch());
          doc.selectFrame(0);
        }
        mark(doc, 32, 32, 0xff332211);
        await store.save(doc);
        await file.writeAsString('{damaged');
        final recovered = Sketch();
        expect(await SketchStore(file).open(recovered), isTrue);
        for (final (frame, color) in [(0, 0xffee0000), (1, 0xff0000ee)]) {
          recovered.selectFrame(frame);
          expect(recovered.read(32, 32), color);
        }
      },
    );
  }

  test('paged export releases lookup entries after leaving unrelated cels', () async {
    final doc = Sketch(width: 128, height: 128);
    mark(doc, 32, 32, 0xffcc2200);
    doc.addFrame();
    mark(doc, 32, 32, 0xff117799);
    doc.addFrame();
    final store = SketchStore(file);
    await store.save(doc);
    await store.withAnimationFrames((_, read) async {
      final first = await read!(0);
      final other = await read(1);
      expect(other.read(32, 32), 0xff117799);
      final revisited = await read(0);
      expect(revisited.tiles.single, isNot(same(first.tiles.single)));
      expect(revisited.read(32, 32), first.read(32, 32));
    });
  });

  test('two nonselected export frames share their retained paint', () async {
    final doc = Sketch(width: 128, height: 128);
    mark(doc, 32, 32, 0xffcc2200);
    doc.addFrame(duplicate: true);
    doc.addFrame();
    final store = SketchStore(file);
    await store.save(doc);
    await store.withAnimationFrames((selected, read) async {
      expect(selected.allocatedTileCount, 0);
      final first = await read!(0);
      final second = await read(1);
      expect(second.tiles.single, same(first.tiles.single));
      mark(second, 32, 32, 0xff117799);
      expect(first.read(32, 32), 0xffcc2200);
      expect(second.read(32, 32), 0xff117799);
    });
  });

  test(
    'export frames reuse shared paint and isolate edits to a duplicate',
    () async {
      final doc = Sketch(width: 128, height: 128);
      mark(doc, 32, 32, 0xffee0000);
      doc.addFrame(duplicate: true);
      doc.addLayer();
      doc.setTimelineBackground(1, true);
      mark(doc, 64, 64, 0xff00ee00);
      final store = SketchStore(file);
      await store.save(doc);
      await store.withAnimationFrames((selected, read) async {
        final earlier = await read!(0);
        final earlierLayers = earlier.snapshotForDisk().layers;
        final selectedLayers = selected.snapshotForDisk().layers;
        for (var i = 0; i < 2; i++) {
          expect(
            earlierLayers[i].tiles.values.single,
            same(selectedLayers[i].tiles.values.single),
          );
        }
        earlier.selectLayer(0);
        mark(earlier, 32, 32, 0xff0000ee);
        expect(earlier.layerPixel(0, 32, 32), 0xff0000ee);
        expect(selected.layerPixel(0, 32, 32), 0xffee0000);
        expect((await read(0)).layerPixel(0, 32, 32), 0xffee0000);
      });
    },
  );

  test(
    'a damaged dormant cel restarts the whole export from the backup',
    () async {
      final doc = Sketch(width: 128, height: 128);
      mark(doc, 32, 32, 0xffff0000);
      doc.addFrame();
      mark(doc, 32, 32, 0xff00ff00);
      final store = SketchStore(file);
      await store.save(doc);
      doc.selectFrame(0);
      mark(doc, 32, 32, 0xff0000ee);
      doc.selectFrame(1);
      mark(doc, 32, 32, 0xff880011);
      await store.save(doc);
      final cels = manifest()['layers'][0]['cels'] as Map;
      final name = (cels.values.single as Map).values.single;
      await File('${file.path}.tiles/$name').delete();
      final result = await store.withAnimationFrames(
        (selected, read) async => [
          selected.read(32, 32),
          (await read!(0)).read(32, 32),
        ],
      );
      expect(result, [0xff00ff00, 0xffff0000]);
    },
  );
  test('gallery artwork loads only the saved frame and shared paint', () async {
    final doc = Sketch(width: 128, height: 128);
    mark(doc, 20, 20, 0xffff2200);
    doc.addFrame();
    mark(doc, 20, 20, 0xff2244cc);
    doc.addFrame();
    mark(doc, 20, 20, 0xff22bb44);
    doc.addLayer();
    doc.setTimelineBackground(1, true);
    mark(doc, 64, 64, 0xff552277);
    doc.selectFrame(1);
    await SketchStore(file).save(doc);

    final preview = Sketch();
    await SketchStore(file).readArtwork(preview);
    expect(preview.selectedFrame, 1);
    expect(preview.frameCount, 3);
    expect(preview.allocatedTileCount, 2);
    expect(preview.snapshotForDisk().layers.first.cels, isEmpty);
    expect(preview.compositePixel(20, 20), 0xff2244cc);
    expect(preview.compositePixel(64, 64), 0xff552277);

    final reopened = Sketch();
    await SketchStore(file).open(reopened);
    expect(reopened.snapshotForDisk().layers.first.cels.length, 2);
    reopened.selectFrame(0);
    expect(reopened.compositePixel(20, 20), 0xffff2200);
  });

  test(
    'commits only changed tile files and preserves read snapshots during concurrent edits',
    () async {
      final doc = Sketch();
      final db = SketchStore(file);
      expect(await db.open(doc), isFalse);
      mark(doc, 30, 30, 0xffa02020);
      mark(doc, 300, 30, 0xffa02020);
      final first = db.save(doc);
      mark(doc, 30, 30, 0xff4070b0);
      await first;
      final loaded = Sketch();
      await SketchStore(file).open(loaded);
      expect(loaded.read(30, 30), 0xffa02020);
      final initial = tileNames();
      await db.save(doc);
      expect(tileNames()['0'], isNot(initial['0']));
      expect(tileNames()['2'], initial['2']);
      final strokeNames = tileNames();
      doc.addLayer();
      await db.save(doc);
      expect(tileNames(), strokeNames);
      final reopened = Sketch();
      await SketchStore(file).open(reopened);
      expect(reopened.encode(), doc.encode());
    },
  );

  test(
    'save ignores an in-progress gesture and partial abandoned transactions',
    () async {
      final doc = Sketch(), db = SketchStore(file);
      mark(doc, 12, 12, 0xff334455);
      await db.save(doc);
      doc.color = 0xff993333;
      doc.start(const Offset(12, 12), 1, 0, 0);
      final beforeCancel = db.save(doc);
      doc.cancel();
      await beforeCancel;
      File('${file.path}.tmp').writeAsStringSync('interrupted manifest');
      final unused = File('${file.path}.tiles/000011112222333344445555-1.z')
        ..writeAsStringSync('orphan');
      final reopened = Sketch(), next = SketchStore(file);
      await next.open(reopened);
      expect(reopened.read(12, 12), 0xff334455);
      await next.save(reopened);
      expect(unused.existsSync(), isFalse);
    },
  );

  test(
    'a malformed backup cannot prevent opening and saving the valid current drawing',
    () async {
      final doc = Sketch(), store = SketchStore(file);
      mark(doc, 12, 12, 0xff334455);
      await store.save(doc);
      final good = file.readAsStringSync();
      final backup = File('${file.path}.previous');
      for (final invalid in [
        false,
        [null],
        [
          {'tiles': []},
        ],
        [
          {'tiles': {}, 'cels': []},
        ],
        [
          {
            'tiles': {},
            'cels': {'a': false},
          },
        ],
        [
          {'tiles': {}, 'photoMaskFiles': 5},
        ],
      ]) {
        final damaged = jsonDecode(good) as Map;
        damaged['layers'] = invalid;
        backup.writeAsStringSync(jsonEncode(damaged));
        final current = Sketch(), reader = SketchStore(file);
        expect(await reader.open(current), isTrue);
        expect(current.read(12, 12), 0xff334455);
        expect(file.readAsStringSync(), good);
        await reader.save(current);
        expect(backup.readAsStringSync(), good);
        // Use the same committed revision for the next malformed backup fixture.
        file.writeAsStringSync(good);
      }
    },
  );

  test(
    'repairs a damaged latest generation using previous committed tiles',
    () async {
      final doc = Sketch(), db = SketchStore(file);
      mark(doc, 12, 12, 0xff334455);
      await db.save(doc);
      mark(doc, 12, 12, 0xff886633);
      await db.save(doc);
      File(
        '${file.path}.tiles/${tileNames()['0']}',
      ).writeAsStringSync('damaged tile');
      final repaired = Sketch(), repair = SketchStore(file);
      expect(await repair.open(repaired), isTrue);
      expect(repaired.read(12, 12), 0xff334455);
      mark(repaired, 300, 30, 0xff221144);
      await repair.save(repaired);
      final reopened = Sketch();
      await SketchStore(file).open(reopened);
      expect(reopened.encode(), repaired.encode());
    },
  );

  test(
    'old zlib assets migrate after a successful commit and stale saves are rejected',
    () async {
      for (final version in [1, 2]) {
        final legacy = version == 1
            ? Uint8List(8 + 48 * Sketch.tilePixels * 4)
            : Uint8List(24 + 8 + 4 + Sketch.tilePixels * 4);
        legacy.setAll(0, [84, 83, 76, 65, 66, version, 0, 0]);
        final bytes = ByteData.sublistView(legacy);
        if (version == 2) {
          for (final (offset, value) in [
            (8, 768),
            (12, 1024),
            (16, 1),
            (20, 0),
            (24, 1),
            (28, 1),
            (32, 0),
          ]) {
            bytes.setUint32(offset, value, Endian.little);
          }
        }
        bytes.setUint32(version == 1 ? 8 : 36, 0xff334455, Endian.little);
        final path = File('${file.path}-$version')
          ..writeAsBytesSync(zlib.encode(legacy));
        final doc = Sketch(), db = SketchStore(path);
        expect(await db.open(doc), isTrue);
        expect(doc.read(0, 0), 0xff334455);
        final stale = SketchStore(path);
        await stale.open(Sketch());
        await db.save(doc);
        final reopened = Sketch();
        await SketchStore(path).open(reopened);
        expect(reopened.read(0, 0), 0xff334455);
        await expectLater(stale.save(Sketch()), throwsStateError);
      }
    },
  );
}
