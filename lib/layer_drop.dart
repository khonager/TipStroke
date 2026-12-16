import 'dart:ui';

typedef LayerDropRow = ({
  String id,
  String? group,
  Rect? bounds,
  Rect? thumbnail,
});

typedef LayerDropTarget = ({String id, bool above, double? lineY});

/// Rows are in visual order (frontmost first). The thumbnail column groups
/// and its gaps have no drop target.
LayerDropTarget? locateLayerDrop(
  List<LayerDropRow> rows,
  String source,
  Offset point,
  Rect viewport,
) {
  final from = rows.indexWhere((row) => row.id == source);
  if (from < 0 || !point.isFinite || !viewport.contains(point)) return null;
  final group = rows[from].group;
  double? thumbnailRight;
  for (final row in rows) {
    final thumb = row.thumbnail;
    if (thumb == null) continue;
    if (thumbnailRight == null || thumb.right > thumbnailRight) {
      thumbnailRight = thumb.right;
    }
  }
  if (thumbnailRight != null && point.dx <= thumbnailRight) {
    for (final row in rows) {
      if (row.id != source &&
          (group == null || group != row.group) &&
          row.thumbnail?.contains(point) == true) {
        return (id: row.id, above: true, lineY: null);
      }
    }
    return null;
  }
  double? y;
  int? boundary;
  for (var i = 0; i <= rows.length; i++) {
    final before = i == 0 ? null : rows[i - 1];
    final after = i == rows.length ? null : rows[i];
    if (before?.group != null &&
        before!.group == after?.group &&
        before.group != group) {
      continue;
    }
    final bottom = before?.bounds?.bottom, top = after?.bounds?.top;
    final line = bottom != null && top != null
        ? (bottom + top) / 2
        : bottom ?? top;
    if (line == null || line < viewport.top || line > viewport.bottom) continue;
    if (y == null || (line - point.dy).abs() < (y - point.dy).abs()) {
      y = line;
      boundary = i;
    }
  }
  if (boundary == null || boundary - (from < boundary ? 1 : 0) == from) {
    return null;
  }
  final above = boundary <= from;
  return (id: rows[above ? boundary : boundary - 1].id, above: above, lineY: y);
}
