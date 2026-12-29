import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/procreate_archive.dart';
import 'package:ink_lab/procreate_audit.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/procreate_charge.dart';

import 'studio_texture_test.dart' show pixels;
import 'wet_paint_test.dart' show stroke, stripe;

// Synthetic binary plist. Dry max-transfer glaze with a nonzero archived load.
Uint8List fixture() => ZipEncoder().encodeBytes(
  Archive()..addFile(
    ArchiveFile.bytes(
      'Brush.archive',
      base64Decode(
        'YnBsaXN0MDDUAQIDBAUGHB9ZJGFyY2hpdmVyWCRvYmplY3RzVCR0b3BYJHZlcnNpb25fEA9OU0tleWVkQXJjaGl2ZXKiBwhVJG51bGzbCQoLDA0ODxAREhMUFRQUFhcYGRoaG18QD2R5bmFtaWNzRmFsbG9mZlxkeW5hbWljc0xvYWRbZHluYW1pY3NNaXhfEBNkeW5hbWljc1ByZXNzdXJlTWl4XxAXZHluYW1pY3NQcmVzc3VyZU9wYWNpdHlfEBdkeW5hbWljc1dldEFjY3VtdWxhdGlvblRuYW1lW3Bsb3RTcGFjaW5nXxAUcmVuZGVyaW5nTWF4VHJhbnNmZXJfEBpyZW5kZXJpbmdNb2R1bGF0ZWRUcmFuc2Zlcl8QGHJlbmRlcmluZ1JlY3Vyc2l2ZU1peGluZyMAAAAAAAAAACM/5Cj1wo9cKSM/2ZmZmZmZmiM/5mZmZmZmZltUZXN0IHN0cm9rZSM/qZmZmZmZmgkI0R0eVHJvb3SAARIAAYagAAgAEQAbACQAKQAyAEQARwBNAGQAdgCDAI8ApQC/ANkA3gDqAQEBHgE5AUIBSwFUAV0BaQFyAXMBdAF3AXwBfgAAAAAAAAIBAAAAAAAAACAAAAAAAAAAAAAAAAAAAAGD',
      ),
    ),
  ),
);

LibraryBrush legacy(LibraryBrush b, String id) {
  final package = b.package();
  package['id'] = id;
  package['stamp']['charge'] = .63;
  package['importDiagnostics'] = Map.of(package['importDiagnostics'])
    ..remove('loadMapping');
  return LibraryBrush.fromPackage(package);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'dry glaze has no distance decay at different spacing, pressure and speed',
    () async {
      final input = fixture();
      final part = readProcreateArchive(input).single;
      expect(
        auditBrush(part, secondary: false)['dynamicsLoad']!.status,
        'inactive',
      );
      for (final key in [
        'dynamicsMix',
        'dynamicsWetnessJitter',
        'dynamicsPressureMix',
        'dynamicsMixSoftening',
        'dynamicsFalloff',
      ]) {
        expect(steadyGlaze({...part.settings, key: .3}), false);
      }
      expect(
        steadyGlaze({...part.settings, 'renderingRecursiveMixing': true}),
        false,
      );
      final b = (await convertProcreate(
        'Arbitrary.brush',
        input,
      )).pack.brushes.single;
      expect(b.transfer, 'Uniform glaze');
      expect(b.dynamics!.value('charge'), 0);
      for (final spacing in [.02, .1, .25]) {
        b.spacing = spacing;
        for (final pressure in [.5, 1.0]) {
          for (final speed in [20.0, 1800.0]) {
            final s = stroke(
              b,
              doc: stripe(blue: 0),
              pressure: pressure,
              speed: speed,
            );
            final initial = s.read(40, 48) >>> 24;
            expect(initial, greaterThan(0));
            expect(s.read(380, 48) >>> 24, initial);
            expect(
              pixels(
                stroke(
                  b,
                  doc: stripe(blue: 0),
                  pressure: pressure,
                  speed: speed,
                ),
              ),
              pixels(s),
            );
          }
        }
      }
      final s = stroke(b);
      final before = pixels(s);
      expect(
        pixels(stroke(decodeBrushFile(encodeBrushFile([b])).brushes.single)),
        before,
      );
      final edit = s.editLastStroke()!;
      expect(await edit.preview(), true);
      expect(pixels(s), before);
      edit.cancel();
      s.undo();
      expect(pixels(s), pixels(stripe()));
      s.redo();
      expect(pixels(s), before);
    },
  );
  test('upgrade only changes untouched imported dry charge and preserves historic snapshots', () async {
    final dir = Directory.systemTemp.createTempSync('dry-glaze');
    addTearDown(() => dir.deleteSync(recursive: true));
    final shelf = await BrushPreferences.load(dir);
    final b = (await convertProcreate(
      'Arbitrary.brush',
      fixture(),
    )).pack.brushes.single;
    final dry = legacy(b, 'user-0')..size = 71;
    final edited = legacy(b, 'user-1')..dynamics!.values['charge'] = .21;
    final wet = legacy(b, 'user-2')..dynamics!.wetPaint = true;
    final native = legacy(b, 'user-3')..source.remove('importDiagnostics');
    final explicit = LibraryBrush.fromPackage(b.package())
      ..dynamics!.values['charge'] = .41;
    final old = stroke(dry);
    final oldPixels = pixels(old);
    expect(old.read(380, 48) >>> 24, lessThan(old.read(40, 48) >>> 24));
    shelf.installCollection((
      group: 'Unrelated',
      brushes: [dry, edited, wet, native, explicit],
    ));
    await shelf.save();
    final reopened = await BrushPreferences.load(dir);
    LibraryBrush get(String id) =>
        reopened.brushes.singleWhere((e) => e.id == id);
    final migrated = get(dry.id);
    expect(migrated.size, 71);
    expect(migrated.dynamics!.value('charge'), 0);
    expect(pixels(stroke(migrated)), pixels(stroke(b)));
    migrated.reset();
    expect(migrated.dynamics!.value('charge'), 0);
    expect(get(edited.id).dynamics!.value('charge'), .21);
    expect(get(wet.id).dynamics!.value('charge'), .63);
    expect(get(native.id).dynamics!.value('charge'), .63);
    expect(get(explicit.id).dynamics!.value('charge'), .41);
    final edit = old.editLastStroke()!;
    expect(await edit.preview(), true);
    expect(pixels(old), oldPixels);
    edit.cancel();
    expect(
      pixels(stroke(decodeBrushFile(encodeBrushFile([dry])).brushes.single)),
      oldPixels,
    );
    migrated.dynamics!.values['charge'] = .35;
    await reopened.save();
    final again = await BrushPreferences.load(dir);
    expect(
      again.brushes
          .singleWhere((e) => e.id == dry.id)
          .dynamics!
          .value('charge'),
      .35,
    );
  });
}
