import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/procreate_archive.dart';
import 'package:ink_lab/procreate_audit.dart';
import 'package:ink_lab/procreate_import.dart';

import 'shape_import_test.dart' show arbitraryPair;

void increment(Map<String, int> m, String k) =>
    m.update(k, (n) => n + 1, ifAbsent: () => 1);

class _Field {
  final kinds = <String, int>{},
      counts = <String, int>{},
      effects = <String, String>{};
  int primary = 0, secondary = 0, nonzero = 0;
  num? low, high;
  late String family, fallback;
  void observe(FieldRule r, Object? value, bool mask) {
    family = r.family;
    fallback = r.fallback;
    effects[r.status] = r.effect;
    increment(counts, r.status);
    mask ? secondary++ : primary++;
    increment(kinds, switch (value) {
      null => 'null',
      bool() => 'bool',
      int() => 'int',
      double() => 'real',
      String() => 'string',
      List() => 'list',
      Map() => 'map',
      _ => 'other',
    });
    if (value is num && value.isFinite) {
      low = math.min(low ?? value, value);
      high = math.max(high ?? value, value);
      if (value != 0) nonzero++;
    } else if (value == true) {
      nonzero++;
    }
  }

  Map<String, Object?> toJson() => {
    'primary': primary,
    'secondary': secondary,
    'types': kinds,
    'min': low,
    'max': high,
    'nonzeroOrTrue': nonzero,
    'family': family,
    'fallback': fallback,
    'counts': counts,
    'effects': effects,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'new keys survive as bounded diagnostics without retaining values',
    () async {
      final data = arbitraryPair();
      final result = await convertProcreate('x.brush', data);
      final b = decodeBrushFile(encodeBrushFile(result.pack.brushes))
          .brushes
          .single;
      for (final tip in [b, b.secondary!]) {
        final d = tip.source['importDiagnostics'];
        expect(d['fieldCounts']['unknown'], 3);
        expect(
          d['unknownKeys'],
          unorderedEquals(['futureKey', 'futureZero', 'futureObject']),
        );
        expect(jsonEncode(d), isNot(contains('nested')));
      }
    },
  );
  test(
    'report unhandled values and inactive secondary channels separately',
    () {
      final r = readProcreateArchive(arbitraryPair()).single;
      r.settings.addAll({
        'extendedBlend2': 73,
        'blendMode': 3,
        'shapeAngle': 'bad',
        'dynamicsPressureHue': .6,
        'textureApplication': 1,
        'shapeAzimuth': true,
      });
      final a = auditBrush(r, secondary: false);
      expect(a['extendedBlend2']!.status, 'unsupported');
      expect(a['blendMode']!.status, 'inactive');
      expect(a['shapeAngle']!.status, 'unverified');
      expect(a['textureMovement']!.status, 'inactive');
      expect(a['shapeAzimuth']!.status, 'unsupported');
      expect(a['dynamicsPressureHue']!.status, 'estimate');
      expect(
        auditBrush(r, secondary: true)['dynamicsPressureHue']!.status,
        'inactive',
      );
    },
  );
  final env = Platform.environment;
  final input = env['TIPSTROKE_AUDIT_INPUT'];
  if (input == null) return;
  test('report a private archive through the production decoder and importer', () async {
    final source = env['TIPSTROKE_AUDIT_SOURCES'];
    final library = source == null ? null : File(source);
    final out = File(env['TIPSTROKE_AUDIT_OUTPUT']!);
    final file = File(input);
    expect(file.lengthSync(), lessThanOrEqualTo(maxBrushFileBytes));
    final bytes = file.readAsBytesSync();
    final records = readProcreateArchive(bytes, sourceFile: library);
    final imported = await convertProcreate(
      file.uri.pathSegments.last,
      bytes,
      sourceFile: library,
    );
    expect(records.length, imported.pack.brushes.length);
    final rows = <String, _Field>{};
    final summary = <String, int>{};
    final parts = <Map<String, Object?>>[];
    for (final (i, r) in records.indexed) {
      final b = imported.pack.brushes[i];
      for (final part in r.parts) {
        final secondary = part != r;
        final tip = secondary ? b.secondary! : b;
        final audit = auditBrush(part, secondary: secondary);
        final counts = <String, int>{};
        for (final e in audit.entries) {
          final v = part.settings[e.key];
          (rows[e.key] ??= _Field()).observe(e.value, v, secondary);
          increment(counts, e.value.status);
          increment(summary, e.value.status);
        }
        expect(tip.source['importDiagnostics']['fieldCounts'], counts);
        parts.add({
          'index': i,
          'secondary': secondary,
          'shape': tip.source['shapeOrigin'],
          'grain': tip.source['grainOrigin'],
          'transfer': tip.transfer,
          'counts': counts,
          'status': {for (final e in audit.entries) e.key: e.value.status},
        });
      }
    }
    final data = jsonEncode({
      'tips': records.length,
      'parts': parts,
      'summary': summary,
      'fields': rows,
    });
    await out.create(exclusive: true);
    await out.writeAsString(data, flush: true);
    print(
      '${records.length} tips, ${parts.length} components, ${rows.length} fields, $summary',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
