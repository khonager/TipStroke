import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Magnifies the already rendered canvas around the sampled finger position.
class ColorPickLoupe extends StatelessWidget {
  const ColorPickLoupe({
    super.key,
    required this.area,
    required this.at,
    required this.color,
  });

  final Size area;
  final Offset at;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const margin = 10.0, gap = 30.0;
    final diameter = math.min(104.0, area.shortestSide - margin * 2);
    if (diameter <= 0) return const SizedBox.shrink();
    final radius = diameter / 2;
    final above = at.dy - radius - gap;
    final center = Offset(
      at.dx.clamp(radius + margin, area.width - radius - margin).toDouble(),
      (above - radius >= margin ? above : at.dy + radius + gap)
          .clamp(radius + margin, area.height - radius - margin)
          .toDouble(),
    );
    final cross = color.computeLuminance() > .55 ? Colors.black : Colors.white;
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            left: center.dx - radius,
            top: center.dy - radius,
            child: RawMagnifier(
              size: Size.square(diameter),
              focalPointOffset: at - center,
              magnificationScale: 5,
              decoration: const MagnifierDecoration(shape: CircleBorder()),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: color, width: 8),
                    ),
                    child: Center(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 16,
                            height: 1.5,
                            child: ColoredBox(color: cross),
                          ),
                          SizedBox(
                            width: 1.5,
                            height: 16,
                            child: ColoredBox(color: cross),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: at.dx - 9,
            top: at.dy - 9,
            child: DecoratedBox(
              key: const ValueKey('finger-color-preview'),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: const SizedBox.square(dimension: 18),
            ),
          ),
        ],
      ),
    );
  }
}
