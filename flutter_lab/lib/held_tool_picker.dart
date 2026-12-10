import 'dart:math' as math;
import 'editor_chrome.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

const heldTools = [
  (id: 'eraser', label: 'Eraser', icon: Icons.auto_fix_off),
  (id: 'smudge', label: 'Smudge', icon: Icons.blur_on),
  (id: 'lassoFill', label: 'Lasso fill', icon: Icons.gesture),
  (id: 'colorPush', label: 'Color push', icon: Icons.swipe_outlined),
  (id: 'colorize', label: 'Colorize mask', icon: Icons.palette_outlined),
  (id: 'filter', label: 'Blur & bloom', icon: Icons.flare),
  (id: 'aids', label: 'Brush aids', icon: Icons.architecture),
  (id: 'adjust', label: 'Adjust tip', icon: Icons.tune),
];

/// Tracks the contact that started on the eraser even as it crosses into
/// the overlay. A release outside the tool grid leaves the editor alone.
class HeldToolPicker extends StatefulWidget {
  const HeldToolPicker({
    super.key,
    required this.child,
    required this.vertical,
    required this.onChoose,
    required this.onStationaryHold,
  });
  final Widget child;
  final bool vertical;
  final ValueChanged<String> onChoose;
  final VoidCallback onStationaryHold;
  @override
  State<HeldToolPicker> createState() => _HeldToolPickerState();
}

class _HeldToolPickerState extends State<HeldToolPicker> {
  final cells = [for (final _ in heldTools) GlobalKey()];
  OverlayEntry? popup;
  int? hovered;
  bool slid = false;
  final contacts = <int>{};

  void closeOnSecondContact(PointerEvent event) {
    if (event is PointerDownEvent) close();
  }

  void close() {
    if (popup == null) return;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      closeOnSecondContact,
    );
    popup?.remove();
    popup?.dispose();
    popup = null;
    hovered = null;
  }

  void open() {
    if (contacts.length != 1 || popup != null) return;
    slid = false;
    final overlay = Overlay.of(context);
    final parent = overlay.context.findRenderObject() as RenderBox;
    final anchor = context.findRenderObject() as RenderBox;
    final rect =
        anchor.localToGlobal(Offset.zero, ancestor: parent) & anchor.size;
    final padding = MediaQuery.paddingOf(context);
    final bounds = Rect.fromLTRB(
      padding.left + 4,
      padding.top + 4,
      parent.size.width - padding.right - 4,
      parent.size.height - padding.bottom - 4,
    );
    if (bounds.width < 4 || bounds.height < 4) return;
    final caption = MediaQuery.textScalerOf(context).scale(13) * 1.5 + 6;
    final cell = math.min(
      48.0,
      math.min(bounds.width / 4, (bounds.height - caption) / 2),
    );
    if (cell < 1) return;
    final width = 4 * cell, height = caption + 2 * cell;
    final left = widget.vertical
        ? (rect.right + width <= bounds.right ? rect.right : rect.left - width)
        : rect.center.dx - width / 2;
    final top = widget.vertical
        ? rect.center.dy - height / 2
        : (rect.top - height >= bounds.top ? rect.top - height : rect.bottom);
    popup = OverlayEntry(
      builder: (_) => Positioned(
        left: left.clamp(
          bounds.left,
          math.max(bounds.left, bounds.right - width),
        ),
        top: top.clamp(
          bounds.top,
          math.max(bounds.top, bounds.bottom - height),
        ),
        width: width,
        child: IgnorePointer(
          child: Material(
            color: canvasControlSurface,
            elevation: 8,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: caption,
                  child: Center(
                    child: Text(
                      hovered == null
                          ? 'Drawing tools'
                          : heldTools[hovered!].label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                ),
                for (var row = 0; row < 2; row++)
                  Row(
                    children: [
                      for (var i = row * 4; i < (row + 1) * 4; i++)
                        SizedBox.square(
                          key: cells[i],
                          dimension: cell,
                          child: ColoredBox(
                            color: hovered == i
                                ? const Color(0xff834337)
                                : Colors.transparent,
                            child: Icon(
                              heldTools[i].icon,
                              color: Colors.white,
                              semanticLabel: heldTools[i].label,
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    overlay.insert(popup!);
    GestureBinding.instance.pointerRouter.addGlobalRoute(closeOnSecondContact);
  }

  int? hit(Offset global) {
    for (var i = 0; i < cells.length; i++) {
      final box = cells[i].currentContext?.findRenderObject() as RenderBox?;
      if (box != null &&
          box.hasSize &&
          (Offset.zero & box.size).contains(box.globalToLocal(global)))
        return i;
    }
    return null;
  }

  @override
  void dispose() {
    close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      contacts.add(event.pointer);
      if (contacts.length > 1) close();
    },
    onPointerUp: (event) => contacts.remove(event.pointer),
    onPointerCancel: (event) {
      contacts.remove(event.pointer);
      close();
    },
    child: GestureDetector(
      onLongPressStart: (_) => open(),
      onLongPressMoveUpdate: (details) {
        if (popup == null) return;
        if (details.offsetFromOrigin.distance > kTouchSlop) slid = true;
        final target = hit(details.globalPosition);
        if (hovered == target) return;
        hovered = target;
        popup?.markNeedsBuild();
      },
      onLongPressCancel: close,
      onLongPressEnd: (details) {
        if (popup == null) return;
        final target = hit(details.globalPosition);
        close();
        if (target != null) {
          widget.onChoose(heldTools[target].id);
        } else if (!slid) {
          widget.onStationaryHold();
        }
      },
      child: widget.child,
    ),
  );
}
