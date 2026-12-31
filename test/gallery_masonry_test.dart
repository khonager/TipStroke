import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_masonry.dart';

void main() {
  test('fractional preview sizes reflow edge to edge in both directions', () {
    for (final width in [360.0, 800.0]) {
      final ratios = List.generate(120, (i) => [.5, 1.5, 1.0, 2.0][i % 4]);
      for (final direction in [AxisDirection.right, AxisDirection.left]) {
        final constraints = SliverConstraints(
          axisDirection: AxisDirection.down,
          growthDirection: GrowthDirection.forward,
          userScrollDirection: ScrollDirection.idle,
          scrollOffset: 0,
          precedingScrollExtent: 0,
          overlap: 0,
          remainingPaintExtent: 740,
          crossAxisExtent: width,
          crossAxisDirection: direction,
          viewportMainAxisExtent: 740,
          remainingCacheExtent: 740,
          cacheOrigin: 0,
        );
        final mixed = <int>{};
        for (var step = 0; step <= 100; step++) {
          final grid = GalleryMasonryDelegate.forViewport(
            BoxConstraints.tight(Size(width, 740)),
            preferredWidth: 156,
            scaledCaption: 36,
            artworkRatios: ratios,
            previewSize: step / 100,
          );
          final layout = grid.getLayout(constraints);
          final row = List.generate(
            grid.columns,
            layout.getGeometryForChildIndex,
          )..sort((a, b) => a.crossAxisOffset.compareTo(b.crossAxisOffset));
          final inset = step == 100 ? 0 : grid.gap;
          expect(
            row.first.crossAxisOffset,
            inInclusiveRange(-1e-6, inset + 1e-6),
          );
          expect(
            row.last.crossAxisOffset + row.last.crossAxisExtent,
            closeTo(width - row.first.crossAxisOffset, 1e-6),
          );
          for (var i = 1; i < row.length; i++) {
            final prev = row[i - 1];
            expect(
              row[i].crossAxisOffset,
              closeTo(
                prev.crossAxisOffset + prev.crossAxisExtent + grid.gap,
                1e-6,
              ),
            );
            if ((row[i].crossAxisExtent - prev.crossAxisExtent).abs() > 1) {
              mixed.add(grid.columns);
            }
          }
          if (step == 0) {
            expect(
              layout.computeMaxScrollOffset(ratios.length) + 2 * grid.gap,
              lessThanOrEqualTo(740.0001),
            );
          }
          final bottoms = List.filled(grid.columns, 0.0);
          for (var i = 0; i < ratios.length; i++) {
            final tile = layout.getGeometryForChildIndex(i);
            final col = row.indexWhere(
              (g) => g.crossAxisOffset == tile.crossAxisOffset,
            );
            expect(tile.scrollOffset, bottoms[col]);
            expect(
              tile.crossAxisExtent / (tile.mainAxisExtent - grid.caption),
              closeTo(ratios[i], 1e-6),
            );
            bottoms[col] = tile.scrollOffset + tile.mainAxisExtent + grid.gap;
          }
        }
        expect(mixed, containsAll([3, 4]));
      }
    }
  });
  test('captions compact gradually and stack titles survive the last zoom tier', () {
    final ratios = List<double>.filled(180, 1.0);
    var sawFull = false, sawCompact = false, sawNames = false, sawStackOnly = false;
    for (var step = 0; step <= 100; step++) {
      final grid = GalleryMasonryDelegate.forViewport(
        const BoxConstraints.tightFor(width: 360, height: 740),
        preferredWidth: 156,
        scaledCaption: 36,
        artworkRatios: ratios,
        stackIndices: const {0},
        previewSize: step / 100,
      );
      final normal = grid.captionLevelAt(1);
      final stack = grid.captionLevelAt(0);
      sawFull |= normal == GalleryCaptionLevel.full;
      sawCompact |= normal == GalleryCaptionLevel.compact;
      sawNames |= normal == GalleryCaptionLevel.name;
      if (normal == GalleryCaptionLevel.none && stack == GalleryCaptionLevel.name) {
        sawStackOnly = true;
        expect(grid.captionAt(0), greaterThan(0));
        expect(grid.captionAt(1), 0);
      }
    }
    expect(sawFull, isTrue);
    expect(sawCompact, isTrue);
    expect(sawNames, isTrue);
    expect(sawStackOnly, isTrue);
    final imageOnly = GalleryMasonryDelegate.forViewport(
      const BoxConstraints.tightFor(width: 360, height: 740),
      preferredWidth: 156, scaledCaption: 36, artworkRatios: ratios,
      stackIndices: const {0}, imagesOnly: true, previewSize: 1,
    );
    expect(imageOnly.captionAt(0), 0);
    expect(imageOnly.captionAt(1), 0);
  });

}
