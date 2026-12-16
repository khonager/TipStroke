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
}
