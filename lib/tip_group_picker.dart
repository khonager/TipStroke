import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'brush_catalog.dart';
import 'brush_exchange.dart' show maxBrushPackMembers;
import 'starter_tip_groups.dart';
import 'brush_preferences.dart';
import 'brush_specimen.dart';
import 'editor_chrome.dart';
import 'tip_icon.dart';
import 'tip_search.dart';

part 'expanded_tip_groups.dart';
part 'tip_group_editing.dart';

/// Observe taps without capturing pen strokes or entering the canvas gesture arena.
class TipTapObserver extends StatefulWidget {
  const TipTapObserver({
    super.key,
    required this.child,
    required this.dismiss,
    required this.excluded,
    this.canDismiss,
    this.acceptClick,
  });
  final Widget child;
  final VoidCallback? dismiss;
  final bool Function()? canDismiss;
  // Non-touch input is opt-in. Only the editor knows whether the click
  // reached the exposed workspace instead of another control.
  final bool Function(PointerDownEvent event)? acceptClick;
  final List<GlobalKey> excluded;

  // The drawing surface receives up before this ancestor. Let it discard the
  // pending dot when a tap or click is being used to close the picker.
  static bool dismisses(BuildContext context, PointerUpEvent event) =>
      context.findAncestorStateOfType<_TipTapObserverState>()?.isTap(event) ??
      false;
  @override
  State<TipTapObserver> createState() => _TipTapObserverState();
}

class _TipTapObserverState extends State<TipTapObserver> {
  final touches = <int>{};
  PointerDownEvent? tap;
  bool isTap(PointerUpEvent event) {
    final start = tap;
    return start != null &&
        widget.dismiss != null &&
        event.pointer == start.pointer &&
        event.timeStamp - start.timeStamp <=
            const Duration(milliseconds: 300) &&
        (event.position - start.position).distance <= kTouchSlop / 2;
  }

  bool inside(GlobalKey key, Offset position) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    return box != null &&
        box.hasSize &&
        box.size.contains(box.globalToLocal(position));
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      if (e.kind != PointerDeviceKind.touch &&
          (e.buttons != kPrimaryButton || widget.acceptClick?.call(e) != true)) {
        return;
      }
      touches.add(e.pointer);
      tap =
          touches.length == 1 &&
              widget.dismiss != null &&
              (widget.canDismiss?.call() ?? true) &&
              !widget.excluded.any((key) => inside(key, e.position))
          ? e
          : null;
    },
    onPointerMove: (e) {
      if (e.pointer == tap?.pointer &&
          (e.position - tap!.position).distance > kTouchSlop / 2) {
        tap = null;
      }
    },
    onPointerCancel: (e) {
      touches.remove(e.pointer);
      tap = null;
    },
    onPointerUp: (e) {
      touches.remove(e.pointer);
      if (isTap(e)) widget.dismiss?.call();
      if (tap?.pointer == e.pointer) tap = null;
    },
    child: widget.child,
  );
}

class TipGroupPicker extends StatefulWidget {
  const TipGroupPicker({
    super.key,
    required this.groupData,
    this.header,
    this.timeline,
    this.navigation = 0,
    this.expanded = false,
    required this.anchor,
    required this.panel,
    required this.strip,
    required this.scroll,
    required this.vertical,
    required this.turns,
    required this.name,
    required this.tips,
    required this.active,
    required this.page,
    required this.onPage,
    required this.onSelect,
    required this.revision,
  });
  final GlobalKey? header, timeline;
  final int navigation;
  final TipGroupData groupData;
  final bool expanded;
  final GlobalKey anchor, panel, strip;
  final ScrollController scroll;
  final bool vertical;
  final int turns, page, revision;
  final String name, active;
  final List<LibraryBrush> tips;
  final ValueChanged<int> onPage;
  final ValueChanged<LibraryBrush> onSelect;

  @override
  State<TipGroupPicker> createState() => _TipGroupPickerState();
}

class _TipGroupPickerState extends State<TipGroupPicker> {
  static const _switchDuration = Duration(milliseconds: 150);
  Offset? target;
  Offset contentSlide = Offset.zero;
  TipGroupPicker? outgoing;
  bool animateTarget = false;
  double headerBottom = 0;
  double? openingX;
  double? timelineTop;
  Size? measuredSize;
  int navigation = -1;
  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(measure);
  }

  @override
  void didUpdateWidget(covariant TipGroupPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.expanded &&
        widget.groupData.activeRow != oldWidget.groupData.activeRow) {
      // Keep the existing group until the target slot has been measured, so
      // the position and its new contents can start moving in the same frame.
      outgoing ??= oldWidget;
    }
  }

  @override
  void dispose() {
    widget.scroll.removeListener(measure);
    super.dispose();
  }

  // Read the actual slot after layout. Adding adjustment sliders, rotating or
  // scrolling the strip can move it independently of the canvas.
  void measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final root = context.findRenderObject() as RenderBox;
      final slot =
          widget.anchor.currentContext?.findRenderObject() as RenderBox?;
      final strip =
          widget.strip.currentContext?.findRenderObject() as RenderBox?;
      Offset? next;
      if (slot != null && strip != null && slot.hasSize && strip.hasSize) {
        final center = slot.localToGlobal(slot.size.center(Offset.zero));
        if (widget.expanded ||
            strip.size.contains(strip.globalToLocal(center))) {
          final dock = widget.anchor.currentContext!
              .findAncestorWidgetOfExactType<CanvasDock>();
          final extra = dock?.adjustments == null
              ? 0.0
              : CanvasDock.adjustmentWidth;
          final raw = strip.globalToLocal(center);
          final p = root.globalToLocal(
            strip.localToGlobal(
              Offset(
                raw.dx.clamp(0, strip.size.width),
                raw.dy.clamp(0, strip.size.height),
              ),
            ),
          );
          final edge = root.globalToLocal(
            strip.localToGlobal(
              widget.vertical
                  ? strip.size.centerRight(Offset.zero)
                  : strip.size.topCenter(Offset.zero),
            ),
          );
          next = widget.vertical
              ? Offset(edge.dx + extra + 8, p.dy)
              : Offset(p.dx, edge.dy - extra - 10);
        }
      }
      Rect? boundsOf(GlobalKey? key) {
        final box = key?.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize) return null;
        return MatrixUtils.transformRect(
          box.getTransformTo(root),
          Offset.zero & box.size,
        );
      }

      var top = boundsOf(widget.header)?.bottom ?? 0.0;
      double? bottom;
      final timeline = boundsOf(widget.timeline);
      if (timeline != null) {
        if (timeline.center.dy < root.size.height / 2) {
          top = math.max(top, timeline.bottom);
        } else {
          bottom = timeline.top;
        }
      }
      if (widget.expanded) next ??= target;
      if (next != target ||
          headerBottom != top ||
          timelineTop != bottom ||
          measuredSize != root.size ||
          navigation != widget.navigation ||
          outgoing != null) {
        setState(() {
          if (outgoing != null || next != target) {
            animateTarget = outgoing != null && next != null && target != null;
            if (animateTarget) {
              final delta = next! - target!;
              final direction = widget.vertical ? delta.dy : delta.dx;
              final distance = direction.sign * 10;
              final slide = widget.vertical
                  ? Offset(0, distance)
                  : Offset(distance, 0);
              contentSlide = switch (widget.turns % 4) {
                1 => Offset(slide.dy, -slide.dx),
                2 => -slide,
                3 => Offset(-slide.dy, slide.dx),
                _ => slide,
              };
            } else {
              contentSlide = Offset.zero;
            }
          }
          outgoing = null;
          if (measuredSize != root.size) openingX = null;
          measuredSize = root.size;
          navigation = widget.navigation;
          target = next;
          headerBottom = top;
          timelineTop = bottom;
          if (widget.expanded) openingX ??= next?.dx;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    measure();
    final destination = target;
    if (destination == null) return const SizedBox.expand();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<Offset>(
      tween: Tween(begin: destination, end: destination),
      duration: !reduceMotion && animateTarget
          ? _switchDuration
          : Duration.zero,
      curve: Curves.easeOutCubic,
      builder: (context, p, _) => anchoredTipPanel(
        p: p,
        vertical: widget.vertical,
        turns: widget.turns,
        expanded: widget.expanded,
        headerBottom: headerBottom,
        timelineTop: timelineTop,
        openingX: openingX,
        panelKey: widget.panel,
        content: (wide, size, panel, rowTop, infoAbove) => wide
            ? ExpandedTipGroups(
                data: widget.groupData,
                active: widget.active,
                revision: widget.revision,
                navigation: navigation,
                infoAbove: infoAbove,
                viewport: size,
                rowTop: rowTop,
                compact: panel,
              )
            : IgnorePointer(
                ignoring: outgoing != null,
                child: compactGroup(),
              ),
      ),
    );
  }

  Widget compactGroup() {
    final picker = outgoing ?? widget;
    return CompactTipPopup(
      group: picker.groupData.activeRow,
      name: picker.name,
      tips: picker.tips,
      page: picker.page,
      active: picker.active,
      names: picker.groupData.names,
      onSelect: picker.onSelect,
      onPage: picker.onPage,
      revision: picker.revision,
      onRename: picker.groupData.named
          ? (next) => picker.groupData.rename(picker.name, next)
          : null,
      expand: picker.groupData.toggle,
      contentSlide: contentSlide,
    );
  }
}

/// Shared compact chooser. Editors supply only the eligible recipes and
/// commands to apply a choice, persist edits or open the full library.
class CompactTipPopup extends StatelessWidget {
  const CompactTipPopup({
    super.key,
    required this.group,
    required this.name,
    required this.tips,
    required this.page,
    required this.active,
    required this.names,
    required this.onSelect,
    required this.onPage,
    required this.revision,
    required this.onRename,
    required this.expand,
    this.contentSlide = Offset.zero,
  });
  final String group, name, active;
  final List<LibraryBrush> tips;
  final int page, revision;
  final bool names;
  final ValueChanged<LibraryBrush> onSelect;
  final ValueChanged<int> onPage;
  final ValueChanged<String>? onRename;
  final VoidCallback expand;
  final Offset contentSlide;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final pages = CompactTipPages(
      key: ValueKey(group),
      tips: tips,
      page: page,
      active: active,
      names: names,
      onSelect: onSelect,
      onPage: onPage,
      revision: revision,
    );
    return Column(
      children: [
        CompactTipHeader(
          key: ValueKey('title-${group}'),
          name: name,
          onRename: onRename,
          expand: expand,
        ),
        Expanded(
          child: ClipRect(
            child: reduceMotion
                ? pages
                : AnimatedSwitcher(
                    duration: _TipGroupPickerState._switchDuration,
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [
                        for (final child in [...previous, ?current])
                          IgnorePointer(
                            key: child.key,
                            ignoring: child != current,
                            child: ExcludeSemantics(
                              excluding: child != current,
                              child: child,
                            ),
                          ),
                      ],
                    ),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: AnimatedBuilder(
                        animation: animation,
                        child: child,
                        builder: (context, child) => Transform.translate(
                          offset:
                              contentSlide *
                              (1 - animation.value) *
                              (animation.status == AnimationStatus.reverse
                                  ? -1
                                  : 1),
                          child: child,
                        ),
                      ),
                    ),
                    child: pages,
                  ),
          ),
        ),
      ],
    );
  }
}

class CompactTipHeader extends StatefulWidget {
  const CompactTipHeader({
    super.key,
    required this.name,
    required this.expand,
    this.onRename,
  });
  final String name;
  final VoidCallback expand;
  final ValueChanged<String>? onRename;
  @override
  State<CompactTipHeader> createState() => _CompactTipHeaderState();
}

class _CompactTipHeaderState extends State<CompactTipHeader> {
  String? rename;
  @override
  Widget build(BuildContext context) {
    void saveName() {
      try {
        widget.onRename!(rename!.trim());
        setState(() => rename = null);
      } on FormatException catch (e) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }

    return SizedBox(
      height: 44,
      child: Row(
        children: [
          const SizedBox(width: 14),
          if (rename != null) ...[
            Expanded(
              child: TextFormField(
                autofocus: true,
                initialValue: widget.name,
                maxLength: 80,
                decoration: const InputDecoration(counterText: ''),
                onChanged: (v) => rename = v,
                onFieldSubmitted: (_) => saveName(),
              ),
            ),
            IconButton(
              tooltip: 'Cancel',
              icon: const TipIcon(Icons.close),
              onPressed: () => setState(() => rename = null),
            ),
            IconButton(
              tooltip: 'Save',
              icon: const TipIcon(Icons.check),
              onPressed: saveName,
            ),
          ] else ...[
            Expanded(
              child: InkWell(
                onTap: widget.onRename == null
                    ? null
                    : () => setState(() => rename = widget.name),
                child: Text(
                  widget.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Open tip library',
              color: Colors.white,
              icon: const TipIcon(Icons.chevron_right),
              onPressed: widget.expand,
            ),
          ],
        ],
      ),
    );
  }
}

/// Both docks resolve a slot in overlay coordinates. All safe-area,
/// sizing, pointer and Material placement rules live here.
Widget anchoredTipPanel({
  required Offset p,
  required bool vertical,
  int turns = 0,
  bool expanded = false,
  double headerBottom = 0,
  double? timelineTop,
  double? openingX,
  Key? panelKey,
  required Widget Function(bool, Size, Size, double, bool) content,
}) => LayoutBuilder(
        builder: (context, bounds) {
          final safe = MediaQuery.paddingOf(context);
          final inset = math.max(safe.top, headerBottom);
          final limit = math.min(
            vertical ? bounds.maxHeight - safe.bottom : p.dy - 5,
            (timelineTop ?? double.infinity) - (vertical ? 0 : 10),
          );
          final available = Size(
            bounds.maxWidth -
                safe.right -
                (vertical ? p.dx + 10 : safe.left) -
                8,
            limit - inset - 8,
          );
          final rotated = turns.isOdd;
          final space = rotated ? available.flipped : available;
          if (space.height < 100 || space.width < 144)
            return const SizedBox.shrink();
          final panel = Size(
            math.min(compactTipSize.width, space.width),
            math.min(compactTipSize.height, space.height),
          );
          final compact = rotated ? panel.flipped : panel;
          final wide = expanded;
          final x = vertical
              ? p.dx + 9
              : ((openingX ?? p.dx) - compact.width / 2)
                    .clamp(
                      safe.left + 4,
                      bounds.maxWidth - safe.right - compact.width - 4,
                    )
                    .toDouble();
          final size = !wide
              ? compact
              : Size(
                  math.min(
                    bounds.maxWidth - safe.right - 4 - x,
                    rotated ? available.width : panel.width * 2 - 14,
                  ),
                  available.height,
                );
          final top = inset + 4;
          final gap = rotated
              ? 0.0
              : math.min(
                  48.0,
                  math.max(0.0, (available.height - compact.height) / 2),
                );
          final compactY = vertical
              ? (p.dy - compact.height / 2)
                    .clamp(
                      top + gap,
                      top + available.height - compact.height - gap,
                    )
                    .toDouble()
              : limit - 4 - compact.height;
          final y = wide ? top : compactY;
          final infoAbove = !vertical && !rotated;
          final rowTop = rotated
              ? 0.0
              : math.max(0.0, compactY - y - (infoAbove ? 96 : 48));
          return Stack(
            children: [
              Positioned(
                left: x,
                top: y,
                width: size.width,
                height: size.height,
                child: CustomPaint(
                  foregroundPainter: _Pointer(p - Offset(x, y), vertical),
                  child: RotatedBox(
                    quarterTurns: turns,
                    child: tipPanelSurface(
                      key: panelKey,
                      child: content(wide, size, panel, rowTop, infoAbove),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );

const compactTipSize = Size(262, 164);

Material tipPanelSurface({Key? key, required Widget child}) => Material(
  key: key,
  color: const Color(0xff303136),
  elevation: 4,
  shadowColor: const Color(0x55000000),
  borderRadius: BorderRadius.circular(15),
  clipBehavior: Clip.antiAlias,
  child: child,
);

/// Shared six-tip selector. The host supplies eligible recipes and owns edits.
class CompactTipPages extends StatefulWidget {
  const CompactTipPages({super.key, required this.tips, required this.active,
    required this.names, required this.onSelect, required this.page,
    required this.onPage, required this.revision});
  final List<LibraryBrush> tips;
  final String active;
  final bool names;
  final int page;
  final ValueChanged<int> onPage;
  final ValueChanged<LibraryBrush> onSelect;
  final int revision;
  @override
  State<CompactTipPages> createState() => _CompactTipPagesState();
}

class _CompactTipPagesState extends State<CompactTipPages> {
  int get count => (widget.tips.length + 5) ~/ 6;
  late final pages = PageController(
    initialPage: math.min(count - 1, widget.page),
    keepPage: false,
  );

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(
      dragDevices: PointerDeviceKind.values.toSet(),
      scrollbars: false,
    ),
    child: PageView.builder(
      controller: pages,
      itemCount: count,
      onPageChanged: widget.onPage,
      itemBuilder: (_, page) => Padding(
        padding: const EdgeInsets.fromLTRB(7, 0, 7, 7),
        child: Column(
          children: [
            for (int row = 0; row < 2; row++)
              Expanded(
                child: Row(
                  children: [
                    for (int col = 0; col < 3; col++)
                      Expanded(child: cell(page * 6 + row * 3 + col)),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget cell(int i) {
    if (i >= widget.tips.length) return const SizedBox.shrink();
    final brush = widget.tips[i];
    final selected = brush.id == widget.active;
    return Tooltip(
      message: brush.name,
      excludeFromSemantics: true,
      triggerMode: TooltipTriggerMode.manual,
      child: Semantics(
        label: brush.name,
        button: true,
        selected: selected,
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Material(
            color: const Color(0xff212227),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: selected
                  ? const BorderSide(color: canvasAccent, width: 2)
                  : BorderSide.none,
            ),
            child: InkWell(
              key: ValueKey('group-tip-${brush.id}'),
              onTap: () => widget.onSelect(brush),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: widget.names
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(child: BrushSpecimen(brush: brush, height: 23, revision: widget.revision)),
                            Flexible(
                              child: ExcludeSemantics(
                                child: SizedBox(
                                  height: 18,
                                  child: _RunningLabel(brush.name, selected),
                                ),
                              ),
                            ),
                          ],
                        )
                      : BrushSpecimen(brush: brush, height: 28, revision: widget.revision),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Pointer extends CustomPainter {
  const _Pointer(this.tip, this.vertical);
  final Offset tip;
  final bool vertical;
  @override
  void paint(Canvas canvas, Size size) {
    final base = vertical
        ? Offset(3, tip.dy.clamp(20.0, size.height - 20))
        : Offset(tip.dx.clamp(20.0, size.width - 20), size.height - 3);
    final half = vertical ? const Offset(0, 9) : const Offset(9, 0);
    final a = base - half, b = base + half;
    canvas.drawPath(
      Path()
        ..moveTo(vertical ? -9 : base.dx, vertical ? base.dy : size.height + 9)
        ..lineTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..close(),
      Paint()..color = const Color(0xff303136),
    );
  }

  @override
  bool shouldRepaint(_Pointer old) =>
      old.tip != tip || old.vertical != vertical;
}
