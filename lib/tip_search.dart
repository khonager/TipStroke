import 'brush_catalog.dart';
import 'brush_preferences.dart';

/// Snapshot only labels and searchable fields. Never serialize brush textures.
class TipSearch {
  final labels = <String, String>{};
  final _text = <String, String>{};

  TipSearch(BrushPreferences library, Iterable<LibraryBrush> tips) {
    final groups = <String, List<String>>{};
    for (final row in library.categories.entries) {
      for (final id in row.value) {
        (groups[id] ??= []).add(row.key);
      }
    }
    final seen = <String>{}, duplicates = <String>{};
    for (final b in tips) {
      final key = b.name.trim().toLowerCase();
      if (!seen.add(key)) duplicates.add(key);
    }
    for (final b in tips) {
      final names = groups[b.id] ?? const ['Ungrouped'];
      final pack = b.source['importedSet'];
      final label = [
        names.join(' / '),
        if (pack is String && pack.trim().isNotEmpty && !names.contains(pack))
          'Pack: $pack',
        library.originOf(b.id).label,
        if (duplicates.contains(b.name.trim().toLowerCase())) '#${b.id}',
      ].join(' · ');
      labels[b.id] = label;
      _text[b.id] = [
        b.name,
        label,
        b.style.label,
        b.id,
        if (b.source['author'] case final String author) author,
        if (b.source['tags'] case final List tags) ...tags.whereType<String>(),
        if (b.emitsLinearLight) 'glowing linear emission',
        if (b.supportsTexture && b.grainType != 'NONE' && b.grainDepth > 0)
          'grainy ${b.grainType}',
      ].join(' ').toLowerCase();
    }
  }

  Iterable<String> matches(String query) {
    final words = query.trim().toLowerCase().split(RegExp(r'\s+'));
    return _text.keys.where((id) => words.every(_text[id]!.contains));
  }
}
