import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Phones use the platform reorderable list. Wide shelves keep the same
/// ordering and allow dropping directly across columns.
class BrushShelfLayout extends StatefulWidget {
  const BrushShelfLayout({
    super.key,
    required this.scrollController,
    required this.header,
    this.rankedItems,
    required this.footer,
    required this.itemCount,
    required this.itemBuilder,
    required this.onReorderItem,
    required this.nameAt,
  });

  final ScrollController scrollController;
  final Widget header;
  final List<Widget>? rankedItems;
  final Widget? footer;
  final int itemCount;
  final Widget Function(BuildContext, int, bool wide) itemBuilder;
  final ReorderCallback onReorderItem;
  final String Function(int) nameAt;

  @override
  State<BrushShelfLayout> createState() => _BrushShelfLayoutState();
}

class _BrushShelfLayoutState extends State<BrushShelfLayout> {
  EdgeDraggingAutoScroller? _scroller;
  int? _source;
  int? _target;
  Offset? _pointer;
  final _cards = <int, GlobalKey>{};

  void _updateTarget() {
    final pointer = _pointer;
    if (pointer == null || _source == null || !mounted) return;
    int? nearest;
    var distance = double.infinity;
    _cards.removeWhere((_, key) => key.currentContext == null);
    for (final entry in _cards.entries) {
      final box = entry.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final center = box.localToGlobal(box.size.center(Offset.zero));
      final d = (center - pointer).distanceSquared;
      if (d < distance) {
        nearest = entry.key;
        distance = d;
      }
    }
    if (nearest != _target) setState(() => _target = nearest);
    final scroller = _scroller;
    if (scroller == null) return;
    final box = scroller.scrollable.context.findRenderObject()! as RenderBox;
    scroller.startAutoScrollIfNecessary(
      Rect.fromCenter(
        center: pointer,
        width: 1,
        height: math.min(72, box.size.height),
      ),
    );
  }

  void _end({required bool commit}) {
    _scroller?.stopAutoScroll();
    _scroller = null;
    if (!mounted) return;
    final from = _source, to = _target;
    setState(() {
      _source = null;
      _target = null;
      _pointer = null;
    });
    if (commit && from != null && to != null && to != from) {
      widget.onReorderItem(from, to);
    }
  }

  @override
  void dispose() {
    _scroller?.stopAutoScroll();
    super.dispose();
  }

  Widget _card(BuildContext context, int index) {
    final card = widget.itemBuilder(context, index, true);
    final target = _source != index && _target == index;
    final border = BorderSide(
      color: Theme.of(context).colorScheme.primary,
      width: 3,
    );
    return DecoratedBox(
      key: _cards.putIfAbsent(index, GlobalKey.new),
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: target
            ? BorderDirectional(
                start: _source! > index ? border : BorderSide.none,
                end: _source! < index ? border : BorderSide.none,
              )
            : null,
      ),
      child: LongPressDraggable<int>(
        data: index,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        maxSimultaneousDrags: _source == null || _source == index ? 1 : 0,
        feedback: Material(
          borderRadius: BorderRadius.circular(12),
          elevation: 5,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(widget.nameAt(index)),
          ),
        ),
        onDragStarted: () {
          setState(() => _source = index);
          _scroller = EdgeDraggingAutoScroller(
            Scrollable.of(context),
            velocityScalar: 9,
            onScrollViewScrolled: _updateTarget,
          );
        },
        onDraggableCanceled: (_, _) => _end(commit: false),
        onDragCompleted: () => _end(commit: true),
        child: Opacity(opacity: _source == index ? .35 : 1, child: card),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (widget.rankedItems case final items?) {
        return ListView(
          controller: widget.scrollController,
          children: [widget.header, ...items],
        );
      }
      final columns = ((constraints.maxWidth - 16) / 336).floor();
      if (columns < 2) {
        return ReorderableListView.builder(
          scrollController: widget.scrollController,
          header: widget.header,
          footer: widget.footer,
          itemCount: widget.itemCount,
          itemBuilder: (context, index) =>
              widget.itemBuilder(context, index, false),
          onReorderItem: widget.onReorderItem,
        );
      }
      return DragTarget<int>(
        onWillAcceptWithDetails: (_) => true,
        onMove: (details) {
          if (_source == null) return;
          _pointer = details.offset;
          _updateTarget();
        },
        onLeave: (_) {
          _pointer = null;
          _scroller?.stopAutoScroll();
        },
        builder: (_, _, _) => CustomScrollView(
          controller: widget.scrollController,
          slivers: [
            SliverToBoxAdapter(child: widget.header),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: (widget.itemCount / columns).ceil(),
                itemBuilder: (context, row) => Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (int col = 0; col < columns; col++) ...[
                      if (col > 0) const SizedBox(width: 16),
                      Expanded(
                        child: row * columns + col < widget.itemCount
                            ? _card(context, row * columns + col)
                            : const SizedBox(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (widget.footer != null) SliverToBoxAdapter(child: widget.footer),
          ],
        ),
      );
    },
  );
}
