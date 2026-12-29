import 'mask_modes.dart';
import 'procreate_archive.dart';
import 'procreate_charge.dart';

/// Semantic inventory, separate from whether the importer read a field.
/// No unknown payload, file name or raw string is retained.
typedef FieldRule = ({
  String status,
  String family,
  String fallback,
  String effect,
});

final _rules = _buildRules();
Map<String, FieldRule> _buildRules() {
  final rules = <String, FieldRule>{};
  void add(
    String status,
    String family,
    String fallback,
    String effect,
    String names,
  ) {
    for (final key in names.split(' ')) {
      assert(!rules.containsKey(key), key);
      rules[key] = (
        status: status,
        family: family,
        fallback: fallback,
        effect: effect,
      );
    }
  }

  add(
    'metadata',
    'Identity',
    'none',
    'Archive identity or preview, no brush physics',
    r'$class version creationDate importedFromABR previewPressureMinimum previewPressureScale previewRenderDisabled previewTiltAngleOffset previewTiltEnabled previewWetMixEnabled hoverFill hoverOutline hoverPressure savedEraseOpacities savedEraseSizes savedPaintOpacities savedPaintSizes savedSmudgeOpacities savedSmudgeSizes',
  );
  add(
    'metadata',
    'Other tools',
    'none',
    'Independent eraser or smudge settings',
    r'eraseOpacity eraseSize smudgeOpacity smudgeSize dynamicsSmudgeAccumulation',
  );
  add(
    'mapped',
    'Identity',
    'filename / empty',
    'Tip title and author, trimmed',
    r'name author authorName',
  );
  add(
    'mapped',
    'Shape',
    'round',
    'Source lookup, embedded takes precedence',
    r'bundledShapePath',
  );
  add(
    'mapped',
    'Grain',
    'none',
    'Source lookup, embedded takes precedence',
    r'bundledGrainPath',
  );
  add('mapped', 'Shape', 'off', 'Invert decoded coverage', r'shapeInverted');
  add('mapped', 'Grain', 'off', 'Invert decoded coverage', r'textureInverted');
  add(
    'estimate',
    'Shape',
    'off',
    'Bilinear image sampling when enabled',
    r'shapeFilter',
  );
  add(
    'estimate',
    'Grain',
    'off',
    'Bilinear repeating mask when enabled',
    r'textureFilter',
  );
  add('estimate', 'Shape', '1', 'Stamp aspect, minimum 0.1', r'shapeRoundness');
  add('mapped', 'Shape', '0', 'Radians to signed degrees', r'shapeAngle');
  add(
    'estimate',
    'Shape',
    '0',
    'Signed bearing multiplier, continuous for fractions',
    r'shapeRotation',
  );
  add(
    'estimate',
    'Shape',
    'off',
    'Seeded orientation per gesture',
    r'shapeRandomise',
  );
  add(
    'estimate',
    'Shape',
    'off',
    'Per-impression seeded axis reflection',
    r'shapeFlipXJitter shapeFlipYJitter',
  );
  add(
    'estimate',
    'Shape',
    '1/16',
    'Normalized count x16 rounded to 1..8',
    r'shapeCount',
  );
  add(
    'estimate',
    'Shape',
    '0',
    'Seeded count between reduced minimum and maximum',
    r'shapeCountJitter',
  );
  add(
    'estimate',
    'Shape',
    '0',
    'Angular scatter up to 180 degrees',
    r'shapeScatter',
  );
  add(
    'estimate',
    'Size',
    '1',
    'Square root product to 12..240 px, 32 without paintSize',
    r'paintSize maxSize',
  );
  add(
    'estimate',
    'Opacity',
    '1',
    'Lesser opacity, minimum 0.05',
    r'paintOpacity maxOpacity',
  );
  add(
    'estimate',
    'Path',
    '0.1',
    'Spacing ratio, nonlinear fit for v1, limited precision',
    r'plotSpacing',
  );
  add(
    'estimate',
    'Path',
    '0',
    'Version 1 selects modern spacing and scatter fit',
    r'plotSpacingVersion',
  );
  add(
    'estimate',
    'Path',
    '0',
    'Spacing jitter or speed modulation divided by ten',
    r'plotSpacingJitter plotSpacingSpeed',
  );
  add(
    'estimate',
    'Path',
    '0',
    'Across or along bearing, modern nonlinear fit',
    r'plotJitter plotJitterLongitudinal',
  );
  add(
    'estimate',
    'Path',
    '0',
    'Maximum of both controls drives editor stabilization',
    r'plotSmoothing plotMovingAverageStabilization',
  );
  add(
    'estimate',
    'Pressure',
    '0',
    'Pressure width or inverse attenuation',
    r'dynamicsPressureSize',
  );
  add(
    'estimate',
    'Pressure',
    '0',
    'Combined flow and opacity response, no separate flow curve',
    r'dynamicsPressureOpacity dynamicsPressureOpacityTransfer',
  );
  add(
    'estimate',
    'Pressure',
    'linear',
    'Up to six points to power fit, final exponent 0.25..2',
    r'dynamicsPressureOverall dynamicsPressureSizeCurve dynamicsPressureOpacityCurve dynamicsPressureTransferModulationCurve',
  );
  add(
    'estimate',
    'Speed',
    '0',
    'Signed size or opacity versus normalized speed',
    r'dynamicsSpeedSize dynamicsSpeedOpacity',
  );
  add(
    'estimate',
    'Tilt',
    '0',
    'Tilt expansion, opacity or edge gradation',
    r'dynamicsTiltSize dynamicsTiltOpacity dynamicsTiltGradation',
  );
  add(
    'estimate',
    'Entry',
    '0',
    'Entry length in diameters, pencil takes precedence',
    r'pencilTaperStartLength taperStartLength',
  );
  add(
    'estimate',
    'Entry',
    '0',
    'Width or opacity ramp on entry only',
    r'pencilTaperSize pencilTaperOpacity taperSize taperOpacity',
  );
  add(
    'estimate',
    'Grain',
    '1',
    '0 moving, 1 canvas, generated strands may override',
    r'textureApplication',
  );
  add(
    'estimate',
    'Roll',
    '0',
    '2D displacement, 0 drags and 1 rolls',
    r'textureMovement',
  );
  add(
    'estimate',
    'Roll',
    '1',
    'Inverse zoom drives diameter tracking',
    r'textureZoom',
  );
  add(
    'estimate',
    'Roll',
    '0',
    'Signed bearing in grain frame',
    r'textureRotation',
  );
  add(
    'estimate',
    'Roll',
    'off',
    'Seeded phase per gesture',
    r'textureOffsetJitter',
  );
  add(
    'estimate',
    'Grain',
    '1',
    'Repeat period 64 times square root of scale',
    r'textureScale',
  );
  add(
    'estimate',
    'Grain',
    '1',
    'Mask blend depth including sparse-source correction',
    r'grainDepth',
  );
  add(
    'estimate',
    'Grain',
    '0',
    'Per-dab depth reduction with floor',
    r'grainDepthJitter grainDepthMinimum',
  );
  add(
    'estimate',
    'Grain',
    '0',
    'Exponential contrast about midpoint plus bias',
    r'textureContrast textureBrightness',
  );
  add(
    'estimate',
    'Grain',
    '1',
    'Scalar mask blend, height simplified',
    r'grainBlendMode grainBlendModeExtended',
  );
  add(
    'estimate',
    'Dual',
    '1',
    'Combine ordered secondary coverage, bounded history',
    r'dualBlendMode dualBlendModeExtended',
  );
  add(
    'estimate',
    'Pigment',
    '0',
    'Layer paint mode 0..4, extended2 first',
    r'extendedBlend2 extendedBlend blendMode',
  );
  add(
    'estimate',
    'Pigment',
    'off',
    'Linear light only for Add and Screen',
    r'blendGammaCorrect',
  );
  add(
    'estimate',
    'Transfer',
    'off',
    'Joint flags to glaze ceiling or blending preset',
    r'renderingRecursiveMixing renderingMaxTransfer renderingModulatedTransfer',
  );
  add(
    'estimate',
    'Transfer',
    '1',
    'Dab flow, synthetic masks may compensate',
    r'dynamicsGlazedFlow',
  );
  add(
    'estimate',
    'Wet',
    '0',
    'Stamp-center pickup and pigment retention model',
    r'dynamicsMix dynamicsLoad dynamicsPressureMix dynamicsWetAccumulation dynamicsMixSoftening dynamicsWetnessJitter',
  );
  add(
    'estimate',
    'Wet',
    '0',
    'Radial rim modifier',
    r'wetEdgesAmount burntEdgesAmount',
  );
  add(
    'estimate',
    'Color',
    '0',
    'Seeded HSV or secondary ink per impression',
    r'dynamicsJitterHue dynamicsJitterSaturation dynamicsJitterLightness dynamicsJitterDarkness jitterSecondary',
  );
  add(
    'estimate',
    'Color',
    '0',
    'Seeded HSV or secondary ink per stroke',
    r'dynamicsJitterStrokeHue dynamicsJitterStrokeSaturation dynamicsJitterStrokeLightness dynamicsJitterStrokeDarkness jitterStrokeSecondary',
  );
  add(
    'estimate',
    'Color',
    '0',
    'Signed HSV or secondary ink by pressure or tilt',
    r'dynamicsPressureHue dynamicsPressureSaturation dynamicsPressureBrightness dynamicsPressureSecondaryColor dynamicsTiltHue dynamicsTiltSaturation dynamicsTiltBrightness dynamicsTiltSecondaryColor',
  );
  add(
    'estimate',
    'Shape',
    '0',
    'Seeded attenuation per impression',
    r'dynamicsJitterSize dynamicsJitterOpacity',
  );
  add(
    'unsupported',
    'Materials',
    'ignored',
    'No 3D material channels',
    r'bundledHeightPath bundledMetallicPath bundledRoughnessPath heightAmount heightScale metallicAmount metallicGrainInverted metallicScale roughnessAmount roughnessGrainInverted roughnessScale',
  );
  add(
    'unsupported',
    'Pressure',
    'ignored',
    'No independent response, velocity filter or bleed',
    r'dynamicsPressureBleed dynamicsPressureBleedSpeed dynamicsPressureOpacitySpeed dynamicsPressureResponse dynamicsPressureSizeSpeed dynamicsPressureSmoothing',
  );
  add(
    'unsupported',
    'Pressure',
    'ignored',
    'No independent modulation curve for this channel',
    r'dynamicsPressureBleedCurve dynamicsPressureBrightnessCurve dynamicsPressureGrainDepthCurve dynamicsPressureGrainDepthJitterCurve dynamicsPressureHueCurve dynamicsPressurePlotJitterCurve dynamicsPressurePlotJitterLongitudinalCurve dynamicsPressureSaturationCurve dynamicsPressureSecondaryColorCurve dynamicsPressureShapeRoundnessCurve dynamicsPressureShapeScatterCurve dynamicsPressureStampCountCurve',
  );
  add(
    'unsupported',
    'Shape',
    'ignored',
    'No azimuth or variable roundness',
    r'shapeAzimuth dynamicsPressureShapeRoundness dynamicsPressureShapeRoundnessMinimum dynamicsTiltShapeRoundness dynamicsTiltShapeRoundnessMinimum jitterShapeRoundness jitterShapeRoundnessX',
  );
  add(
    'unsupported',
    'Tilt',
    'ignored',
    'No individual thresholds or modulation for this channel',
    r'attackTilt attackTiltAngle bleedTiltAngle brightnessTiltAngle darknessJitterTilt darknessJitterTiltAngle dynamicsTiltAngle dynamicsTiltBleed dynamicsTiltCompression gradationTiltAngle hueJitterTilt hueJitterTiltAngle hueTiltAngle lightnessJitterTilt lightnessJitterTiltAngle opacityTiltAngle plotJitterLongitudinalTilt plotJitterLongitudinalTiltAngle plotJitterTilt plotJitterTiltAngle saturationJitterTilt saturationJitterTiltAngle saturationTiltAngle secondaryColorJitterTilt secondaryColorJitterTiltAngle secondaryColorTiltAngle shapeCountTilt shapeCountTiltAngle shapeRoundnessTiltAngle sizeTiltAngle textureDepthTilt textureDepthTiltAngle',
  );
  add(
    'unsupported',
    'Roll input',
    'ignored',
    'No stylus barrel roll input',
    r'attackRoll attackRollParameters dynamicsRollBleed dynamicsRollBleedParameters dynamicsRollBrightness dynamicsRollBrightnessParameters dynamicsRollHue dynamicsRollHueParameters dynamicsRollOpacity dynamicsRollOpacityParameters dynamicsRollSaturation dynamicsRollSaturationParameters dynamicsRollSecondaryColor dynamicsRollSecondaryColorParameters dynamicsRollSize dynamicsRollSizeParameters plotJitterLongitudinalRoll plotJitterLongitudinalRollParameters plotJitterRoll plotJitterRollParameters shapeCountRoll shapeCountRollParameters shapeRoll shapeRollMode shapeScatterRoll shapeScatterRollParameters',
  );
  add(
    'unsupported',
    'Wet',
    'ignored',
    'No independent diffusion or rim mode',
    r'burntEdgesBlendMode burntEdgesBlendModeExtended dynamicsBlur dynamicsBlurJitter',
  );
  add(
    'unsupported',
    'Taper',
    'ignored',
    'No endpoint reconstruction or separate taper profile',
    r'pencilTaperEndLength pencilTaperShape pencilTaperSizeLinked pencilTipAnimation taperEndLength taperPressure taperShape taperSizeLinked taperVersion dynamicsFalloff',
  );
  add(
    'unsupported',
    'Path',
    'ignored',
    'No FFT smoothing',
    r'plotFFTSmoothingAmount plotFFTSmoothingBias',
  );
  add(
    'unsupported',
    'Limits',
    'ignored',
    'No independent vendor threshold or minimum',
    r'alphaThreshold alphaThresholdAmount maxPressureSizeClamped minOpacity minSize',
  );
  add(
    'unverified',
    'Orientation',
    'ignored',
    'Orientation enum or camera behavior not established',
    r'grainOrientation shapeOrientation textureOrientation texturizedGrainFollowsCamera oriented',
  );
  add(
    'unverified',
    'Version',
    'ignored',
    'Unknown interaction with newer fields',
    r'legacyNormalDual shapeFilterMode textureFilterMode color',
  );
  add('metadata', 'Library', 'Auto', 'Single shape or pressure stroke in pickers only', 'stamp');
  add('metadata', 'Library', 'Adaptive', 'Relative specimen scale without changing paint size', 'previewSize');
  return rules;
}

const _unknown = (
  status: 'unknown',
  family: 'Unknown',
  fallback: 'ignored',
  effect: 'Unrecognized key',
);
const _flags = {
  'shapeInverted',
  'textureInverted',
  'shapeFilter',
  'textureFilter',
  'shapeRandomise',
  'shapeFlipXJitter',
  'shapeFlipYJitter',
  'textureOffsetJitter',
  'blendGammaCorrect',
  'renderingMaxTransfer',
  'renderingModulatedTransfer',
  'renderingRecursiveMixing',
};

Map<String, FieldRule> auditBrush(
  BrushRecord record, {
  required bool secondary,
}) {
  final fields = record.settings;
  num number(String key, [num fallback = 0]) {
    final v = fields[key];
    return v is num && v.isFinite ? v : fallback;
  }

  bool on(String k) => fields[k] == true || fields[k] == 1;
  final pencil = number('pencilTaperStartLength') > 0;
  final paint = number(
    'extendedBlend2',
    number('extendedBlend', number('blendMode')),
  );
  final blank =
      record.grain == null &&
      (fields['bundledGrainPath'] is! String ||
          isBlankGrain((fields['bundledGrainPath'] as String).split('/').last));
  final motion = number('textureApplication', 1) == 0;
  final reservoir =
      number('dynamicsMix') > 0 || number('dynamicsWetnessJitter') > 0;
  final pickup = on('renderingRecursiveMixing') || reservoir;
  final result = <String, FieldRule>{};
  for (final key in fields.keys.whereType<String>()) {
    final rule = _rules[key] ?? _unknown;
    result[key] = rule;
    if (rule.status != 'mapped' && rule.status != 'estimate') continue;
    final family = rule.family;
    final v = fields[key];
    void mark(String status, String reason) {
      result[key] = (
        status: status,
        family: family,
        fallback: rule.fallback,
        effect: reason,
      );
    }

    final valid = family == 'Identity' || key.startsWith('bundled')
        ? v is String
        : _flags.contains(key)
        ? v is bool || v == 0 || v == 1
        : family == 'Pressure' &&
              (key.endsWith('Curve') || key == 'dynamicsPressureOverall')
        ? v is List && v.isNotEmpty
        : v is num && v.isFinite;
    if (!valid) {
      mark(
        v == null ? 'inactive' : 'unverified',
        'Absent or unsupported representation, fallback applies',
      );
    } else if (key == 'bundledShapePath' && record.shape == null ||
        key == 'bundledGrainPath' && record.grain == null && !blank) {
      mark('unverified', 'Missing source, generated or fallback coverage');
    } else if (secondary &&
        (const {'Color', 'Pigment', 'Wet'}.contains(family) ||
            const {
              'plotSmoothing',
              'plotMovingAverageStabilization',
              'dynamicsTiltGradation',
              'renderingRecursiveMixing',
              'renderingModulatedTransfer',
            }.contains(key))) {
      mark(
        'inactive',
        'Secondary contributes coverage only on the shared path',
      );
    } else if (key == 'dynamicsLoad' && steadyGlaze(fields)) {
      mark('inactive', 'Dry glaze without falloff uses a steady paint supply');
    } else if (reservoir && family == 'Wet' && key.startsWith('dynamics')) {
      mark('estimate', switch (key) {
        'dynamicsMix' => 'Reservoir water reduces deposit opacity',
        'dynamicsLoad' => 'Initial charge and travel to depletion',
        'dynamicsPressureMix' => 'Pressure-driven deposit attack',
        'dynamicsWetAccumulation' =>
          'Coverage-weighted pickup from active layer',
        'dynamicsMixSoftening' => 'Contrast of combined coverage',
        _ => 'Seeded variation of water per impression',
      });
    } else if (key == 'dynamicsWetnessJitter') {
      mark('inactive', 'No water signal');
    } else if (fields['textureApplication'] == 1 &&
        (key == 'grainDepthJitter' || key == 'grainDepthMinimum')) {
      mark('inactive', 'Texturized grain uses a fixed depth');
    } else if ((family == 'Dual' && !record.dual) ||
        (family == 'Roll' && !motion) ||
        (family == 'Entry' &&
            (key.startsWith('pencil') != pencil ||
                (!pencil && number('taperStartLength') == 0))) ||
        (key == 'shapeCountJitter' && number('shapeCount') * 16 < 1.5) ||
        (key == 'dynamicsWetAccumulation' && !pickup) ||
        (key == 'dynamicsMixSoftening' &&
            (!pickup || number('dynamicsWetAccumulation') <= 0)) ||
        (key == 'dynamicsPressureSizeCurve' &&
            number('dynamicsPressureSize') <= 0) ||
        (key == 'dynamicsPressureOverall' &&
            number('dynamicsPressureSize') <= 0 &&
            number('dynamicsPressureOpacity') <= 0 &&
            number('dynamicsPressureOpacityTransfer') <= 0) ||
        (key == 'grainDepthMinimum' && number('grainDepthJitter') == 0) ||
        (key == 'maxSize' && !fields.containsKey('paintSize')) ||
        (key == 'dynamicsPressureOpacityCurve' &&
            number('dynamicsPressureOpacity') <= 0) ||
        (key == 'dynamicsPressureTransferModulationCurve' &&
            number('dynamicsPressureOpacityTransfer') <= 0) ||
        ((family == 'Grain' || family == 'Roll') &&
            key != 'bundledGrainPath' &&
            (blank || number('grainDepth', 1) == 0 && key != 'grainDepth'))) {
      mark('inactive', 'No applicable channel or controlling option is off');
    } else if ((key == 'blendMode' && fields['extendedBlend'] is num) ||
        ((key == 'blendMode' || key == 'extendedBlend') &&
            fields['extendedBlend2'] is num) ||
        ((key == 'grainBlendMode' || key == 'dualBlendMode') &&
            fields['${key}Extended'] is num) ||
        (key == 'authorName' && fields['author'] != null)) {
      mark('inactive', 'Superseded by another field');
    } else if (key == 'blendGammaCorrect' && paint != 2 && paint != 3) {
      mark(
        on(key) ? 'unsupported' : 'inactive',
        'No linear emission outside Add or Screen',
      );
    } else if (family == 'Pigment' &&
        key != 'blendGammaCorrect' &&
        !const {0, 1, 2, 3, 4}.contains(v)) {
      mark('unsupported', 'Unknown paint code uses Normal');
    } else if ((family == 'Dual' || key.startsWith('grainBlendMode')) &&
        v != 34 &&
        !maskModes.containsKey(v)) {
      mark('unsupported', 'Unknown mask code uses Multiply');
    } else if (key == 'textureApplication' && v != 0 && v != 1 ||
        key == 'plotSpacingVersion' && v != 0 && v != 1 ||
        key.startsWith('rendering') &&
            on('renderingRecursiveMixing') &&
            on('renderingMaxTransfer')) {
      mark('unverified', 'Unrecognized mode or flag combination');
    }
  }
  return result;
}
