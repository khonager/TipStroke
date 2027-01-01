import 'package:flutter/material.dart';

/// The screen measurement uses Flutter logical pixels, never device pixels.
double convertedSize(double value, double scale, bool screen) =>
    screen ? value * scale : value / scale;

String diameterLabel(double v) => v < .01
    ? '<0.01'
    : v.toStringAsFixed(
        v < 1
            ? 2
            : v < 10
            ? 1
            : 0,
      );

class SizeLock extends StatelessWidget {
  const SizeLock({
    super.key,
    required this.screen,
    required this.value,
    required this.scale,
    required this.changed,
    this.minimum = 1,
  });
  final bool screen;
  final double value, scale, minimum;
  final ValueChanged<bool> changed;
  @override
  Widget build(BuildContext context) {
    final unit = Theme.of(context).platform == TargetPlatform.iOS ? 'pt' : 'dp';
    final canvas = screen ? value / scale : value,
        visible = screen ? value : value * scale;
    final target = screen ? canvas : visible;
    final available = target >= minimum && target <= 65536;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (final mode in [false, true])
              Expanded(
                child: TextButton(
                  key: ValueKey(mode ? 'lock-screen' : 'lock-canvas'),
                  onPressed: mode == screen || !available
                      ? null
                      : () => changed(mode),
                  child: Semantics(
                    selected: mode == screen,
                    child: FittedBox(
                      child: Row(
                        children: [
                          if (mode == screen)
                            Icon(
                              Icons.lock_outline,
                              size: 16,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          const SizedBox(width: 4),
                          Column(
                            children: [
                              Text(
                                mode ? 'Screen' : 'Canvas',
                                style: TextStyle(
                                  color: mode == screen
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                ),
                              ),
                              Text(
                                mode
                                    ? '${diameterLabel(visible)} $unit'
                                    : '${diameterLabel(canvas)} px',
                                style: const TextStyle(color: Colors.white),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (!available)
          const Text(
            'Adjust size or zoom before switching to keep the same width.',
            style: TextStyle(fontSize: 12),
          ),
      ],
    );
  }
}
