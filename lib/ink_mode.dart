import 'package:flutter/foundation.dart' show kDebugMode;

/// Explicit opt-in for signed development builds, which also use release AOT.
const showInkExperiments =
    kDebugMode || bool.fromEnvironment('TIPSTROKE_INK_EXPERIMENTS');

/// Scheduling only. Never serialize this with tips, projects or history.
enum InkMode {
  baseline('Standard', 'Draw each stamp in one pass.'),
  sliced('Sliced', 'Pause inside large stamps to keep input moving.'),
  throughput(
    'Row cache',
    'Reuse exact source samples on axis-aligned dry image stamps. Other tips use Sliced.',
  ),
  preview(
    'Live preview',
    'Show a temporary color trace while full detail catches up.',
  ),
  visible(
    'Visible first',
    'Paint near the contact first on large dry image stamps. Other tips use Sliced.',
  ),
  stamps(
    'Shape preview',
    'Trace pending ink with the tip mask. Texture and blending arrive with the final paint.',
  ),
  frame(
    'Frame first',
    'Send a pressure trace before painting, then draw between frames. May take longer after lift.',
  ),
  viewport(
    'Viewport',
    'Preview visible paint on a separate worker. Detail sharpens as final ink arrives. Restricted layers use a guide.',
  );

  const InkMode(this.label, this.description);
  final String label, description;
}
