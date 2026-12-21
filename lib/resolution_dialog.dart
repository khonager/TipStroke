import 'package:flutter/material.dart';

import 'fine_slider.dart';

/// The caller supplies the same rounding and limits used to create the canvas.
Future<double?> chooseResolution(
  BuildContext context, {
  required int width,
  required int height,
  required double minimum,
  required double maximum,
  required double initial,
  required (int, int) Function(double) dimensions,
  required bool importing,
}) {
  var percent = initial;
  String label(double value) =>
      '${value.toStringAsFixed(value == value.round() ? 0 : 2)}%';
  return showDialog<double>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, change) {
        final (w, h) = dimensions(percent);
        return AlertDialog(
          title: Text(importing ? 'Photo resolution' : 'Reduce resolution'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label(percent),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              FineSlider(
                min: minimum,
                max: maximum,
                value: percent,
                semanticFormatterCallback: label,
                onChanged: minimum == maximum
                    ? null
                    : (value) => change(() {
                        percent = value == maximum || value == minimum
                            ? value
                            : value.roundToDouble().clamp(minimum, maximum);
                      }),
              ),
              Text('$width × $height → $w × $h px'),
              if (!importing)
                const Text(
                  'Resamples all layers and frames and clears undo history.',
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, percent),
              child: Text(importing ? 'Create' : 'Reduce'),
            ),
          ],
        );
      },
    ),
  );
}
