import 'brush_catalog.dart';
import 'stamp_dynamics.dart';

/// Non-recursive glazes can carry a saved Wet Mix load and pickup even
/// when paint exchange, water, attack and explicit falloff are all off.
/// Native dry Charge is a distance fade, so it isn't a neutral translation.
bool steadyGlaze(Map fields) {
  bool off(String key) => fields[key] == null || fields[key] == 0;
  return (fields['renderingRecursiveMixing'] == false ||
          fields['renderingRecursiveMixing'] == 0) &&
      off('dynamicsMix') &&
      off('dynamicsWetnessJitter') &&
      off('dynamicsPressureMix') &&
      off('dynamicsMixSoftening') &&
      off('dynamicsFalloff');
}

/// Only called on the artist's installed shelf after restoring current
/// settings. Never run on document history, replay or native file decoding.
void upgradeGlazeCharge(LibraryBrush brush) {
  final source = brush.source;
  final diagnostics = source['importDiagnostics'];
  final reset = source['stamp'];
  final current = brush.dynamics;
  if (diagnostics is! Map ||
      diagnostics.containsKey('loadMapping') ||
      reset is! Map<String, dynamic> ||
      current == null ||
      !brush.usesStamps ||
      reset['transfer'] != brush.transfer ||
      !const {
        'Light glaze',
        'Uniform glaze',
        'Intense glaze',
        'Heavy glaze',
      }.contains(brush.transfer)) {
    return;
  }
  // Stamp the conversion even when skipping user edits. A later save or
  // template change must never reclassify their intentional Charge choice.
  source['importDiagnostics'] = {...diagnostics, 'loadMapping': 2};
  final original = StampDynamics(reset);
  if (original.wetPaint ||
      current.wetPaint ||
      original.value('charge') == 0 ||
      original.value('charge') != current.value('charge'))
    return;
  for (final key in [
    'dilution',
    'attack',
    'grade',
    'wetVariation',
    'fadeOutPx',
  ]) {
    if (original.value(key) != 0 || current.value(key) != 0) return;
  }
  source['stamp'] = Map<String, dynamic>.of(reset)..remove('charge');
  current.values['charge'] = 0;
}
