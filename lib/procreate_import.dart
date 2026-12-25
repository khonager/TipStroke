import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;

import 'brush_catalog.dart';
import 'brush_exchange.dart';
import 'brush_source.dart';
import 'procreate_archive.dart';
import 'stamp_dynamics.dart';

typedef BrushConversion = ({BrushPack pack, String report});

String _label(Object? value, int limit) {
  if (value is! String) return '';
  final clean = value.replaceAll(RegExp(r'[\x00-\x1f]'), ' ').trim();
  if (clean.length <= limit) return clean;
  return clean
      .substring(0, limit)
      .replaceFirst(RegExp(r'[\ud800-\udbff]$'), '')
      .trim();
}

// Fit monotone pressure points to Studio's editable power curve.
double _exponent(Object? curve) {
  if (curve is! List) return 1;
  double xy = 0, xx = 0;
  for (final point in curve) {
    Object? x, y;
    if (point is Map) {
      x = point['x'];
      y = point['y'];
    } else if (point is String &&
        point.length < 100 &&
        point.startsWith('{') &&
        point.endsWith('}')) {
      final pair = point.substring(1, point.length - 1).split(',');
      if (pair.length != 2) continue;
      x = double.tryParse(pair.first);
      y = double.tryParse(pair.last);
    }
    if (x is num && y is num && x > 0 && x < 1 && y > 0 && y <= 1) {
      xy += math.log(x) * math.log(y);
      xx += math.pow(math.log(x), 2);
    }
  }
  return xx == 0 ? 1 : (xy / xx).clamp(.25, 2);
}

LibraryBrush _convert(BrushRecord record, String id, String fallback) {
  final fields = record.settings;
  final used = <String>{
    'name',
    'author',
    r'$class',
    'bundledShapePath',
    'bundledGrainPath',
    'dynamicsPressureOverall',
    'dynamicsPressureSizeCurve',
    'dynamicsPressureOpacityCurve',
    'dynamicsPressureTransferModulationCurve',
  };
  double number(String key, [double fallback = 0]) {
    used.add(key);
    final value = fields[key];
    return value is num && value.isFinite ? value.toDouble() : fallback;
  }

  double unit(String key, [double fallback = 0]) =>
      number(key, fallback).clamp(0, 1);
  final name = _label(fields['name'], 60);
  final exponent = _exponent(fields['dynamicsPressureOverall']);
  final transfer = unit('dynamicsPressureOpacityTransfer');
  final flow = unit('dynamicsPressureOpacity');
  final pressure = 1 - (1 - transfer) * (1 - flow);
  final widthCurve = _exponent(fields['dynamicsPressureSizeCurve']);
  final transferCurve = _exponent(
    fields['dynamicsPressureTransferModulationCurve'],
  );
  final flowCurve = _exponent(fields['dynamicsPressureOpacityCurve']);
  final opacityCurve = transfer + flow == 0
      ? 1.0
      : (transfer * transferCurve + flow * flowCurve) / (transfer + flow);
  final application = number('textureApplication', 1);
  final movement = unit('textureMovement');
  final dynamics = StampDynamics({
    'rotationJitter': unit('shapeScatter') * 180,
    'scatter': math.max(unit('plotJitter'), unit('plotJitterLongitudinal')),
    'sizeJitter': unit('dynamicsJitterSize'),
    'opacityJitter': unit('dynamicsJitterOpacity'),
    'count': (unit('shapeCount', 1 / 16) * 16).round().clamp(1, 8),
    'followDirection': number('shapeRotation') >= .99,
  });
  final package = <String, dynamic>{
    'format': 'tipstroke-brush',
    'schemaVersion': 4,
    'version': 2,
    'engine': 'INK',
    'id': id,
    'name': name.isEmpty ? fallback : name,
    'author': _label(fields['author'], 80),
    'size': 32,
    'opacity': unit('maxOpacity', 1).clamp(.05, 1),
    'hardness': 1,
    'spacing': number('plotSpacing', .1).clamp(.001, 2),
    'stabilization': math.max(
      unit('plotSmoothing'),
      unit('plotMovingAverageStabilization'),
    ),
    'pressureSizeStart': (1 - unit('dynamicsPressureSize')).clamp(.01, 1),
    'pressureOpacityStart': (1 - pressure).clamp(.01, 1),
    'pressureSizeEnd': 1,
    'pressureOpacityEnd': 1,
    'pressureSizeExponent': (exponent * widthCurve).clamp(.25, 2),
    'pressureOpacityExponent': (exponent * opacityCurve).clamp(.25, 2),
    'speedTaper': (-number('dynamicsSpeedSize')).clamp(0, 1),
    'pointSize': 1,
    'tiltSensitivity': 1,
    'shadeSize': 0,
    'shadeOpacity': 1,
    'grain': 0,
    'shadeStart': .5,
    'shadeTransition': .4,
    'stamp': <String, dynamic>{
      ...dynamics.package,
      'shape': 'ROUND',
      'grain': 'NONE',
      'aspectRatio': unit('shapeRoundness', 1).clamp(.1, 1),
      'rotationDegrees':
          (number('shapeAngle') % (2 * math.pi) * 180 / math.pi + 180) % 360 -
          180,
      'flow': unit('dynamicsGlazedFlow', 1).clamp(.01, 1),
      'tiltSize': unit('dynamicsTiltSize'),
      'grainDepth': unit('grainDepth', 1),
      'grainScale': (64 * math.sqrt(number('textureScale', 1).clamp(0, 16)))
          .clamp(2, 512),
      'grainPlacement': application == 1
          ? 'CANVAS'
          : movement == 0
          ? 'STAMP'
          : 'PATH',
    },
  };
  if (!fields.containsKey('plotSpacing') &&
      record.shape == null &&
      record.grain == null &&
      !fields.containsKey('bundledShapePath'))
    throw const FormatException('Unrecognized Procreate brush settings.');
  String missingName(String key) {
    final source = _label(fields[key], 100).split('/').last;
    return source.isEmpty ? '' : ' ($source)';
  }

  final ignored = fields.keys.whereType<String>().where(
    (key) => !used.contains(key) && fields[key] != null,
  );
  package['description'] = _label(
    [
      'Approximate Procreate conversion. Normal blending. Keep the original file.',
      if (record.dual) 'Combined brush. Only the primary tip was imported.',
      if (number('blendMode') != 0) 'Custom blend mode omitted.',
      if (number('dynamicsPressureSize') < 0 ||
          number('dynamicsPressureOpacity') < 0)
        'Inverse pressure omitted.',
      if (record.shape == null)
        'No embedded shape${missingName("bundledShapePath")}. Using round.',
      if (record.grain == null)
        'No embedded grain${missingName("bundledGrainPath")}.',
      if (ignored.isNotEmpty)
        'Unmapped fields include ${ignored.take(18).join(', ')}.',
    ].join(' '),
    1000,
  );
  return LibraryBrush.fromPackage(package);
}

Future<BrushConversion> convertProcreate(
  String filename,
  Uint8List bytes,
) async {
  final (records, digest) = await compute(
    (Uint8List data) =>
        (readProcreateArchive(data), sha256.convert(data).toString()),
    bytes,
  );
  final base = _label(
    filename.replaceFirst(
      RegExp(r'\.(brush(set)?|zip)$', caseSensitive: false),
      '',
    ),
    52,
  );
  final title = base.isEmpty ? 'Procreate' : base;
  final tips = <LibraryBrush>[];
  int shapes = 0, grains = 0;
  for (final record in records) {
    final index = tips.length + 1;
    final brush = _convert(
      record,
      'procreate-$digest-$index',
      records.length == 1 ? title : '$title $index',
    );
    try {
      if (record.shape case final shape?) {
        setBrushSource(
          brush,
          await decodeBrushSource(shape, whiteOnBlack: true),
          grain: false,
        );
        shapes++;
      }
      if (record.grain case final grain?) {
        setBrushSource(
          brush,
          await decodeBrushSource(grain, whiteOnBlack: true),
          grain: true,
        );
        grains++;
      }
    } catch (_) {
      throw FormatException(
        'Could not read the PNG sources for ${brush.name}.',
      );
    }
    // Make the imported masks part of Reset, too.
    tips.add(LibraryBrush.fromPackage(brush.package()));
  }
  final dual = records.where((record) => record.dual).length;
  final missing = [
    if (dual > 0) 'Only the primary tip is used for $dual combined brushes.',
    if (shapes < tips.length) 'Missing shapes use a round stamp.',
    if (grains < tips.length) 'Missing grains are omitted.',
  ].join(' ');
  return (
    pack: (
      brushes: tips,
      group: tips.length > 1 || !filename.toLowerCase().endsWith('.brush')
          ? title
          : null,
    ),
    report:
        '${tips.length == 1 ? tips.single.name : "$title · ${tips.length} editable tips"}\n'
        'Embedded shapes $shapes/${tips.length} · Grains $grains/${tips.length}\n\n'
        '${missing.isEmpty ? "" : "$missing "}'
        'Pressure, movement and texture scale are approximate. All tips use Normal blending. Wet mixing and dual tips are unsupported.\n\n'
        'Keep the original file. See each tip’s description for unmapped settings.',
  );
}
