import 'package:crypto/crypto.dart';

import 'brush_catalog.dart';
import 'brush_source.dart';

String? sourceReference(LibraryBrush brush, bool grain) {
  final id = brush.source[grain ? 'grainRef' : 'shapeRef'];
  return id is String && id.isNotEmpty && id.length <= 120 ? id : null;
}

String sourceStatus(LibraryBrush brush, bool grain) {
  final role = grain ? 'grain' : 'shape';
  final pixels = grain ? brush.mask : brush.shapePixels;
  if (pixels == null) return 'Unresolved';
  final origin = brush.source['${role}Origin'];
  if ((origin == 'Embedded' || origin == 'Approximation') &&
      brush.source['${role}Digest'] == sha256.convert(pixels).toString())
    return origin as String;
  return 'Supplied or edited';
}

/// Only replace unresolved or generated sources. Never overwrite an embedded
/// mask or another artist's adjustments when filling related tips.
List<LibraryBrush> relatedSources(
  Iterable<LibraryBrush> tips,
  LibraryBrush brush,
  bool grain,
) {
  final ref = sourceReference(brush, grain)?.toLowerCase();
  if (ref == null) return [];
  return tips
      .where(
        (b) =>
            b.id != brush.id &&
            b.style == TipStyle.stamp &&
            sourceReference(b, grain)?.toLowerCase() == ref &&
            const [
              'Approximation',
              'Unresolved',
            ].contains(sourceStatus(b, grain)),
      )
      .toList();
}

void supplySource(LibraryBrush brush, BrushSource mask, bool grain) {
  setBrushSource(brush, mask, grain: grain);
  if (grain && brush.grainDepth == 0) brush.grainDepth = 1;
}
