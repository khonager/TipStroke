import 'package:flutter/foundation.dart' show kDebugMode;

/// Explicit opt-in for signed development builds, which also use release AOT.
const showInkExperiments =
    kDebugMode || bool.fromEnvironment('TIPSTROKE_INK_EXPERIMENTS');

/// Scheduling only. Never serialize this with tips, projects or history.
enum InkMode {
  baseline('Standard', 'Draw each stamp in one pass.'),
  sliced('Sliced', 'Pause inside large stamps to keep input moving.'),
  preview(
    'Live preview',
    'Show a temporary color trace while full detail catches up.',
  );

  const InkMode(this.label, this.description);
  final String label, description;
}
