import 'package:flutter/material.dart';
import 'tip_icon.dart';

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

/// Returns the complete draft only on confirmation. The caller owns persistence.
Future<List<T>?> arrangeItems<T extends Object>(
  BuildContext context, {
  required String title,
  required List<T> items,
  required Widget Function(T) label,
  Widget Function(T)? leading,
  int initialIndex = 0,
}) async {
  final draft = List.of(items);
  final scroll = ScrollController(initialScrollOffset: initialIndex * 64.0);
  try {
    return await showDialog<List<T>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => Dialog(
          insetPadding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Cancel arranging',
                      icon: const TipIcon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Expanded(
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Save order',
                      icon: const TipIcon(Icons.check),
                      onPressed: () => Navigator.pop(context, draft),
                    ),
                  ],
                ),
                const Divider(height: 1),
                Flexible(
                  child: ReorderableListView.builder(
                    scrollController: scroll,
                    shrinkWrap: draft.length < 8,
                    itemExtent:
                        draft.length > 100 &&
                            MediaQuery.textScalerOf(context).scale(16) <= 16
                        ? 64
                        : null,
                    padding: const EdgeInsets.all(8),
                    buildDefaultDragHandles: false,
                    onReorderItem: (from, to) => update(() {
                      draft.insert(to, draft.removeAt(from));
                    }),
                    itemCount: draft.length,
                    itemBuilder: (_, i) {
                      final item = draft[i];
                      return ArrangeWiggle(
                        key: ValueKey(item),
                        index: i,
                        child: ListTile(
                          minTileHeight: 64,
                          leading: leading?.call(item),
                          title: label(item),
                          trailing: ReorderableDragStartListener(
                            index: i,
                            child: SizedBox.square(
                              key: ValueKey('drag-$i'),
                              dimension: 48,
                              child: const ColoredBox(
                                color: Colors.transparent,
                                child: TipIcon(Icons.drag_handle),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  } finally {
    scroll.dispose();
  }
}
