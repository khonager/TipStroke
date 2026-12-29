import 'dart:ui';

typedef LayerDropRow = ({
  String id,
  String? group,
  Rect? bounds,
  Rect? thumbnail,
  Rect? heading,
});

typedef LayerDropTarget = ({
  String id,
  bool above,
  bool inside,
  double? lineY,
  Rect? highlight,
});

// Rows run front to back. Keep the two sides of a group boundary distinct:
// the heading belongs to the stack, the member rows to the folder.
LayerDropTarget? locateLayerDrop(
  List<LayerDropRow> rows,
  String source,
  Offset point,
  Rect viewport, {
  bool wholeGroup = false,
  Set<String> moving = const {},
}) {
  final from = rows.indexWhere((row) => row.id == source);
  if (from < 0 || !point.isFinite || !viewport.contains(point)) return null;
  final group = rows[from].group;
  final block = moving.length > 1;
  LayerDropTarget? best;
  void line(LayerDropRow row, bool above, double y, {bool inside = false}) {
    if (y < viewport.top || y > viewport.bottom) return;
    if (best != null) {
      final current = (best!.lineY! - point.dy).abs();
      final distance = (y - point.dy).abs();
      // Adjacent rows share a boundary. Prefer the stationary anchor.
      if (current < distance ||
          current == distance &&
              !(block &&
                  moving.contains(best!.id) &&
                  !moving.contains(row.id))) {
        return;
      }
    }
    best = (
      id: row.id,
      above: above,
      inside: inside,
      lineY: y,
      highlight: null,
    );
  }

  for (var i = 0; i < rows.length; i++) {
    final row = rows[i], bounds = row.bounds;
    if (bounds == null || bounds.isEmpty) continue;
    final heading = row.heading, thumb = row.thumbnail;
    final grouped = row.group != null;
    final first = !grouped || i == 0 || rows[i - 1].group != row.group;
    final last =
        !grouped || i == rows.length - 1 || rows[i + 1].group != row.group;
    if (first) line(row, true, bounds.top);
    if (!wholeGroup &&
        grouped &&
        !moving.contains(row.id) &&
        heading != null &&
        heading.contains(point) &&
        point.dy > heading.top + 9 &&
        point.dy < heading.bottom - 6 &&
        row.group != group) {
      return (
        id: row.id,
        above: true,
        inside: true,
        lineY: null,
        highlight: heading,
      );
    }
    if (!wholeGroup && thumb != null) {
      final member = Rect.fromLTRB(
        bounds.left,
        thumb.top,
        bounds.right,
        thumb.bottom,
      );
      if (row.id != source &&
          !moving.contains(row.id) &&
          (!grouped || group != row.group) &&
          (thumb.contains(point) ||
              (grouped &&
                  member.contains(point) &&
                  (point.dy - thumb.center.dy).abs() <= 14))) {
        return (
          id: row.id,
          above: true,
          inside: true,
          lineY: null,
          highlight: grouped ? member : thumb,
        );
      }
      if (grouped) {
        line(row, true, heading?.bottom ?? bounds.top, inside: true);
        // The last few pixels below the last member leave the group.
        line(row, false, bounds.bottom - (last ? 10 : 0), inside: true);
      }
    }
    if (last || (heading != null && thumb == null))
      line(row, false, bounds.bottom);
  }
  final target = best;
  if (target == null) return null;
  final dest = rows.indexWhere((r) => r.id == target.id);
  if (block) {
    if (!moving.contains(target.id)) return target;
    // A selected row can already occupy the end of the stack. Resolve
    // that outside edge against the first row that will stay behind.
    if (target.inside) return null;
    final edge = target.above
        ? dest == 0
        : dest == rows.length - 1 ||
              (rows[dest].heading != null &&
                  rows[dest].thumbnail == null &&
                  rows.last.group == rows[dest].group);
    if (!edge) return null;
    final stationary = (target.above ? rows : rows.reversed).where(
      (row) => !moving.contains(row.id),
    );
    if (stationary.isEmpty) return null;
    return (
      id: stationary.first.id,
      above: target.above,
      inside: false,
      lineY: target.lineY,
      highlight: null,
    );
  }
  if (wholeGroup && rows[dest].group == group) return null;
  if (target.inside && rows[dest].group == group && dest == from) return null;
  if (!target.inside &&
      group == null &&
      (dest == from ||
          dest + (target.above ? 0 : 1) == from ||
          dest + (target.above ? 0 : 1) == from + 1))
    return null;
  return target;
}
