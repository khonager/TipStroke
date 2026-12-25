import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_source.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/stamp_dynamics.dart';

import 'image_stamp_test.dart' show texturedTip;
import 'mask_path_test.dart' show roundStamp, line;
import 'procreate_import_test.dart' show fixture;
import 'studio_texture_test.dart' show pixels, paint;

// Synthetic binary plist, no vendor source data. Both components deliberately
// share settings so changes in component handling are observable.
Uint8List arbitraryPair() {
  final data = base64Decode(
    'YnBsaXN0MDDUAQIDBAUGIiVZJGFyY2hpdmVyWCRvYmplY3RzVCR0b3BYJHZlcnNpb25fEA9OU0tleWVkQXJjaGl2ZXKiBwhVJG51bGzeCQoLDA0ODxAREhMUFRYXGBscHR4fGhoaIBshIVlmdXR1cmVLZXlcZnV0dXJlT2JqZWN0WmZ1dHVyZVplcm9UbmFtZVtwbG90U3BhY2luZ1pzaGFwZUNvdW50XxAQc2hhcGVDb3VudEppdHRlcl8QEHNoYXBlRmxpcFhKaXR0ZXJfEBBzaGFwZUZsaXBZSml0dGVyXnNoYXBlUmFuZG9taXNlXXNoYXBlUm90YXRpb25fEBJ0ZXh0dXJlQXBwbGljYXRpb25fEA90ZXh0dXJlTW92ZW1lbnRbdGV4dHVyZVpvb20QZNEZGlZuZXN0ZWQJEABZVW5yZWxhdGVkIz/WZmZmZmZmIz/QAAAAAAAAIz/gAAAAAAAAI7/gAAAAAAAAIz/wAAAAAAAA0SMkVHJvb3SAARIAAYagAAgAEQAbACQAKQAyAEQARwBNAGoAdACBAIwAkQCdAKgAuwDOAOEA8AD+ARMBJQExATMBNgE9AT4BQAFKAVMBXAFlAW4BdwF6AX8BgQAAAAAAAAIBAAAAAAAAACYAAAAAAAAAAAAAAAAAAAGG',
  );
  final images = ZipDecoder().decodeBytes(fixture());
  final archive = Archive();
  for (final prefix in ['', 'Sub04/']) {
    archive.addFile(ArchiveFile.bytes('${prefix}Brush.archive', data));
    for (final f in images.files.where((e) => e.name.endsWith('.png'))) {
      archive.addFile(ArchiveFile.bytes('$prefix${f.name}', f.content));
    }
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('signed rotation unwraps, random angle stays fixed, count jitter stays bounded', () {
    final m = StampDynamics({
      'pathRotation': -.5,
      'followDirection': true,
      'count': 6,
      'countJitter': .5,
      'flipX': true,
      'flipY': true,
    });
    expect(m.unwrap(-3.1, 3.1), closeTo(3.183185, 1e-5));
    double angle(int i, int seed) =>
        m.dab(i, 30, 0, 1, 0, strokeSeed: seed).angle;
    expect(angle(0, 1), -.5);
    m.randomStart = true;
    expect(angle(1, 1), angle(0, 1));
    expect(angle(0, 2), isNot(angle(0, 1)));
    expect({for (int i = 0; i < 80; i++) m.impressions(i, 29)}, {3, 4, 5, 6});
    expect({for (int i = 0; i < 80; i++) m.reflection(i, 29)}, {0, 1, 2, 3});
  });
  test(
    'import both components and retain their transforms on exchange',
    () async {
      final b = (await convertProcreate(
        'Nested.brush',
        arbitraryPair(),
      )).pack.brushes.single;
      final c = decodeBrushFile(encodeBrushFile([b])).brushes.single;
      for (final tip in [c, c.secondary!]) {
        final m = tip.dynamics!;
        expect(m.pathRotation, -.5);
        expect(m.countJitter, .5);
        expect(m.value('count'), 4);
        expect(m.vectorGrain && m.flipX && m.flipY && m.randomStart, isTrue);
        expect(tip.shapePixels, isNotNull);
        expect(tip.mask, isNotNull);
      }
      final before = pixels(line(b));
      expect(before.any((p) => p != 0), isTrue);
      expect(before, pixels(line(c)));
      c.secondary!.dynamics!
        ..flipX = false
        ..flipY = false
        ..randomStart = false;
      expect(before, isNot(pixels(line(c))));
      final saved = decodeBrushFile(encodeBrushFile([c])).brushes.single;
      expect(saved.secondary!.dynamics!.flipX, isFalse);
    },
  );
  test(
    'image transforms change real pixels and replay deterministically',
    () async {
      final tip = await texturedTip()
        ..dynamics = StampDynamics({});
      final plain = pixels(line(tip));
      for (final key in ['randomStart', 'flipX', 'flipY']) {
        tip.dynamics = StampDynamics({key: true});
        final s = line(tip);
        final painted = pixels(s);
        expect(painted, isNot(plain), reason: key);
        expect(painted, pixels(line(tip)));
        expect(painted, isNot(pixels(line(tip, seed: 88))));
        s.undo();
        s.redo();
        expect(pixels(s), painted);
      }
    },
  );
  test('full roll locks rows on vertical paths, slip moves them', () async {
    final tip = await roundStamp(26, .2)
      ..grainScale = 6
      ..grainDepth = 1
      ..grainOnCanvas = false;
    setBrushSource(tip, (
      width: 1,
      height: 6,
      coverage: Uint8List.fromList([255, 255, 255, 0, 0, 0]),
    ), grain: true);
    tip.dynamics = StampDynamics({'vectorGrain': true});
    final rolled = pixels(paint(tip, vertical: true));
    expect(rolled.any((p) => p != 0), isTrue);
    tip.grainOnCanvas = true;
    expect(rolled, pixels(paint(tip, vertical: true)));
    tip.grainOnCanvas = false;
    tip.dynamics = StampDynamics({'vectorGrain': true, 'grainSlip': 1});
    expect(rolled, isNot(pixels(paint(tip, vertical: true))));
  });
}
