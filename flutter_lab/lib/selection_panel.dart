import 'package:flutter/material.dart';
import 'selection_geometry.dart';
import 'sketch.dart';

Future<bool> editSelectionTransform(
  BuildContext context,
  Sketch doc,
  VoidCallback redraw,
) async {
  final region = doc.region;
  if (region == null || !doc.canTransformSelection()) return false;
  final center = region.bounds.center;
  var flipX = false, flipY = false, turns = 0, scale = 1.0;
  bool previewed = false;
  bool? apply;
  try {
    apply = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: StatefulBuilder(
          builder: (context, setState) {
            void preview(VoidCallback change) {
              setState(change);
              doc.previewSelection(
                PixelTransform(
                  center: center,
                  flipX: flipX,
                  flipY: flipY,
                  turns: turns,
                  scale: scale,
                ),
              );
              previewed = true;
              redraw();
            }

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Flip horizontally',
                        isSelected: flipX,
                        onPressed: () => preview(() => flipX = !flipX),
                        icon: const Icon(Icons.flip),
                      ),
                      IconButton(
                        tooltip: 'Flip vertically',
                        isSelected: flipY,
                        onPressed: () => preview(() => flipY = !flipY),
                        icon: const RotatedBox(
                          quarterTurns: 1,
                          child: Icon(Icons.flip),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Rotate left 45°',
                        onPressed: () => preview(() => turns--),
                        icon: const Icon(Icons.rotate_left),
                      ),
                      IconButton(
                        tooltip: 'Rotate right 45°',
                        onPressed: () => preview(() => turns++),
                        icon: const Icon(Icons.rotate_right),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Text('Scale ${(scale * 100).round()}%'),
                      Expanded(
                        child: Slider(
                          min: .25,
                          max: 3,
                          divisions: 55,
                          value: scale,
                          onChanged: (v) => setState(() => scale = v),
                          onChangeEnd: (v) => preview(() => scale = v),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Apply'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    if (apply == true && previewed) return doc.commitSelectionPreview();
    return false;
  } finally {
    if (apply != true && previewed) doc.cancel();
    redraw();
  }
}
