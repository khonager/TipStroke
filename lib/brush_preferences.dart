import 'brush_source.dart';
import 'starter_tip_groups.dart';
import 'paint_presets.dart';
import 'procreate_charge.dart';
import 'studio_activity.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'brush_exchange.dart';
import 'gesture_options.dart';
import 'layer_preview_options.dart';
import 'tip_adjustments.dart';

import 'package:flutter/services.dart';

import 'brush_catalog.dart';
import 'sketch.dart' show PixelTip;

enum TipOrigin {
  stock('Default'),
  imported('Imported'),
  mine('My tips'),
  unknown('Unknown');

  const TipOrigin(this.label);
  final String label;
}

class BrushPreferences {
  BrushPreferences(this.file, this.brushes);
  late StudioActivity activity = StudioActivity(
    File('${file.parent.path}/studio-activity.json'),
  );
  final File file;
  final List<LibraryBrush> brushes;
  final favorites = <String>{}, custom = <String>{};
  // Shelf provenance stays independent of editable, shareable brush content.
  final _imported = <String>{};
  final hiddenOrigins = <TipOrigin>{};
  bool originMarks = false;

  TipOrigin originOf(String id) {
    if (!custom.contains(id)) return TipOrigin.stock;
    if (_ownedDefaults.contains(id)) return TipOrigin.mine;
    return _imported.contains(id) ? TipOrigin.imported : TipOrigin.unknown;
  }

  bool originVisible(String id) => !hiddenOrigins.contains(originOf(id));

  final _ownedDefaults = <String>{};
  bool ownsDefault(LibraryBrush brush) => _ownedDefaults.contains(brush.id);

  final _libraryOrder = <String>[];
  // Legacy nibs have no library ID. Store their slots separately so the
  // library order continues to contain only real brush IDs.
  final _nibSlots = <String, int>{};

  List<Object> drawingOrder(Iterable<Object> builtIns) {
    final byId = {for (final b in brushes) b.id: b};
    final result = <Object>[
      for (final id in {..._libraryOrder, ...byId.keys})
        if (byId[id] case final b?) b,
    ];
    int slot(Object tip) => _nibSlots[tipKey(tip, false)] ?? -1;
    final positioned = builtIns.where((b) => slot(b) >= 0).toList()
      ..sort((a, b) => slot(a).compareTo(slot(b)));
    for (final tip in positioned) {
      result.insert(min(slot(tip), result.length), tip);
    }
    result.insertAll(0, builtIns.where((b) => slot(b) < 0));
    return result;
  }

  void arrangeDrawingTips(Iterable<Object> builtIns, List<Object> visible) {
    final order = drawingOrder(builtIns);
    final moving = visible.toSet();
    var next = 0;
    for (var i = 0; i < order.length; i++) {
      if (moving.contains(order[i])) order[i] = visible[next++];
    }
    _libraryOrder
      ..clear()
      ..addAll(order.whereType<LibraryBrush>().map((b) => b.id));
    for (final (index, tip) in order.indexed) {
      if (tip is! LibraryBrush) _nibSlots[tipKey(tip, false)] = index;
    }
  }

  static const hiddenSection = '/hidden';
  final _hiddenTips = <String>{};
  bool get hasHidden => _hiddenTips.isNotEmpty;
  bool isHidden(Object tip) => _hiddenTips.contains(tipKey(tip, false));
  void setHidden(Object tip, bool hide) {
    final key = tipKey(tip, false);
    if (hide) {
      _hiddenTips.add(key);
    } else {
      _hiddenTips.remove(key);
    }
  }

  static const experimentalSection = '/experimental';
  final _experimental = <String>{};

  bool get hasExperimental => _experimental.isNotEmpty;
  String get experimentalLabel =>
      categories.keys.any((name) => name.toLowerCase() == 'experimental')
      ? 'Experimental (built-in)'
      : 'Experimental';

  static Future<Uint8List> _experimentalPack() async {
    final data = await rootBundle.load(
      'assets/brushes/Experimental.tipbrushpack',
    );
    return Uint8List.sublistView(data);
  }

  void _addExperimental(Uint8List bytes) {
    final existing = brushes.map((b) => b.id).toSet();
    for (final brush in decodeBrushFile(bytes).brushes) {
      // Preserve older imported tips with matching IDs, including their tuning.
      if (!existing.add(brush.id)) continue;
      _experimental.add(brush.id);
      brushes.add(brush);
    }
  }

  // Section keys are internal. User category names may also be "/pins" or "/share".
  static String categorySection(String name) => 'category:$name';
  static String? categoryName(String? section) =>
      section != null && section.startsWith('category:')
      ? section.substring(9)
      : null;

  List<LibraryBrush> brushesIn(String? section) {
    final byId = {for (final brush in brushes) brush.id: brush};
    final all = {..._libraryOrder, ...byId.keys};
    final ids = switch (section) {
      null || hiddenSection => all,
      '/custom' => all.where(custom.contains),
      experimentalSection => all.where(_experimental.contains),
      '/stars' => favorites,
      final name => categories[categoryName(name) ?? name] ?? const <String>{},
    };
    return [
      for (final id in ids)
        if (byId[id] case final brush?)
          if (isHidden(brush) == (section == hiddenSection)) brush,
    ];
  }

  bool moveInShelf(String? section, String source, String target) {
    final ids = switch (section) {
      '/stars' => favorites.toList(),
      null ||
      '/custom' ||
      experimentalSection ||
      hiddenSection => {..._libraryOrder, ...brushes.map((b) => b.id)}.toList(),
      final name =>
        categories[categoryName(name) ?? name]?.toList() ?? <String>[],
    };
    final from = ids.indexOf(source), to = ids.indexOf(target);
    if (from < 0 || to < 0 || from == to) return false;
    ids.insert(to, ids.removeAt(from));
    if (section == null ||
        section == '/custom' ||
        section == experimentalSection ||
        section == hiddenSection) {
      _libraryOrder
        ..clear()
        ..addAll(ids);
    } else {
      final order = section == '/stars'
          ? favorites
          : categories[categoryName(section) ?? section]!;
      order
        ..clear()
        ..addAll(ids);
    }
    return true;
  }

  // Private keys keep automatic groups distinct from user groups of the same name.
  static const automatic = {
    '\u0000favorites': 'Favorites',
    '\u0000recent': 'Recent',
    '\u0000popular': 'Most used',
    '\u0000custom': 'Custom',
    '\u0000experimental': 'Experimental',
  };
  bool showTipNames = false;
  final pinnedAutomatic = <String>{};
  String groupLabel(String id) {
    final label = automatic[id];
    if (label == null) return id.isEmpty ? 'Ungrouped' : id;
    return hasCategory(label) ? '$label (automatic)' : label;
  }

  Map<String, Set<String>> groupRows({bool erasing = false}) {
    final counts = activity.totals();
    final prefix = erasing ? 'erase:brush:' : 'draw:brush:';
    final used = counts.keys
        .toList()
        .reversed
        .where((key) => key.startsWith(prefix))
        .toList();
    final rank = {for (final (i, key) in used.indexed) key: i};
    final popular = List.of(used)
      ..sort((a, b) {
        final order = counts[b]!.compareTo(counts[a]!);
        return order == 0 ? rank[a]!.compareTo(rank[b]!) : order;
      });
    final ungrouped =
        brushes.where((b) => !isHidden(b)).map((b) => b.id).toSet()
          ..removeAll(categories.values.expand((ids) => ids));
    final generated = {
      '\u0000favorites': favorites,
      '\u0000recent': used
          .take(12)
          .map((key) => key.substring(prefix.length))
          .toSet(),
      '\u0000popular': popular
          .map((key) => key.substring(prefix.length))
          .toSet(),
      '\u0000custom': custom,
      '\u0000experimental': _experimental,
    };
    final visible = brushes.where((b) => !isHidden(b)).map((b) => b.id).toSet();
    return {
      ...categories,
      if (ungrouped.isNotEmpty) '': ungrouped,
      for (final e in generated.entries)
        if (e.value.any(visible.contains)) e.key: e.value,
    };
  }

  Map<String, LibraryBrush> get toolbarGroups {
    final visible = {
      for (final b in brushes)
        if (!isHidden(b)) b.id: b,
    };
    final rows = pinnedAutomatic.isEmpty ? categories : groupRows();
    return {
      for (final name in [
        ...dockCategories,
        ...automatic.keys.where(pinnedAutomatic.contains),
      ])
        if (categoryPreview(name, visible, rows: rows) case final preview?)
          name: preview,
    };
  }

  final categories = <String, Set<String>>{};
  final categoryDefaults = <String, String>{};
  LibraryBrush? categoryPreview(
    String name,
    Map<String, LibraryBrush> visible, {
    Map<String, Set<String>>? rows,
  }) {
    final ids = (rows ?? categories)[name];
    if (ids == null) return null;
    final id = categoryDefaults[name];
    if (ids.contains(id) && visible.containsKey(id)) return visible[id];
    return ids.map((key) => visible[key]).nonNulls.firstOrNull;
  }

  final hiddenDockCategories = <String>{};
  Iterable<String> get dockCategories => categories.keys.where(
    (name) =>
        !hiddenDockCategories.contains(name) && categories[name]!.isNotEmpty,
  );

  final gestures = GestureOptions();
  LayerPreviewOptions layerPreviews = defaultLayerPreviews;
  final tips = TipAdjustments();
  Set<String>? studioControls;
  final studioTextures = <String, BrushSource>{};
  String? penId, eraserId;
  String penNib = 'direct';
  final _eraserTips = <String, LibraryBrush>{};
  LibraryBrush? get penTip => brushes.where((b) => b.id == penId).firstOrNull;
  // Old nib selections have no library ID. Use the closest editable tip
  // without overwriting its settings or changing historical stroke data.
  LibraryBrush? get editorPen {
    if (penTip case final selected? when !isHidden(selected)) return selected;
    final id = switch (penNib) {
      'chisel' => 'calligraphy-v1',
      'tiltShading' || 'pencil' => 'pencil-v1',
      'pressure' => 'ink-v1',
      _ => 'jetpack-round-v1',
    };
    return brushes.where((b) => b.id == id && !isHidden(b)).firstOrNull ??
        brushes.where((b) => b.id == 'ink-v1' && !isHidden(b)).firstOrNull ??
        brushes
            .where((b) => pixelTool(b) == null && !isHidden(b))
            .firstOrNull ??
        brushes.where((b) => b.id == id).firstOrNull;
  }

  LibraryBrush? get eraserTip => _eraserFor(eraserId);

  LibraryBrush? get editorEraser {
    if (eraserTip case final tip? when !isHidden(tip)) return tip;
    final round = _eraserFor('jetpack-round-v1');
    return round != null && !isHidden(round)
        ? round
        : _eraserFor(editorPen?.id);
  }

  // A drawing tip and its eraser always own separate editable settings.
  // Until an eraser is explicitly picked, follow the stock pixel pen.
  LibraryBrush? eraserForPen(LibraryBrush? pen) =>
      eraserId == null && pixelTool(pen) != null ? _eraserFor(pen!.id) : editorEraser;

  LibraryBrush eraserPreview(LibraryBrush pen) => _eraserTips[pen.id] ?? pen;

  LibraryBrush? _eraserFor(String? id) {
    final base = brushes.where((b) => b.id == id).firstOrNull;
    return base == null
        ? null
        : _eraserTips.putIfAbsent(
            base.id,
            () {
              final tip = LibraryBrush.fromPackage(base.package());
              if (pixelTool(base) != null) {
                tip.restore({
                  'size': tips.sizes['eraser.pixel'],
                  'opacity': tips.opacities['eraser.pixel'],
                });
              }
              return tip;
            },
          );
  }

  bool get finger => gestures.drag == FingerDrag.draw;
  set finger(bool enabled) {
    if (finger == enabled) return;
    gestures.drag = enabled ? FingerDrag.draw : FingerDrag.navigate;
  }

  String _id() =>
      'user-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x7fffffff)}';

  LibraryBrush create(String name, LibraryBrush base) {
    final title = name.trim();
    if (title.isEmpty || title.length > 60)
      throw const FormatException('Use a tip name of 1–60 characters.');
    final b = LibraryBrush.fromPackage({
      ...base.package(),
      'name': title,
      'id': _id(),
    });
    brushes.add(b);
    custom.add(b.id);
    _ownedDefaults.add(b.id);
    return b;
  }

  bool deleteCustom(String id) {
    if (!custom.contains(id)) return false;
    _deleteCustom({id});
    return true;
  }

  void _deleteCustom(Set<String> ids) {
    if (ids.isEmpty) return;
    custom.removeAll(ids);
    brushes.removeWhere((brush) => ids.contains(brush.id));
    for (final id in ids) {
      _hiddenTips.remove('draw:brush:$id');
      _eraserTips.remove(id);
    }
    _ownedDefaults.removeAll(ids);
    _imported.removeAll(ids);
    favorites.removeAll(ids);
    _libraryOrder.removeWhere(ids.contains);
    if (ids.contains(penId)) penId = null;
    if (ids.contains(eraserId)) eraserId = null;
    for (final members in categories.values) {
      members.removeWhere(ids.contains);
    }
    categoryDefaults.removeWhere((_, value) => ids.contains(value));
  }

  bool hasCategory(String name) => categories.keys.any(
    (existing) => existing.toLowerCase() == name.trim().toLowerCase(),
  );

  // Restoring a starter is additive, including when the artist has edited
  // a group under its original name.
  void addStarterGroup(String template) {
    final available = brushes.map((brush) => brush.id).toSet();
    final ids = starterTipGroups[template]!
        .where((id) => available.contains(id) && !custom.contains(id))
        .toSet();
    if (ids.isEmpty) return;
    var name = template;
    for (var n = 2; hasCategory(name); n++) {
      name = '$template $n';
    }
    category(name);
    categories[name]!.addAll(ids);
  }

  void category(String name) {
    if (name.trim().isEmpty || name.trim().length > 80)
      throw const FormatException('Use a category name of 1–80 characters.');
    categories.putIfAbsent(name.trim(), () => {});
  }

  void renameCategory(String previous, String next) {
    next = next.trim();
    if (next == previous) return;
    if (next.isEmpty ||
        next.length > 80 ||
        categories.keys.any(
          (k) => k != previous && k.toLowerCase() == next.toLowerCase(),
        )) {
      throw const FormatException(
        'Use a unique category name of 1–80 characters.',
      );
    }
    final preview = categoryDefaults.remove(previous);
    if (preview != null) categoryDefaults[next] = preview;
    if (hiddenDockCategories.remove(previous)) hiddenDockCategories.add(next);
    final entries = {
      for (final e in categories.entries)
        (e.key == previous ? next : e.key): e.value,
    };
    categories
      ..clear()
      ..addAll(entries);
  }

  /// Insert relative to an ID so hidden members keep their order as well.
  void moveGroupTip(String from, String to, String id, {String? before}) {
    final source = categories[from], target = categories[to];
    if (source == null || target == null || !source.contains(id)) return;
    if (before == id && from == to) return;
    if (!target.contains(id) && target.length >= maxBrushPackMembers) {
      throw const FormatException('This group already has 200 tips.');
    }
    final ids = target.where((key) => key != id).toList();
    final index = before == null ? -1 : ids.indexOf(before);
    ids.insert(index < 0 ? ids.length : index, id);
    if (from != to) {
      source.remove(id);
      if (categoryDefaults[from] == id) categoryDefaults.remove(from);
    }
    target
      ..clear()
      ..addAll(ids);
  }

  void moveCategory(String name, int delta) {
    final keys = categories.keys.toList(), from = keys.indexOf(name);
    final to = from + delta;
    if (from < 0 || to < 0 || to >= keys.length) return;
    keys.insert(to, keys.removeAt(from));
    final ordered = {for (final key in keys) key: categories[key]!};
    categories
      ..clear()
      ..addAll(ordered);
  }

  // Match only the original IDs. Independently saved copies have new IDs.
  static const _retiredIds = {
    'experimental-blood-v1',
    'experimental-sweat-v1',
    'experimental-urine-v1',
    'experimental-semen-v1',
  };

  List<LibraryBrush> importFile(Uint8List bytes) =>
      installPack(decodeBrushFile(bytes));

  /// File picker imports are independent. Internal callers can still explicitly
  /// merge an existing category with installPack.
  String installCollection(BrushPack incoming) {
    final base =
        incoming.group?.trim() ??
        (incoming.brushes.length == 1
            ? incoming.brushes.first.name
            : 'Imported tips');
    final reserved = <String>{
      ...categories.keys.map((n) => n.toLowerCase()),
      ...automatic.values.map((n) => n.toLowerCase()),
      'ungrouped',
    };
    String unique(String title) {
      final stem = title.replaceAll(RegExp(r'[\x00-\x1f]'), ' ').trim();
      final safe = stem.isEmpty ? 'Imported tips' : stem;
      for (int i = 1; ; i++) {
        final suffix = i == 1 ? '' : ' $i';
        final part = String.fromCharCodes(safe.runes.take(80 - suffix.length));
        final name =
            part
                .substring(0, min(part.length, 80 - suffix.length))
                .replaceFirst(RegExp(r'[\ud800-\udbff]$'), '')
                .trimRight() +
            suffix;
        if (reserved.add(name.toLowerCase())) return name;
      }
    }

    final groups = <String, List<int>>{};
    for (final (index, b) in incoming.brushes.indexed) {
      final nested = b.source['importedSet'];
      final key = nested is String && nested.length <= 60 ? nested.trim() : '';
      (groups[key] ??= []).add(index);
    }
    if (groups.isEmpty) {
      throw const FormatException('No tips in this collection.');
    }
    final members = installPack((brushes: incoming.brushes, group: null));
    final names = <String>[];
    for (final entry in groups.entries) {
      final name = unique(
        entry.key.isEmpty || groups.length == 1 ? base : '${entry.key} · $base',
      );
      categories[name] = {for (final i in entry.value) members[i].id};
      names.add(name);
    }
    return names.first;
  }

  /// One short-lived undo snapshot. Brush objects and masks are shared, not
  /// cloned. Reject a stale undo after another library edit.
  bool Function() removeTips(Set<String> selected, {String? group, Set<String> groups = const {}}) {
    final removing = {...groups, if(group!=null) group};
    final ids = custom.intersection(selected);
    if (!removing.every(categories.containsKey))
      throw const FormatException('Group no longer exists.');
    if (ids.isNotEmpty &&
        !brushes.any((b) => !ids.contains(b.id) && !isHidden(b))) {
      throw const FormatException('Keep at least one visible tip.');
    }
    final previous = List.of(brushes);
    final rows = {for (final e in categories.entries) e.key: Set.of(e.value)};
    final defaults = Map.of(categoryDefaults);
    final order = List.of(_libraryOrder);
    final sets = [
      custom,
      _ownedDefaults,
      _imported,
      _hiddenTips,
      hiddenDockCategories,
      favorites,
    ];
    final before = [for (final set in sets) Set.of(set)];
    final erasers = {
      for (final id in ids)
        if (_eraserTips[id] != null) id: _eraserTips[id]!,
    };
    final pen = penId, eraser = eraserId;
    _deleteCustom(ids);
    for (final group in removing) {
      categories.remove(group);
      categoryDefaults.remove(group);
      hiddenDockCategories.remove(group);
    }
    String signature() => jsonEncode([
      for (final set in sets) set.toList(),
      _libraryOrder,
      categoryDefaults,
      {for (final e in categories.entries) e.key: e.value.toList()},
    ]);
    final after = signature();
    bool used = false;
    return () {
      if (used || signature() != after) return false;
      used = true;
      brushes
        ..clear()
        ..addAll(previous);
      categories
        ..clear()
        ..addAll(rows);
      categoryDefaults
        ..clear()
        ..addAll(defaults);
      _libraryOrder
        ..clear()
        ..addAll(order);
      for (final (i, set) in sets.indexed) {
        set
          ..clear()
          ..addAll(before[i]);
      }
      _eraserTips.addAll(erasers);
      penId ??= pen;
      eraserId ??= eraser;
      return true;
    };
  }

  List<LibraryBrush> installPack(BrushPack incoming) {
    final existing = {for (final brush in brushes) brush.id: brush};
    final installed = <LibraryBrush>[];
    final members = <LibraryBrush>[];
    for (final brush in incoming.brushes) {
      if (_retiredIds.contains(brush.id))
        throw const FormatException('This pack contains retired tips.');
      final previous = existing[brush.id];
      if (previous != null && pixelTool(previous) != null) {
        members.add(previous);
      } else {
        final copy = previous == null
            ? brush
            : LibraryBrush.fromPackage({...brush.package(), 'id': _id()});
        installed.add(copy);
        members.add(copy);
      }
    }
    final group = incoming.group?.trim();
    final memberIds = members.map((brush) => brush.id);
    if (group != null) {
      if ({...?categories[group], ...memberIds}.length > maxBrushPackMembers) {
        throw FormatException(
          'Import would exceed the 200-brush limit for $group.',
        );
      }
      category(group);
    }
    brushes.addAll(installed);
    _imported.addAll(installed.map((brush) => brush.id));
    custom.addAll(installed.map((brush) => brush.id));
    if (group != null) categories[group]!.addAll(memberIds);
    return members;
  }

  static final _pendingWrites = <String, Future<void>>{};

  bool _stockPixelId(LibraryBrush brush) =>
      !custom.contains(brush.id) && PixelTip.values.any((tip) => tip.id == brush.id);

  PixelTip? pixelTool(LibraryBrush? brush) =>
      brush != null && brush.pixelMode != null && _stockPixelId(brush)
      ? PixelTip.forBrush(brush)
      : null;

  // Keep the shared dock values for the three stock pixel tips. Each tip
  // keeps its own mode and stabilization. Copies have independent controls.
  void sharePixelControls(LibraryBrush? active) {
    if (active == null || pixelTool(active) == null) return;
    for (final other in brushes) {
      if (other != active && pixelTool(other) != null) {
        other.size = active.size;
        other.opacity = active.opacity;
      }
    }
  }

  Future<BrushPreferences> factoryShelf() async {
    final catalog = await rootBundle.loadString(
      'assets/brushes/android_presets.json',
    );
    final pack = await _experimentalPack();
    return BrushPreferences(file, LibraryBrush.parse(catalog))
      .._addPixelTools()
      .._addExperimental(pack)
      .._addPaint();
  }

  void _addPaint() {
    final taken = brushes.map((b) => b.id).toSet();
    brushes.addAll(paintPresets().where((b) => !taken.contains(b.id)));
  }

  void _addPixelTools() {
    final ink = brushes.firstWhere((brush) => brush.id == 'ink-v1');
    for (final tip in PixelTip.values) {
      // Preserve older imported brushes that already own one of these IDs.
      if (brushes.any((brush) => brush.id == tip.id)) continue;
      brushes.add(
        LibraryBrush.fromPackage({
          ...ink.source,
          'id': tip.id,
          'name': tip.label,
          'pixelMode': tip.name,
          'opacity': 1.0,
          'stabilization': 0.0,
          'size': 1.0,
        }),
      );
    }
  }

  static Future<BrushPreferences> _readSaved(
    File file,
    String catalog,
    Uint8List experimental,
  ) async {
    final result = BrushPreferences(file, LibraryBrush.parse(catalog));
    Map<String, dynamic> prefs = {};
    if (file.existsSync()) {
      // Stream the existing JSON format. A mask often occurs in both the
      // artist's reset values and the current preset, or across copies.
      final masks = <String>{};
      final decoder = JsonDecoder((key, value) {
        if (key == 'coverage' && value is String && !masks.add(value)) {
          return masks.lookup(value);
        }
        return value;
      });
      prefs =
          await file
                  .openRead()
                  .transform(utf8.decoder)
                  .transform(decoder)
                  .single
              as Map<String, dynamic>;
      if (prefs['finger'] case final bool finger) {
        result.finger = finger;
      }
      if (prefs['gestures'] case final Map<String, dynamic> saved) {
        result.gestures.restore(saved);
      }
      if (prefs['layerPreviews'] case final Map<String, dynamic> saved) {
        result.layerPreviews = (
          background:
              LayerPreviewBackground.values.asNameMap()[saved['background']] ??
              defaultLayerPreviews.background,
          artworkOnly: saved['artworkOnly'] == true,
        );
      }
      if (prefs['studioControls'] case final List controls) {
        final layout = controls.whereType<String>().take(128).toSet();
        // Older versions saved even the unchanged default layout. Keep the
        // new switch next to Opacity once, then honour manual placement.
        if (prefs['studioControlsVersion'] == null &&
            layout.contains('opacity')) {
          layout.add('acrossStrokes');
        }
        result.studioControls = layout;
      }
      if (prefs['studioTextures'] case final Map textures) {
        for (final e in textures.entries.take(64)) {
          if (e.key is! String || e.value is! Map) continue;
          final w = e.value['width'],
              h = e.value['height'],
              bytes = e.value['coverage'];
          if (w is! int ||
              h is! int ||
              w < 1 ||
              w > 256 ||
              h < 1 ||
              h > 256 ||
              bytes is! String ||
              bytes.length > 88000)
            continue;
          try {
            final data = base64Decode(bytes);
            if (data.length == w * h)
              result.studioTextures[e.key] = (
                width: w,
                height: h,
                coverage: data.asUnmodifiableView(),
              );
          } on FormatException {
            continue;
          }
        }
      }
      if (prefs['tipAdjustments'] case final Map<String, dynamic> saved) {
        result.tips.restore(saved);
      }
      final entries = prefs['custom'] as List? ?? [];
      final ids = result.brushes.map((b) => b.id).toSet();
      for (final item in entries.cast<Map<String, dynamic>>()) {
        if (_retiredIds.contains(item['id'])) continue;
        final brush = LibraryBrush.fromPackage(item);
        if (!ids.add(brush.id))
          throw const FormatException('Duplicate saved tip.');
        result.brushes.add(brush);
        result.custom.add(brush.id);
      }
      result._addPixelTools();
      result._addExperimental(experimental);
      result._addPaint();
      result._ownedDefaults.addAll(
        (prefs['ownedDefaults'] as List? ?? []).whereType<String>().where(
          result.custom.contains,
        ),
      );
      if (prefs['nibSlots'] case final Map<String, dynamic> slots) {
        for (final entry in slots.entries) {
          if (entry.value case final int index)
            result._nibSlots[entry.key] = index;
        }
      }
      result._hiddenTips.addAll(
        (prefs['hiddenTips'] as List? ?? []).whereType<String>(),
      );
      result._libraryOrder.addAll(
        (prefs['libraryOrder'] as List? ?? []).whereType<String>(),
      );
      result.favorites.addAll(
        (prefs['favorites'] as List? ?? []).whereType<String>(),
      );
      result.favorites.removeAll(_retiredIds);
      result._libraryOrder.removeWhere(_retiredIds.contains);
      for (final id in _retiredIds) {
        result._hiddenTips.remove('draw:brush:$id');
        result._nibSlots.remove(id);
      }
      result.originMarks = prefs['originMarks'] == true;
      if (prefs['hiddenOrigins'] case final List hidden) {
        result.hiddenOrigins.addAll(
          TipOrigin.values.where((e) => hidden.contains(e.name)),
        );
      }
      if (prefs['importedIds'] case final List ids) {
        result._imported.addAll(
          ids.whereType<String>().where(result.custom.contains),
        );
      } else {
        for (final brush in result.brushes) {
          if (result.custom.contains(brush.id) &&
              !result.ownsDefault(brush) &&
              (brush.source['importDiagnostics'] is Map ||
                  brush.source['importedSet'] is String)) {
            result._imported.add(brush.id);
          }
        }
      }
      result.showTipNames = prefs['showTipNames'] == true;
      result.pinnedAutomatic.addAll(
        (prefs['pinnedAutomatic'] as List? ?? []).whereType<String>().where(
          automatic.containsKey,
        ),
      );
      for (final entry
          in (prefs['categories'] as Map<String, dynamic>? ?? {}).entries) {
        final members = (entry.value as List).whereType<String>().toSet()
          ..removeAll(_retiredIds);
        if (entry.key == 'Fluids' &&
            members.isEmpty &&
            (entry.value as List).isNotEmpty)
          continue;
        result.category(entry.key);
        result.categories[entry.key]!.addAll(members);
      }
      final defaults = prefs['categoryDefaults'];
      if (defaults is Map) {
        for (final key in automatic.keys) {
          if (defaults[key] case final String id)
            result.categoryDefaults[key] = id;
        }
        for (final entry in result.categories.entries) {
          final id = defaults[entry.key];
          if (id is String && entry.value.contains(id))
            result.categoryDefaults[entry.key] = id;
        }
      }
      result.hiddenDockCategories.addAll(
        (prefs['hiddenDockCategories'] as List? ?? [])
            .whereType<String>()
            .where(result.categories.containsKey),
      );
      result.penId = prefs['penId'] as String?;
      result.eraserId = prefs['eraserId'] as String?;
      if (_retiredIds.contains(result.penId)) result.penId = null;
      if (_retiredIds.contains(result.eraserId)) result.eraserId = null;
      result.penNib = prefs['penNib'] as String? ?? 'direct';
      final erasers = prefs['eraserTips'] as Map<String, dynamic>? ?? {};
      final saved = prefs['presets'] as Map<String, dynamic>? ?? {};
      for (final brush in result.brushes) {
        // Older builds wrote placeholder presets for stock pixel tools.
        final values = prefs['editablePixelTips'] == true || !result._stockPixelId(brush)
            ? saved[brush.id] : null;
        if (values is Map<String, dynamic>) {
          // Upgrade only retired factory variants. A custom outline or a
          // deliberately edited stamp retains its own behavior.
          if (brush.style == TipStyle.soap &&
              result._experimental.contains(brush.id) &&
              prefs['soapBubble'] != true &&
              (values['bubble'] == true ||
                  values['stamp'] is Map && prefs['bubbleOutline'] != true)) {
            brush.restore({...values, 'bubble': 'soap'}..remove('stamp'));
          } else {
            brush.restore(values);
          }
        }
        if (result.custom.contains(brush.id) && !result.ownsDefault(brush)) {
          upgradeGlazeCharge(brush);
        }
        if (erasers[brush.id] case final Map<String, dynamic> values) {
          result._eraserTips[brush.id] = LibraryBrush.fromPackage(
            brush.package(),
          )..restore(values);
        }
      }
      // Prefer existing adjustments on the destination. Never reinterpret
      // an imported tip that owns an old preset ID as a retired preset.
      final old = result.eraserId;
      if (!result.custom.contains(old)) {
        result.eraserId = switch (old) {
          'eraser-clean-v1' => 'jetpack-round-v1',
          'eraser-fine-v1' => 'ink-v1',
          'eraser-soft-v1' => 'airbrush-v1',
          _ => old,
        };
        if ((old == null || old != result.eraserId) &&
            !result._eraserTips.containsKey(
              result.eraserId ?? 'jetpack-round-v1',
            )) {
          final prior = erasers[old];
          result.editorEraser?.restore({
            'size': prior is Map ? prior['size'] : result.tips.sizes['eraser'],
            'opacity': prior is Map
                ? prior['opacity']
                : result.tips.opacities['eraser'],
          });
        }
      }
    } else {
      result._addPixelTools();
      result._addExperimental(experimental);
      result._addPaint();
    }
    if (!prefs.containsKey('favorites')) {
      result.favorites.addAll(const ['pencil-v1', 'ink-v1', 'airbrush-v1']);
    }
    if (prefs['starterTipGroupsAdded'] != true) {
      // Existing names, membership, visibility and order belong to the artist.
      for (final name in starterTipGroups.keys) {
        if (name != 'Paint' && !result.hasCategory(name)) {
          result.addStarterGroup(name);
        }
      }
    }
    // Install once even on shelves which already received the older groups.
    // A name collision creates a new group, never a merge with user content.
    if (prefs['paintGroupAdded'] != true) {
      final count = result.categories.length;
      result.addStarterGroup('Paint');
      // Automatic pins follow the category strip. Never shift those slots.
      if (result.pinnedAutomatic.isNotEmpty && result.categories.length > count) {
        result.hiddenDockCategories.add(result.categories.keys.last);
      }
    }
    return result;
  }

  static Future<BrushPreferences> load(Directory directory) async {
    final source = await rootBundle.loadString(
      'assets/brushes/android_presets.json',
    );
    final experimental = await _experimentalPack();
    final file = File('${directory.path}/brushes.json');
    await _pendingWrites[file.absolute.path];
    final result = await Isolate.run(
      () => _readSaved(file, source, experimental),
    );
    result.activity = await StudioActivity.open(directory);
    return result;
  }

  static Future<void> _writeSnapshot(
    String path,
    Map<String, dynamic> snapshot,
  ) => Isolate.run(() {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final tmp = File('$path.tmp');
    // Encode in bounded chunks even if a single non-ASCII name would
    // otherwise widen the entire JSON string. Publish only after flush.
    final output = tmp.openSync(mode: FileMode.write);
    try {
      JsonUtf8Encoder(
        null,
        null,
        64 * 1024,
      ).startChunkedConversion(_SnapshotSink(output)).add(snapshot);
      output.flushSync();
    } finally {
      output.closeSync();
    }
    tmp.renameSync(path);
  });

  Future<void> get drained async {
    await Future.wait([
      activity.drained,
      if (_pendingWrites[file.absolute.path] case final write?) write,
    ]);
  }

  Future<void> save() {
    final snapshot = <String, dynamic>{
      'soapBubble': true,
      'editablePixelTips': true,
      'finger': finger,
      'gestures': gestures.toJson(),
      'layerPreviews': {
        'background': layerPreviews.background.name,
        'artworkOnly': layerPreviews.artworkOnly,
      },
      'tipAdjustments': tips.toJson(),
      if (studioControls != null) ...{
        'studioControlsVersion': 2,
        'studioControls': studioControls!.toList(),
      },
      'studioTextures': {
        for (final entry in studioTextures.entries)
          entry.key: {
            'width': entry.value.width,
            'height': entry.value.height,
            'coverage': encodeTexture(entry.value),
          },
      },
      'penId': penId,
      'eraserId': eraserId,
      'penNib': penNib,
      'eraserTips': {
        for (final e in _eraserTips.entries) e.key: e.value.preferences(),
      },
      'ownedDefaults': _ownedDefaults.toList(),
      'custom': [
        for (final b in brushes)
          if (custom.contains(b.id)) Map.of(b.source),
      ],
      'favorites': favorites.toList(),
      'libraryOrder': List.of(_libraryOrder),
      'hiddenTips': _hiddenTips.toList(),
      'nibSlots': Map.of(_nibSlots),
      'starterTipGroupsAdded': true,
      'paintGroupAdded': true,
      'importedIds': _imported.toList(),
      'hiddenOrigins': hiddenOrigins.map((e) => e.name).toList(),
      'originMarks': originMarks,
      'showTipNames': showTipNames,
      'pinnedAutomatic': pinnedAutomatic.toList(),
      'categoryDefaults': {
        for (final e in categoryDefaults.entries)
          if (automatic.containsKey(e.key) ||
              categories[e.key]?.contains(e.value) == true)
            e.key: e.value,
      },
      'hiddenDockCategories': hiddenDockCategories.toList(),
      'categories': {
        for (final e in categories.entries) e.key: e.value.toList(),
      },
      'presets': {for (final brush in brushes) brush.id: brush.preferences()},
    };
    final path = file.absolute.path;
    final previous = _pendingWrites[path] ?? Future<void>.value();
    final write = previous.then((_) => _writeSnapshot(path, snapshot));
    final settled = write.catchError((Object _) {});
    _pendingWrites[path] = settled;
    settled.then((_) {
      if (identical(_pendingWrites[path], settled)) _pendingWrites.remove(path);
    });
    return write;
  }
}

class _SnapshotSink implements Sink<List<int>> {
  _SnapshotSink(this.file);
  final RandomAccessFile file;

  @override
  void add(List<int> chunk) => file.writeFromSync(chunk);

  @override
  void close() {} // The writer owns the file, including on encoding errors.
}
