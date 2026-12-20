import 'dart:async';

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

/// Keep the original panel mounted (including its scroll position) while
/// arranging. No new route or second modal barrier is required.
class ArrangeHost extends StatefulWidget {
  const ArrangeHost({super.key, required this.child});
  final Widget child;
  @override
  ArrangeHostState createState() => ArrangeHostState();
}

class ArrangeHostState extends State<ArrangeHost> {
  Widget? _editor;
  VoidCallback? _cancel;

  @override
  void dispose() {
    _cancel?.call();
    super.dispose();
  }

  Future<List<T>?> start<T extends Object>({
    required String title,
    required List<T> items,
    required Widget Function(T) label,
    Widget Function(T)? leading,
  }) {
    if (_editor != null) return Future.value(null);
    final draft = List.of(items);
    final result = Completer<List<T>?>();
    void finish(List<T>? order) {
      if (result.isCompleted) return;
      setState(() {
        _editor = null;
        _cancel = null;
      });
      result.complete(order);
    }

    _cancel = () => result.complete(null);
    setState(() {
      _editor = StatefulBuilder(
        builder: (context, update) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Cancel arranging',
                  icon: const TipIcon(Icons.close),
                  onPressed: () => finish(null),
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
                  onPressed: () => finish(draft),
                ),
              ],
            ),
            const Divider(height: 1),
            Flexible(
              child: ReorderableListView.builder(
                primary: false,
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
      );
    });
    return result.future;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _editor == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && _editor != null) {
        _cancel?.call();
        setState(() {
          _editor = null;
          _cancel = null;
        });
      }
    },
    child: IndexedStack(
      index: _editor == null ? 0 : 1,
      children: [widget.child, if (_editor != null) _editor!],
    ),
  );
}
