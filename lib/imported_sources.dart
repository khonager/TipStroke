import 'package:crypto/crypto.dart';

import 'brush_catalog.dart';
import 'brush_source.dart';
import 'procreate_archive.dart' show isBlankGrain;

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

/// One line per missing mask, independent of brush name and group.
/// Emit plain text only. No file is opened using these untrusted names.
String sourceChecklist(Iterable<LibraryBrush> tips) {
  final byPath = <String, Set<String>>{};
  final spelling = <String, String>{};
  final manual = <String>{};
  String clean(String s) => s.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ');
  final dual=tips.any((b)=>b.secondary!=null);
  for (final tip in tips.expand((b)=>[b,if(b.secondary!=null)b.secondary!])) {
    if (tip.style != TipStyle.stamp) continue;
    for (final grain in [false, true]) {
      final ref = sourceReference(tip, grain);
      if (ref == null || grain && isBlankGrain(ref)) continue;
      final status = sourceStatus(tip, grain);
      if (status != 'Approximation' && status != 'Unresolved') continue;
      final name = clean(tip.name);
      if (RegExp(r'[/\\:\x00-\x1f]').hasMatch(ref) ||
          ref == '.' ||
          ref == '..') {
        manual.add("$name (${grain ? 'grain' : 'shape'})");
        continue;
      }
      final png = ref.toLowerCase().endsWith('.png') ? ref : '$ref.png';
      final path = "Sources/${grain ? 'Grains' : 'Shapes'}/$png";
      final key = path.toLowerCase();
      spelling.putIfAbsent(key, () => path);
      (byPath[key] ??= <String>{}).add(name);
    }
  }
  final keys = byPath.keys.toList()
    ..sort((a, b) {
      final n = byPath[b]!.length.compareTo(byPath[a]!.length);
      return n != 0 ? n : a.compareTo(b);
    });
  final out = StringBuffer()
    ..writeln('TipStroke source checklist')
    ..writeln(
      "${keys.length} requested ${dual?'primary and secondary':'primary'} image${keys.length == 1 ? '' : 's'} across the library",
    )
    ..writeln()
    ..writeln(
      'Use only images you have permission to use. Save white-on-black PNGs at the paths below in a ZIP alongside the original brushes. Keep the original files. Importing creates a new group.',
    )
    ..writeln(
      'For individual replacements, use Tip Studio > Source images > Also apply. Existing embedded, supplied and edited masks are excluded. Brush names are listed once per image. Secondary masks are included.',
    );
  for (final key in keys) {
    out
      ..writeln()
      ..writeln('[ ] ${spelling[key]}')
      ..writeln('    ${(byPath[key]!.toList()..sort()).join(', ')}');
  }
  if (manual.isNotEmpty)
    out
      ..writeln()
      ..writeln('Replace manually in Tip Studio')
      ..writeln(manual.join(', '));
  return out.toString();
}
