import 'package:flutter/material.dart';

/// Animate just the movable content. Keep hit testing and drop borders still.
class ArrangeWiggle extends StatefulWidget {
  const ArrangeWiggle({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<ArrangeWiggle> createState() => _ArrangeWiggleState();
}

class _ArrangeWiggleState extends State<ArrangeWiggle>
    with SingleTickerProviderStateMixin {
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 175),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      motion.stop();
      motion.value = .5;
    } else if (!motion.isAnimating) {
      motion.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: motion,
    child: widget.child,
    builder: (_, child) => Transform.rotate(
      angle:
          (Curves.easeInOut.transform(motion.value) - .5) *
          (widget.index.isEven ? .032 : -.032),
      transformHitTests: false,
      child: child,
    ),
  );
}
