import 'dart:math' as math;
import 'package:flutter/rendering.dart';

/// A short pile resists nearly all motion. Taller piles bend progressively
/// more, with a bounded response even during a very fast fling.
double stackDeflection(int count, double displacement) {
  if (count < 2) return 0;
  final threshold = 66 / math.pow(count - 1, 1.8);
  final excess = math.max(0.0, displacement.abs() - threshold);
  final flexibility = 1 - math.exp(-(count - 1) / 10);
  return displacement.sign * flexibility * (1 - math.exp(-excess / 32));
}

enum GalleryCaptionLevel { none, name, compact, full }

/// Place each successive drawing in the shortest column. The reading order
/// (top to bottom, then across) follows the user's saved gallery order.
class GalleryMasonryDelegate extends SliverGridDelegate {
  GalleryMasonryDelegate._({
    required List<double> widths,
    required this.gap,
    required this.headers,
    required this.headerHeight,
    required this.caption,
    required this.stackCaption,
    required this.captionLevel,
    required this.stackCaptionLevel,
    required this.stackIndices,
    required this.ratios,
    required this.previewSize,
  }) : _widths = widths;

  factory GalleryMasonryDelegate.forViewport(
    BoxConstraints bounds, {
    required int preferredWidth,
    required double scaledCaption,
    required Iterable<double> artworkRatios,
    Set<int> headers = const {},
    double? previewSize,
    bool requireCaption = false,
    bool imagesOnly = false,
    double extraCaption = 0,
    Set<int> stackIndices = const {},
  }) {
    final width = bounds.maxWidth;
    final usualGap = width < 600 || bounds.maxHeight < 500 ? 8.0 : 16.0;
    final fullCaption = imagesOnly ? 0.0 : math.max(48.0, scaledCaption + 6) + extraCaption;
    final ratios = [for (final ratio in artworkRatios) ratio.clamp(.5, 3.2)];
    int columnsFor(double cardWidth, double gap) => cardWidth <= 0
        ? 1
        : math.max(1, ((width - gap) / (cardWidth + gap)).floor());
    double gapFor(double cardWidth) => math.min(usualGap, cardWidth * .09);
    GalleryCaptionLevel levelFor(double cardWidth, bool stack) {
      if (imagesOnly) return GalleryCaptionLevel.none;
      if (requireCaption || cardWidth >= 112) return GalleryCaptionLevel.full;
      if (cardWidth >= 84) return GalleryCaptionLevel.compact;
      if (cardWidth >= 60 || stack && cardWidth >= 40) {
        return GalleryCaptionLevel.name;
      }
      return GalleryCaptionLevel.none;
    }

    double captionFor(double cardWidth, bool stack) =>
        switch (levelFor(cardWidth, stack)) {
          GalleryCaptionLevel.full => fullCaption,
          GalleryCaptionLevel.compact => math.max(32.0, scaledCaption * .87),
          GalleryCaptionLevel.name => math.max(17.0, scaledCaption * .53),
          GalleryCaptionLevel.none => 0.0,
        };

    final legacyColumns = columnsFor(preferredWidth.toDouble(), usualGap);
    final legacyWidth = math.max(
      0.0,
      (width - (legacyColumns + 1) * usualGap) / legacyColumns,
    );
    // Solve n * width + (n + 1) * gapFor(width) == viewport width.
    double equalWidth(int n) =>
        math.max((width - (n + 1) * usualGap) / n, width / (n + .09 * (n + 1)));

    var smallest = 0.0;
    if (requireCaption) {
      smallest = math.min(width, 128);
    } else if (ratios.isNotEmpty && bounds.maxHeight > 0) {
      final tallestRatio = ratios.reduce(math.min);
      bool fits(int n) {
        final w = equalWidth(n);
        final gap = gapFor(w);
        final rows = (ratios.length + n - 1) ~/ n;
        return rows * (w / tallestRatio + captionFor(w, stackIndices.isNotEmpty) + gap) + gap <=
            bounds.maxHeight;
      }

      // Start the zoom range at a complete set of equal-width columns, so
      // filling the last strip never pushes the overview below the fold.
      // A collapsed window should never allocate more than one column
      // per logical pixel.
      var low = math.min(ratios.length, math.max(2, legacyColumns));
      var high = math.max(low, width.ceil());
      while (low < high) {
        final mid = (low + high) ~/ 2;
        if (fits(mid)) {
          high = mid;
        } else {
          low = mid + 1;
        }
      }
      smallest = equalWidth(low);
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
    final inset = math.min(gap, (width - cardWidth) / 2);
    final available = math.max(0.0, width - 2 * inset);
    final pitch = cardWidth + gap;
    final count = pitch > 0 ? (available + gap) / pitch : 1.0;
    final requested = previewSize == null
        ? legacyColumns
        : requireCaption
        ? columnsFor(cardWidth, gap)
        : math.max(1, count.round());
    // A short stack has no drawings to occupy extra columns. Only Fit all
    // may need narrower cards to fit a tall drawing in a short viewport.
    final columns = ratios.isEmpty || previewSize == 0
        ? requested
        : math.min(requested, ratios.length);
    final content = math.max(0.0, available - (columns - 1) * gap);
    final widths = List<double>.filled(columns, content / columns);
    if (previewSize != null &&
        !requireCaption &&
        columns > 1 &&
        columns == requested &&
        (count - columns).abs() > 1e-8) {
      // Keep the leading cards at the requested size. The trailing column
      // grows into the spare space, then splits into two at the midpoint.
      // Newly split columns share the remainder to avoid a thin sliver.
      final trailing = count < columns && columns > 2 ? 2 : 1;
      final fixed = columns - trailing;
      widths.fillRange(0, fixed, cardWidth);
      widths.fillRange(
        fixed,
        columns,
        (content - fixed * cardWidth) / trailing,
      );
    }
    final labelWidth = previewSize == null ? double.infinity : widths.reduce(math.min);
    return GalleryMasonryDelegate._(
      widths: widths,
      headers: headers,
      headerHeight: math.max(36, scaledCaption),
      gap: gap,
      caption: captionFor(labelWidth, false),
      stackCaption: captionFor(labelWidth, true),
      captionLevel: levelFor(labelWidth, false),
      stackCaptionLevel: levelFor(labelWidth, true),
      stackIndices: Set.unmodifiable(stackIndices),
      ratios: ratios,
      previewSize: size,
    );
  }

  final Set<int> headers;
  final double headerHeight;
  final List<double> _widths;
  int get columns => _widths.length;
  double get widestCard => _widths.reduce(math.max);
  final double gap, caption, stackCaption, previewSize;
  final GalleryCaptionLevel captionLevel, stackCaptionLevel;
  final Set<int> stackIndices;
  double captionAt(int index) => stackIndices.contains(index) ? stackCaption : caption;
  GalleryCaptionLevel captionLevelAt(int index) => stackIndices.contains(index)
      ? stackCaptionLevel : captionLevel;
  final List<double> ratios;

  (double, AxisDirection)? _lastConstraints;
  SliverGridLayout? _cached;

  ({int index, double fraction, double y})? anchorAt(Offset focus, double scroll) {
    final layout = _cached;
    if (layout == null || ratios.isEmpty) return null;
    final y = scroll + focus.dy - gap;
    final start = layout.getMinChildIndexForScrollOffset(y);
    var index = start;
    for (var i = start; i < ratios.length; i++) {
      final tile = layout.getGeometryForChildIndex(i);
      if (tile.scrollOffset > y + gap) break;
      if (focus.dx >= tile.crossAxisOffset - gap / 2 &&
          focus.dx <= tile.crossAxisOffset + tile.crossAxisExtent + gap / 2) {
        index = i;
      }
    }
    final tile = layout.getGeometryForChildIndex(index);
    return (index: index, fraction: (y - tile.scrollOffset) / tile.mainAxisExtent, y: focus.dy);
  }

  Rect tileBounds(int index, double scroll) {
    final tile = _cached!.getGeometryForChildIndex(index);
    return Rect.fromLTWH(tile.crossAxisOffset, gap + tile.scrollOffset - scroll,
        tile.crossAxisExtent, tile.mainAxisExtent);
  }

  // Bounds in the cover's local coordinates. Restrict the search to the
  // masonry rows touched by the spill, independent of gallery length.
  Iterable<Rect> neighbors(int index, Rect area) sync* {
    final layout = _cached!;
    final origin = tileBounds(index, 0).topLeft;
    final first = layout.getMinChildIndexForScrollOffset(
      origin.dy + area.top - gap,
    );
    final last = layout.getMaxChildIndexForScrollOffset(
      origin.dy + area.bottom - gap,
    );
    for (var i = first; i <= last; i++) {
      if (i == index) continue;
      final rect = tileBounds(i, 0).shift(-origin);
      if (rect.overlaps(area)) yield rect;
    }
  }

  double? offsetFor(({int index, double fraction, double y}) anchor) {
    if (anchor.index >= ratios.length) return null;
    final tile = _cached?.getGeometryForChildIndex(anchor.index);
    if (tile == null) return null;
    return gap + tile.scrollOffset + anchor.fraction * tile.mainAxisExtent - anchor.y;
  }

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final key = (constraints.crossAxisExtent, constraints.crossAxisDirection);
    if (_lastConstraints == key) return _cached!;
    final leading =
        (constraints.crossAxisExtent -
            _widths.reduce((a, b) => a + b) -
            (columns - 1) * gap) /
        2;
    final offsets = <double>[];
    var x = leading;
    for (final width in _widths) {
      offsets.add(x);
      x += width + gap;
    }
    final next = List<double>.filled(columns, 0);
    final tiles = <SliverGridGeometry>[], ends = <double>[];
    final reverse = axisDirectionIsReversed(constraints.crossAxisDirection);
    for (final ratio in ratios) {
      if (headers.contains(tiles.length)) {
        final top = next.reduce(math.max);
        tiles.add(SliverGridGeometry(scrollOffset: top, crossAxisOffset: 0,
            mainAxisExtent: headerHeight, crossAxisExtent: constraints.crossAxisExtent));
        ends.add(top + headerHeight);
        next.fillRange(0, columns, top + headerHeight + gap);
        continue;
      }
      var column = 0;
      for (var c = 1; c < columns; c++) {
        if (next[c] < next[column]) column = c;
      }
      final width = _widths[column];
      final height = width / ratio + captionAt(tiles.length);
      final top = next[column];
      tiles.add(
        SliverGridGeometry(
          scrollOffset: top,
          crossAxisOffset: reverse
              ? constraints.crossAxisExtent - offsets[column] - width
              : offsets[column],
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
