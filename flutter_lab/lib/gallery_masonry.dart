import 'dart:math' as math;
import 'package:flutter/rendering.dart';

/// Place each successive drawing in the shortest column. The reading order
/// (top to bottom, then across) follows the user's saved gallery order.
class GalleryMasonryDelegate extends SliverGridDelegate {
  GalleryMasonryDelegate._({
    required this.columns,
    required this.cardWidth,
    required this.gap,
    required this.caption,
    required this.ratios,
    required this.previewSize,
  });

  factory GalleryMasonryDelegate.forViewport(
    BoxConstraints bounds, {
    required int preferredWidth,
    required double scaledCaption,
    required Iterable<double> artworkRatios,
    double? previewSize,
    bool requireCaption = false,
    double extraCaption = 0,
  }) {
    final width = bounds.maxWidth;
    final usualGap = width < 600 || bounds.maxHeight < 500 ? 8.0 : 16.0;
    final fullCaption = math.max(48.0, scaledCaption + 6) + extraCaption;
    final ratios = [for (final ratio in artworkRatios) ratio.clamp(.5, 3.2)];
    int columnsFor(double cardWidth, double gap) => cardWidth <= 0
        ? 1
        : math.max(1, ((width - gap) / (cardWidth + gap)).floor());
    double gapFor(double cardWidth) => math.min(usualGap, cardWidth * .09);
    double captionFor(double cardWidth) =>
        requireCaption || cardWidth >= 112 ? fullCaption : 0;

    final legacyColumns = columnsFor(preferredWidth.toDouble(), usualGap);
    final legacyWidth = math.max(
      0.0,
      (width - (legacyColumns + 1) * usualGap) / legacyColumns,
    );
    var smallest = 0.0;
    if (requireCaption) {
      smallest = math.min(width, 128);
    } else if (ratios.isNotEmpty) {
      final tallestRatio = ratios.reduce(math.min);
      var upper = math.min(legacyWidth, width / 2);
      // The shortest-column placement can never exceed this many rows of
      // tallest cards. Use that bound to fit even a mixed-aspect gallery.
      for (var i = 0; i < 20; i++) {
        final candidate = (smallest + upper) / 2;
        final gap = gapFor(candidate);
        final columns = columnsFor(candidate, gap);
        final rows = (ratios.length + columns - 1) ~/ columns;
        final height =
            rows * (candidate / tallestRatio + captionFor(candidate) + gap) +
            gap;
        if (height <= bounds.maxHeight) {
          smallest = candidate;
        } else {
          upper = candidate;
        }
      }
    }

    final range = width - smallest;
    final size =
        previewSize ??
        (range > 0
            ? math.sqrt(((legacyWidth - smallest) / range).clamp(0, 1))
            : 0.0);
    final cardWidth = previewSize == null
        ? legacyWidth
        : size == 1
        ? width
        : smallest + range * size * size;
    final gap = previewSize == null ? usualGap : gapFor(cardWidth);
    return GalleryMasonryDelegate._(
      columns: previewSize == null ? legacyColumns : columnsFor(cardWidth, gap),
      cardWidth: cardWidth,
      gap: gap,
      caption: previewSize == null ? fullCaption : captionFor(cardWidth),
      ratios: ratios,
      previewSize: size,
    );
  }

  final int columns;
  final double cardWidth, gap, caption, previewSize;
  final List<double> ratios;

  (double, AxisDirection)? _lastConstraints;
  SliverGridLayout? _cached;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final key = (constraints.crossAxisExtent, constraints.crossAxisDirection);
    if (_lastConstraints == key) return _cached!;
    final width = cardWidth;
    final leading = math.max(
      0.0,
      (constraints.crossAxisExtent - columns * width - (columns - 1) * gap) / 2,
    );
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
              leading +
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
