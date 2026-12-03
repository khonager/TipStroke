import 'dart:math' as math;
import 'package:flutter/rendering.dart';

/// Place each successive drawing in the shortest column. The reading order
/// (top to bottom, then across) follows the user's saved gallery order.
class GalleryMasonryDelegate extends SliverGridDelegate {
  GalleryMasonryDelegate(this.columns, this.gap, this.caption, this.ratios);
  factory GalleryMasonryDelegate.forViewport(
    BoxConstraints bounds, {
    required int preferredWidth,
    required double scaledCaption,
    required Iterable<double> artworkRatios,
    double extraCaption = 0,
  }) {
    final gap = bounds.maxWidth < 600 || bounds.maxHeight < 500 ? 8.0 : 16.0;
    final columns = math.max(
      1,
      ((bounds.maxWidth - gap) / (preferredWidth + gap)).floor(),
    );
    return GalleryMasonryDelegate(
      columns,
      gap,
      math.max(48.0, scaledCaption + 6) + extraCaption,
      [for (final ratio in artworkRatios) ratio.clamp(.5, 3.2).toDouble()],
    );
  }

  double cardWidth(double outerWidth) =>
      (outerWidth - (columns + 1) * gap) / columns;
  final int columns;
  final double gap, caption;
  final List<double> ratios;

  (double, AxisDirection)? _lastConstraints;
  SliverGridLayout? _cached;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final key = (constraints.crossAxisExtent, constraints.crossAxisDirection);
    if (_lastConstraints == key) return _cached!;
    final width = (constraints.crossAxisExtent - (columns - 1) * gap) / columns;
    final next = List<double>.filled(columns, 0);
    final tiles = <SliverGridGeometry>[], ends = <double>[];
    final reverse = axisDirectionIsReversed(constraints.crossAxisDirection);
    for (final ratio in ratios) {
      var column = 0;
      for (var c = 1; c < columns; c++) {
        if (next[c] < next[column]) column = c;
      }
      final height = width / ratio + caption;
      final top = next[column];
      tiles.add(
        SliverGridGeometry(
          scrollOffset: top,
          crossAxisOffset:
              (reverse ? columns - 1 - column : column) * (width + gap),
          mainAxisExtent: height,
          crossAxisExtent: width,
        ),
      );
      next[column] = top + height + gap;
      ends.add(math.max(ends.isEmpty ? 0.0 : ends.last, top + height));
    }
    _lastConstraints = key;
    return _cached = _GalleryLayout(tiles, ends);
  }

  @override
  bool shouldRelayout(GalleryMasonryDelegate old) => old != this;
}

class _GalleryLayout extends SliverGridLayout {
  _GalleryLayout(this.tiles, this.ends);
  final List<SliverGridGeometry> tiles;
  // A tall item may remain on screen after several shorter neighbors finish.
  final List<double> ends;

  int _firstWhere(bool Function(int) matches) {
    var low = 0, high = tiles.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (matches(mid)) {
        high = mid;
      } else {
        low = mid + 1;
      }
    }
    return low;
  }

  @override
  int getMinChildIndexForScrollOffset(double offset) => math.min(
    _firstWhere((i) => ends[i] > offset),
    math.max(0, tiles.length - 1),
  );
  @override
  int getMaxChildIndexForScrollOffset(double offset) =>
      math.max(0, _firstWhere((i) => tiles[i].scrollOffset >= offset) - 1);
  @override
  SliverGridGeometry getGeometryForChildIndex(int index) => index < tiles.length
      ? tiles[index]
      : SliverGridGeometry(
          scrollOffset: ends.isEmpty ? 0 : ends.last,
          crossAxisOffset: 0,
          mainAxisExtent: 0,
          crossAxisExtent: 0,
        );
  @override
  double computeMaxScrollOffset(int childCount) =>
      childCount == 0 ? 0 : ends[childCount - 1];
}
