import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/paint_coverage.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

import 'graphite_overlap_test.dart' show graphite, equip, raster, line, scene;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final clear in [true, false]) {
    test('flat graphite passes survive project exchange, clear=$clear', () async {
      final dir = Directory.systemTemp.createTempSync('coverage');
      addTearDown(() => dir.deleteSync(recursive: true));
      final doc = scene(32, clear: clear);
      line(doc);
      final first = raster(doc);
      expect(doc.snapshotForDisk().layers.single.paint.isEmpty, clear);
      final encoded = Sketch()..load(doc.encode());
      equip(encoded, graphite(), 32);
      expect(line(encoded), isFalse);
      expect(raster(encoded), first);
      final pkg = File('${dir.path}/painting.tipstroke');
      await pkg.writeAsBytes(
        await compute(encodeNativePackage, (
          name: 'Paper',
          drawing: doc.snapshotForDisk(),
        )),
      );
      final imported = (await openNativePackage(pkg)).single.sketch;
      equip(imported, graphite(), 32);
      final after = raster(imported);
      final changed = line(imported);
      final again = raster(imported);
      int shifted = 0, painted = 0;
      for (var i = 0; i < again.length; i++) {
        if (after[i] != first[i]) shifted++;
        if (again[i] != after[i]) painted++;
      }
      expect(
        shifted,
        0,
        reason:
            'Colour changes on import. Repainting altered $painted more pixels',
      );
      expect(painted, 0);
      expect(changed, isFalse);
    });
  }
  test(
    'mixed coverage follows inactive cels, snapshot isolation and resave',
    () async {
      final dir = Directory.systemTemp.createTempSync('coverage');
      addTearDown(() => dir.deleteSync(recursive: true));
      final store = SketchStore(File('${dir.path}/painting'));
      final doc = scene(32);
      line(doc);
      final first = raster(doc);
      doc.addFrame();
      final pending = store.save(doc);
      line(doc, cross: true);
      await pending;
      final copy = Sketch();
      await store.open(copy);
      equip(copy, graphite(), 32);
      expect(line(copy, cross: true), isTrue);
      await store.save(copy);
      final restored = Sketch();
      await store.open(restored);
      await restored.prepareFrame(0, () => true);
      restored.selectFrame(0);
      equip(restored, graphite(), 32);
      expect(line(restored), isFalse);
      expect(raster(restored), first);
      await store.save(restored);
      final reloaded = Sketch();
      await store.open(reloaded);
      equip(reloaded, graphite(), 32);
      expect(line(reloaded), isFalse);
      expect(raster(reloaded), first);
    },
  );
  test(
    'unchanged coverage is reused and the backup keeps its own coverage',
    () async {
      final dir = Directory.systemTemp.createTempSync('coverage');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/painting');
      final store = SketchStore(file);
      Future<Set<String>> coats() async => SketchStore.manifestReferences(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      ).where((name) => name.endsWith('.coat')).toSet();
      final doc = scene(32);
      line(doc);
      final first = raster(doc);
      await store.save(doc);
      final original = await coats();
      expect(original, isNotEmpty);
      await store.save(doc);
      expect(await coats(), original);
      line(doc, cross: true);
      await store.save(doc);
      final changed = (await coats()).difference(original);
      expect(changed, isNotEmpty);
      await File('${file.path}.tiles/${changed.first}').writeAsBytes([0]);
      final restored = Sketch();
      final recover = SketchStore(file);
      expect(await recover.open(restored), isTrue);
      expect(recover.recoveredBackup, isTrue);
      equip(restored, graphite(), 32);
      expect(line(restored), isFalse);
      expect(raster(restored), first);
    },
  );

  test('invalid, oversized or duplicate coverage blocks are rejected', () {
    const blockSize = 1 + PaintCoverage.area * 8;
    const blocks = PaintCoverage.columns * PaintCoverage.columns;
    for (final list in [
      [0],
      zlib.encode([0]),
      zlib.encode(Uint8List(blockSize)..[0] = blocks),
      zlib.encode(Uint8List(blockSize * 2)),
      zlib.encode(Uint8List(blockSize * (blocks + 1))),
    ]) {
      expect(
        () => PaintCoverage.read(Uint8List.fromList(list)),
        throwsFormatException,
      );
    }
  });
}
