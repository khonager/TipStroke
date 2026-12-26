import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;

import 'brush_catalog.dart';
import 'brush_exchange.dart';
import 'brush_source.dart';
import 'procreate_archive.dart';
import 'procreate_charge.dart';
import 'procreate_audit.dart';
import 'procedural_sources.dart';
import 'stamp_dynamics.dart';

typedef BrushConversion = ({BrushPack pack, String report, bool canSupply});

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

LibraryBrush _convert(
  BrushRecord record,
  String id,
  String fallback, {
  required bool secondary,
}) {
  final fields = record.settings;
  double number(String key, [double fallback = 0]) {
    final value = fields[key];
    return value is num && value.isFinite ? value.toDouble() : fallback;
  }

  double unit(String key, [double fallback = 0]) =>
      number(key, fallback).clamp(0, 1);
  bool flag(String key) {
    return fields[key] == true || fields[key] == 1;
  }

  final code = number(
    'extendedBlend2',
    number('extendedBlend', number('blendMode')),
  );
  const names = {
    0: 'NORMAL',
    1: 'MULTIPLY',
    2: 'SCREEN',
    3: 'ADD',
    4: 'LIGHTEN',
  };
  final blend = names[code];
  final light = flag('blendGammaCorrect');
  final emitting = blend == 'ADD' || blend == 'SCREEN';
  final combine = number('dualBlendModeExtended', number('dualBlendMode', 1));
  final grainCode = number(
    'grainBlendModeExtended',
    number('grainBlendMode', 1),
  );
  final rendering = switch ((
    flag('renderingRecursiveMixing'),
    flag('renderingMaxTransfer'),
    flag('renderingModulatedTransfer'),
  )) {
    (false, true, false) => 'Light glaze',
    (false, true, true) => 'Uniform glaze',
    (false, false, false) => 'Intense glaze',
    (false, false, true) => 'Heavy glaze',
    (true, false, true) => 'Uniform blending',
    (true, false, false) => 'Intense blending',
    _ => 'Unknown rendering mode',
  };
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
  final modern = number('plotSpacingVersion') == 1;
  final spacing = number('plotSpacing', .1).clamp(0, 2);
  // Community slider fits. These parameters are nonlinear in modern archives.
  double jitter(String key) {
    final value = number(key).clamp(0, 14);
    return (modern ? .606919 * math.pow(value, .4545) : value)
        .clamp(0, 2)
        .toDouble();
  }

  final shapeId = _reference(record, false);
  final grainId = _reference(record, true);
  final family = sourceFamily(shapeId, false);
  final grainFamily = sourceFamily(grainId, true);
  final supplied = record.shape != null;
  // Generated footprints compensate for repeated source-over buildup.
  // Maximum transfer cannot build up. Scaling flow there permanently
  // lowers the stroke ceiling even if the missing source is later supplied.
  final capped = rendering == 'Light glaze' || rendering == 'Uniform glaze';
  final flowScale = supplied || capped
      ? 1.0
      : switch (family) {
          'bristle' || 'blades' => .32,
          'wash' || 'filaments' => .48,
          'nib' when grainFamily == 'fibres' => .23,
          'chalk' => .34,
          _ => 1.0,
        };
  final scale =
      math.sqrt(number('maxSize', 1).clamp(.01, 16)) *
      math.sqrt(unit('paintSize', 1));
  final diameter = fields.containsKey('paintSize')
      ? (scale * (family == 'cloud' ? 113 : 78)).round().clamp(12, 240)
      : 32;
  final pencilEntry = unit('pencilTaperStartLength') > 0;
  final hasRendering =
      fields.containsKey('renderingRecursiveMixing') ||
      fields.containsKey('renderingMaxTransfer') ||
      fields.containsKey('renderingModulatedTransfer');
  final rotation = number('shapeRotation').clamp(-1.0, 1.0);
  final dynamics = StampDynamics({
    'spacingJitter': (number('plotSpacingJitter') / 10).clamp(0, 1),
    'speedSpacing': (number('plotSpacingSpeed') / 10).clamp(-1, 1),
    'speedGrowth': unit('dynamicsSpeedSize'),
    'speedOpacity': number('dynamicsSpeedOpacity').clamp(-1, 1),
    'leanOpacity': number('dynamicsTiltOpacity').clamp(-1, 1),
    'leanGradation': unit('dynamicsTiltGradation'),
    'inverseSize': (-number('dynamicsPressureSize')).clamp(0, 1),
    'inverseOpacity': (-number('dynamicsPressureOpacity')).clamp(0, 1),
    'entryLength':
        4 * unit(pencilEntry ? 'pencilTaperStartLength' : 'taperStartLength'),
    'taperWidth': unit(pencilEntry ? 'pencilTaperSize' : 'taperSize'),
    'taperAlpha': unit(pencilEntry ? 'pencilTaperOpacity' : 'taperOpacity'),
    // Pull alone is also populated on dry presets. Require a water signal.
    'wetPaint':
        !secondary &&
        (unit('dynamicsMix') > 0 || unit('dynamicsWetnessJitter') > 0),
    'wetVariation': unit('dynamicsWetnessJitter'),
    'dilution': unit('dynamicsMix'),
    'charge': !secondary && steadyGlaze(fields) ? 0 : unit('dynamicsLoad'),
    'attack': unit('dynamicsPressureMix'),
    'pull': unit('dynamicsWetAccumulation'),
    'grade': number('dynamicsMixSoftening').clamp(-1, 1),
    'wetEdge': unit('wetEdgesAmount'),
    'burnEdge': unit('burntEdgesAmount'),
    if (application == 0) ...{
      'grainSlip': 1 - movement,
      'grainZoom': 1 - unit('textureZoom', 1),
      'grainTurn': number('textureRotation').clamp(-1, 1),
      if (flag('textureOffsetJitter')) 'grainOffset': 1,
    },
    'grainContrast': number('textureContrast').clamp(-1, 1),
    'grainBrightness': number('textureBrightness').clamp(-1, 1),
    // Only an explicit Texturized mode rules out Moving depth controls.
    // Missing or unknown modes keep the earlier import behavior.
    if (fields['textureApplication'] != 1) ...{
      'grainVariation': unit('grainDepthJitter'),
      'grainFloor': unit('grainDepthMinimum'),
    },
    'rotationJitter': unit('shapeScatter') * 180,
    'lateralJitter': jitter('plotJitter'),
    'linearJitter': jitter('plotJitterLongitudinal'),
    'hueJitter': unit('dynamicsJitterHue'),
    'saturationJitter': unit('dynamicsJitterSaturation'),
    'lightnessJitter': unit('dynamicsJitterLightness'),
    'darknessJitter': unit('dynamicsJitterDarkness'),
    'accentJitter': unit('jitterSecondary'),
    'strokeHue': unit('dynamicsJitterStrokeHue'),
    'strokeSaturation': unit('dynamicsJitterStrokeSaturation'),
    'strokeLightness': unit('dynamicsJitterStrokeLightness'),
    'strokeDarkness': unit('dynamicsJitterStrokeDarkness'),
    'strokeAccent': unit('jitterStrokeSecondary'),
    'pressureHue': number('dynamicsPressureHue').clamp(-1, 1),
    'pressureSaturation': number('dynamicsPressureSaturation').clamp(-1, 1),
    'pressureBrightness': number('dynamicsPressureBrightness').clamp(-1, 1),
    'pressureAccent': number('dynamicsPressureSecondaryColor').clamp(-1, 1),
    'tiltHue': number('dynamicsTiltHue').clamp(-1, 1),
    'tiltSaturation': number('dynamicsTiltSaturation').clamp(-1, 1),
    'tiltBrightness': number('dynamicsTiltBrightness').clamp(-1, 1),
    'tiltAccent': number('dynamicsTiltSecondaryColor').clamp(-1, 1),
    'sizeJitter': unit('dynamicsJitterSize'),
    'opacityJitter': unit('dynamicsJitterOpacity'),
    'count': (unit('shapeCount', 1 / 16) * 16).round().clamp(1, 8),
    'followDirection': rotation != 0,
    if (rotation != 0) 'pathRotation': rotation,
    'randomStart': flag('shapeRandomise'),
    'flipX': flag('shapeFlipXJitter'),
    'flipY': flag('shapeFlipYJitter'),
    'countJitter': unit('shapeCountJitter'),
    'vectorGrain': application == 0,
  });
  final package = <String, dynamic>{
    'format': 'tipstroke-brush',
    'schemaVersion': 4,
    'version': 2,
    'engine': 'INK',
    'id': id,
    'name': name.isEmpty ? fallback : name,
    'author': _label(fields['author'] ?? fields['authorName'], 80),
    'size': diameter,
    if (fields['stamp'] is bool) 'previewMode': flag('stamp') ? 'Stamp' : 'Stroke',
    if (fields['previewSize'] is num) 'previewSize': unit('previewSize'),
    if (record.collection != null) 'importedSet': _label(record.collection, 60),
    if (shapeId.isNotEmpty) 'shapeRef': shapeId,
    if (grainId.isNotEmpty) 'grainRef': grainId,
    'opacity': math
        .min(unit('paintOpacity', 1), unit('maxOpacity', 1))
        .clamp(.05, 1),
    'hardness': 1,
    'spacing': (modern ? .72943 * math.pow(spacing, .4558) : spacing).clamp(
      supplied || family == null ? .001 : .035,
      2,
    ),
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
      if (hasRendering && LibraryBrush.transfers.contains(rendering))
        'transfer': rendering,
      if (grainCode == 34 || maskModes.containsKey(grainCode))
        'grainMode': grainCode == 34 ? 19 : grainCode.toInt(),
      if (record.dual) 'independentMask': true,
      if (record.dual)
        'combineMode': combine == 34
            ? 19
            : maskModes.containsKey(combine)
            ? combine.toInt()
            : 1,
      if (blend != null && blend != 'NORMAL') 'paintBlend': blend,
      if (light && emitting) 'linearEmission': true,
      if (fields['shapeFilter'] == true || fields['shapeFilter'] == 1)
        'smoothShape': true,
      if (fields['textureFilter'] == true || fields['textureFilter'] == 1)
        'smoothGrain': true,
      'shape': 'ROUND',
      'grain': 'NONE',
      'aspectRatio': unit('shapeRoundness', 1).clamp(.1, 1),
      'rotationDegrees':
          (number('shapeAngle') % (2 * math.pi) * 180 / math.pi + 180) % 360 -
          180,
      'flow': (flowScale * unit('dynamicsGlazedFlow', 1)).clamp(.01, 1),
      'tiltSize': unit('dynamicsTiltSize'),
      // Keep a continuous spray film through the darkest parts of a
      // generated moving mist. Never attenuate artist-supplied images.
      'grainDepth':
          unit('grainDepth', 1) *
          (!supplied &&
                  record.grain == null &&
                  family == 'spray' &&
                  grainFamily == 'mist' &&
                  movement > 0
              ? .70
              : 1.0),
      'grainScale': (64 * math.sqrt(number('textureScale', 1).clamp(0, 16)))
          .clamp(2, 512),
      'grainPlacement': grainFamily == 'strands' && record.grain == null
          ? 'PATH'
          : application == 1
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

  final audit = auditBrush(record, secondary: secondary);
  final counts = <String, int>{};
  for (final field in audit.values) {
    counts.update(field.status, (n) => n + 1, ifAbsent: () => 1);
  }
  final gaps = [
    for (final status in ['unknown', 'unverified', 'unsupported'])
      for (final e in audit.entries)
        if (e.value.status == status) e.key,
  ];
  final ignored = gaps.where(
    (key) =>
        (fields[key] == true ||
            fields[key] is num && fields[key] != 0 ||
            fields[key] is String &&
                fields[key] != '' &&
                fields[key] != r'$null') &&
        !key.endsWith('TiltAngle'),
  );
  package['description'] = _label(
    [
      'Approximate Procreate conversion. Keep the original file.',
      if (hasRendering) '$rendering (approximate transfer).',
      if (blend == null)
        'Unknown blend $code replaced with Normal.'
      else if (code != 0)
        'Custom blend: $blend on the active layer.',
      if (light)
        emitting
            ? 'Approximate linear-light emission.'
            : 'Luminance blending omitted.',
      if (grainCode != 34 && !maskModes.containsKey(grainCode))
        'Unknown grain blend $grainCode uses Multiply.',
      if (number('wetEdgesAmount') != 0) 'wetEdgesAmount uses a stamp rim.',
      if (dynamics.wetPaint)
        'Wet paint reservoir with approximate contact pickup.'
      else if (!secondary && flag('renderingRecursiveMixing'))
        'Approximate color pickup at stamp centers.',
      if (number('dynamicsRollSize') != 0 || flag('shapeRoll'))
        'Stylus roll omitted.',
      if (record.dual)
        'Combined brush. Secondary mask on primary tip. ${maskModes.containsKey(combine) || combine == 34 ? '' : 'Unknown combine mode $combine uses Multiply.'}',
      if (unit('pencilTaperEndLength') > 0 || unit('taperEndLength') > 0)
        'End taper omitted.',
      if (record.suppliedShape) 'Shape from supplied image.',
      if (record.suppliedGrain) 'Grain from supplied image.',
      if (record.shape == null)
        'No embedded shape${missingName("bundledShapePath")}.',
      if (record.grain == null && grainId.isNotEmpty && !isBlankGrain(grainId))
        'No embedded grain${missingName("bundledGrainPath")}.',
      if (ignored.isNotEmpty)
        'Unmapped settings include ${ignored.take(18).join(', ')}.',
    ].join(' '),
    1000,
  );
  // Keep the diagnostic bounded and portable. Never retain arbitrary archive
  // objects, source paths, or unknown field values inside the native package.
  package['importDiagnostics'] = <String, dynamic>{
    'loadMapping': 2,
    'componentCount': record.dual ? 2 : 1,
    'fieldCounts': counts,
    'unknownKeys': gaps
        .take(counts['unknown'] ?? 0)
        .take(32)
        .map((k) => _label(k, 64))
        .toList(),
    'unmappedCount': gaps.length,
    'unmappedKeys': gaps.take(64).map((k) => _label(k, 64)).toList(),
    'unsupported': [
      if (number('dynamicsRollSize') != 0 || flag('shapeRoll')) 'stylus roll',
      if (unit('pencilTaperEndLength') > 0 || unit('taperEndLength') > 0)
        'end taper',
      if (blend == null) 'paint blend $code',
      if (grainCode != 34 && !maskModes.containsKey(grainCode))
        'grain blend $grainCode',
      if (record.dual && combine != 34 && !maskModes.containsKey(combine))
        'combine mode $combine',
    ],
  };
  return LibraryBrush.fromPackage(package);
}

String _reference(BrushRecord record, bool grain) {
  final value =
      record.settings[grain ? 'bundledGrainPath' : 'bundledShapePath'];
  if (value is! String || value == r'$null') return '';
  return _label(value.split('/').last, 120);
}

(List<BrushRecord>, String, Map<String, BrushSource>) _prepare(
  (Uint8List, Uint8List?, File?) input,
) {
  final (bytes, library, file) = input;
  final records = readProcreateArchive(
    bytes,
    sourceLibrary: library,
    sourceFile: file,
  );
  final generated = <String, BrushSource>{};
  for (final record in records.expand((r) => r.parts)) {
    for (final grain in [false, true]) {
      if ((grain ? record.grain : record.shape) != null) continue;
      final id = _reference(record, grain);
      final family = sourceFamily(id, grain);
      if (family != null) {
        generated.putIfAbsent(
          '$grain:${id.toLowerCase()}',
          () => proceduralSource(id, family),
        );
      }
    }
  }
  return (records, sha256.convert(bytes).toString(), generated);
}

Future<BrushConversion> convertProcreate(
  String filename,
  Uint8List bytes, {
  Uint8List? sourceLibrary,
  File? sourceFile,
}) async {
  final (records, digest, generated) = await compute(_prepare, (
    bytes,
    sourceLibrary,
    sourceFile,
  ));
  final addedLibrary = sourceLibrary != null || sourceFile != null;
  final base = _label(
    filename.replaceFirst(
      RegExp(r'\.(brush(set)?|zip)$', caseSensitive: false),
      '',
    ),
    52,
  );
  final title = base.isEmpty ? 'Procreate' : base;
  final tips = <LibraryBrush>[];
  final suppliedImages = <Uint8List, BrushSource>{};
  int suppliedCount = 0;
  int shapes = 0, grains = 0, estimatedShapes = 0, estimatedGrains = 0;
  Future<LibraryBrush> build(
    BrushRecord record,
    String id,
    String name, {
    bool secondary = false,
  }) async {
    final brush = _convert(record, id, name, secondary: secondary);
    try {
      for (final grain in [false, true]) {
        final role = grain ? 'grain' : 'shape';
        final embedded = grain ? record.grain : record.shape;
        final supplied = grain ? record.suppliedGrain : record.suppliedShape;
        final BrushSource? source;
        if (embedded == null) {
          source =
              generated['$grain:${_reference(record, grain).toLowerCase()}'];
        } else if (supplied) {
          source = suppliedImages[embedded] ??= await decodeBrushSource(
            embedded,
            whiteOnBlack: true,
            maxSide: 4096,
          );
        } else {
          source = await decodeBrushSource(embedded, whiteOnBlack: true);
        }
        if (source == null) continue;
        final invert =
            record.settings[grain ? 'textureInverted' : 'shapeInverted'];
        final mask = invert == true || invert == 1
            ? invertBrushSource(source)
            : source;
        setBrushSource(brush, mask, grain: grain);
        brush.source['${role}Origin'] = supplied
            ? 'Supplied'
            : embedded != null
            ? 'Embedded'
            : 'Approximation';
        brush.source['${role}Digest'] = sha256
            .convert(mask.coverage)
            .toString();
        if (supplied) {
          suppliedCount++;
        } else if (embedded != null) {
          grain ? grains++ : shapes++;
        } else {
          grain ? estimatedGrains++ : estimatedShapes++;
        }
      }
    } catch (_) {
      throw FormatException(
        'Could not read the image sources for ${brush.name}.',
      );
    }
    // Avoid squaring the sparse coverage of identical shape and grain files.
    if (record.shape != null &&
        record.grain != null &&
        brush.source['shapeDigest'] == brush.source['grainDigest'] &&
        brush.mask!.reduce(math.max) > 0 &&
        brush.mask!.fold<int>(0, (a, b) => a + b) < brush.mask!.length * 32) {
      brush.grainDepth *= .5;
    }
    // Make the imported masks part of Reset, too.
    if (record.secondary case final second?) {
      brush.secondary = await build(
        second,
        '$id-sub',
        _label('$name mask', 60),
        secondary: true,
      );
    }
    return LibraryBrush.fromPackage(brush.package());
  }

  for (final record in records) {
    final index = tips.length + 1;
    tips.add(
      await build(
        record,
        'procreate-$digest-$index',
        records.length == 1 ? title : '$title $index',
      ),
    );
  }
  final dual = records.where((record) => record.dual).length;
  final parts = records.expand((r) => r.parts);
  final absentShapes = parts
      .where(
        (r) =>
            r.shape == null &&
            sourceFamily(_reference(r, false), false) == null,
      )
      .length;
  final absentGrains = parts.where((r) {
    final name = _reference(r, true);
    return r.grain == null &&
        name.isNotEmpty &&
        !isBlankGrain(name) &&
        sourceFamily(name, true) == null;
  }).length;
  final unresolved = <String>{};
  for (final part in parts) {
    for (final grain in [false, true]) {
      if ((grain ? part.grain : part.shape) != null) continue;
      final name = _reference(part, grain);
      if (name.isEmpty || grain && isBlankGrain(name)) continue;
      unresolved.add('${grain ? "Grain" : "Shape"} · $name');
    }
  }
  final canSupply = unresolved.isNotEmpty;
  final missing = [
    if (suppliedCount > 0)
      'Supplied images filled $suppliedCount source ${suppliedCount == 1 ? 'slot' : 'slots'} (${suppliedImages.length} ${suppliedImages.length == 1 ? 'file' : 'files'}).',
    if (dual > 0)
      'Secondary masks modulate the primary tip in $dual combined brushes.',
    if (estimatedShapes + estimatedGrains > 0)
      'TipStroke approximations cover $estimatedShapes shapes and $estimatedGrains ${estimatedGrains == 1 ? 'grain' : 'grains'}.',
    if (absentShapes > 0) 'Missing shapes use a round stamp. ($absentShapes)',
    if (absentGrains > 0) 'Missing grains are omitted. ($absentGrains)',
  ].join(' ');
  final remaining = !addedLibrary || unresolved.isEmpty
      ? ''
      : [
          'Still needed',
          ...unresolved.take(4),
          if (unresolved.length > 4)
            'and ${unresolved.length - 4} more in Tip Studio',
          '',
          '',
        ].join('\n');
  return (
    pack: (
      brushes: tips,
      group: tips.length > 1 || !filename.toLowerCase().endsWith('.brush')
          ? title
          : null,
    ),
    canSupply: canSupply,
    report:
        '${tips.length == 1 ? tips.single.name : "$title · ${tips.length} editable tips"}\n'
        'Embedded shapes $shapes/${parts.length} · Grains $grains/${parts.length}\n\n'
        '${missing.isEmpty ? "" : "$missing "}'
        'Stamp blending, pressure, movement and grain are approximate. Wet paint and edges are estimates. No stylus roll or end taper.\n\n'
        '${remaining}Keep the original file. '
        '${addedLibrary
            ? "Selected images become part of your editable tips and their exports."
            : canSupply
            ? "Optional: choose a ZIP of the Images folder with PNGs or JPEGs you have permission to use."
            : "Edit individual masks in Tip Studio."}',
  );
}
