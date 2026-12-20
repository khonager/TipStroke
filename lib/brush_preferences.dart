import 'starter_tip_groups.dart';
import 'studio_activity.dart';
import 'stylus_input.dart';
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

class BrushPreferences {
  BrushPreferences(this.file, this.brushes);
  late StudioActivity activity = StudioActivity(File('${file.parent.path}/studio-activity.json'));
  final File file;
  final List<LibraryBrush> brushes;
  final favorites = <String>{}, custom = <String>{};
  bool _importedNativeLibrary = false, _checkedNativeTuning = false;
  final _ownedDefaults = <String>{};
  bool ownsDefault(LibraryBrush brush) => _ownedDefaults.contains(brush.id);

  final _libraryOrder = <String>[];
  // Legacy nibs have no library ID. Store their slots separately so the
  // library order continues to contain only real brush IDs.
  final _nibSlots = <String, int>{};

  List<Object> drawingOrder(Iterable<Object> builtIns) {
    final byId = {for (final b in brushes) b.id:b};
    final result = <Object>[
      for (final id in {..._libraryOrder, ...byId.keys})
        if (byId[id] case final b?) b,
    ];
    int slot(Object tip) => _nibSlots[tipKey(tip,false)] ?? -1;
    final positioned = builtIns.where((b) => slot(b) >= 0).toList()
      ..sort((a,b) => slot(a).compareTo(slot(b)));
    for (final tip in positioned) {
      result.insert(min(slot(tip),result.length),tip);
    }
    result.insertAll(0,builtIns.where((b) => slot(b)<0));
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
    for (final (index,tip) in order.indexed) {
      if (tip is! LibraryBrush) _nibSlots[tipKey(tip,false)] = index;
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
  String get experimentalLabel => categories.keys.any(
    (name) => name.toLowerCase() == 'experimental',
  ) ? 'Experimental (built-in)' : 'Experimental';

  static Future<Uint8List> _experimentalPack() async {
    final data = await rootBundle.load('assets/brushes/Experimental.tipbrushpack');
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
      '/pins' => _pins,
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
      '/pins' => List.of(_pins),
      '/stars' => favorites.toList(),
      null || '/custom' || experimentalSection || hiddenSection =>
        {..._libraryOrder, ...brushes.map((b) => b.id)}.toList(),
      final name =>
        categories[categoryName(name) ?? name]?.toList() ?? <String>[],
    };
    final from = ids.indexOf(source), to = ids.indexOf(target);
    if (from < 0 || to < 0 || from == to) return false;
    ids.insert(to, ids.removeAt(from));
    if (section == '/pins' || section == null || section == '/custom' ||
        section == experimentalSection || section == hiddenSection) {
      if (section == '/pins') {
        _pinHistory.insert(to, _pinHistory.removeAt(from));
      }
      final order = section == '/pins' ? _pins : _libraryOrder;
      order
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

  static const starterPins = [
    'ink-v1',
    'pencil-v1',
    'airbrush-v1',
    'jetpack-stamp-v1',
    'calligraphy-v1',
  ];
  final _pins = List<String>.of(starterPins);
  final _pinHistory = List.generate(starterPins.length, (_) => <String>[]);
  List<LibraryBrush> get pinnedTips => [
    for (final id in _pins)
      if (brushes.where((b) => b.id == id).firstOrNull case final tip?)
        if (!isHidden(tip)) tip,
  ];
  final categories = <String, Set<String>>{};
  final categoryDefaults = <String, String>{};
  LibraryBrush? categoryPreview(String name, Map<String, LibraryBrush> visible) {
    final ids = categories[name]!;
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
  String? penId, eraserId;
  String penNib = 'direct';
  final _eraserTips = <String, LibraryBrush>{};
  LibraryBrush? get penTip => brushes.where((b) => b.id == penId).firstOrNull;
  // Old nib selections have no library ID. Use the closest editable tip
  // without overwriting its settings or changing historical stroke data.
  LibraryBrush? get editorPen {
    if (penTip case final selected?) return selected;
    final id = switch (penNib) {
      'chisel' => 'calligraphy-v1',
      'tiltShading' || 'pencil' => 'pencil-v1',
      'pressure' => 'ink-v1',
      _ => 'jetpack-round-v1',
    };
    return brushes.where((b) => b.id == id && !isHidden(b)).firstOrNull ??
        pinnedTips.where((b) => pixelTool(b) == null).firstOrNull ??
        brushes.where((b) => pixelTool(b) == null && !isHidden(b)).firstOrNull ??
        brushes.where((b) => b.id == id).firstOrNull;
  }

  LibraryBrush? get eraserTip => _eraserFor(eraserId);

  LibraryBrush? get editorEraser => eraserTip ?? _eraserFor('jetpack-round-v1');

  LibraryBrush? _eraserFor(String? id) {
    final base = brushes.where((b) => b.id == id).firstOrNull;
    return base == null
        ? null
        : _eraserTips.putIfAbsent(
            base.id,
            () => LibraryBrush.fromPackage(base.package()),
          );
  }

  bool get finger => gestures.drag == FingerDrag.draw;
  set finger(bool enabled) {
    if (finger == enabled) return;
    gestures.drag = enabled ? FingerDrag.draw : FingerDrag.navigate;
  }

  bool assignPin(int slot, String id) {
    // Slots in the dock are compacted while a pin is hidden. Keep its saved
    // slot and replacement history intact for when the artist restores it.
    final visible = pinnedTips;
    if (slot < 0 || slot >= visible.length || _hiddenTips.contains('draw:brush:$id')) return false;
    slot = _pins.indexOf(visible[slot].id);
    if (slot < 0 ||
        slot >= _pins.length ||
        _pins[slot] == id ||
        !brushes.any((brush) => brush.id == id)) {
      return false;
    }
    final earlier = _pins.indexOf(id);
    final previous = _pins[slot];
    final history = _pinHistory[slot];
    history.remove(previous);
    history.add(previous);
    if (history.length > 20) history.removeAt(0);
    _pins[slot] = id;
    if (earlier >= 0) {
      final occupied = _pins.toSet();
      _pins[earlier] =
          [
                ..._pinHistory[earlier].reversed,
                ...starterPins,
                ...brushes.map((brush) => brush.id),
              ]
              .where(
                (candidate) =>
                    !occupied.contains(candidate) &&
                    brushes.any((brush) => brush.id == candidate),
              )
              .firstOrNull ??
          previous;
    }
    return true;
  }

  bool movePin(String id, int direction) {
    final visible = pinnedTips;
    final from = visible.indexWhere((b) => b.id == id), to = from + direction;
    if (from < 0 || direction.abs() != 1 || to < 0 || to >= visible.length) {
      return false;
    }
    return moveInShelf('/pins', id, visible[to].id);
  }

  void _restorePins(Object? ids, Object? history) {
    final available = brushes.map((brush) => brush.id).toSet();
    if (ids is! List) return;
    final selected = <String>{};
    final previous = <List<String>>[];
    for (var i = 0; i < ids.length && i < 200; i++) {
      final id = ids[i];
      if (id is! String || !available.contains(id) || !selected.add(id))
        continue;
      final entries = history is List && i < history.length ? history[i] : null;
      previous.add(
        entries is List
            ? entries
                  .whereType<String>()
                  .where(available.contains)
                  .take(20)
                  .toList()
            : <String>[],
      );
    }
    for (final id in starterPins) {
      if (selected.length >= starterPins.length) break;
      if (available.contains(id) && selected.add(id)) previous.add([]);
    }
    _pins
      ..clear()
      ..addAll(selected);
    _pinHistory
      ..clear()
      ..addAll(previous);
  }

  static List? _nativeList(Object? value) {
    if (value is String) {
      try {
        value = jsonDecode(value);
      } on FormatException {
        return null;
      }
    }
    return value is List ? value : null;
  }

  void _restoreNativePins(Map? legacy) {
    final slots = _nativeList(legacy?['dock']);
    if (slots == null || slots.any((s) => s is! List || s.isEmpty)) {
      _restorePins(_nativeList(legacy?['legacyPins']), null);
      return;
    }
    final rows = slots.take(200).cast<List>().toList();
    final available = brushes.map((b) => b.id).toSet();
    final occupied = rows.map((row) => row.first).whereType<String>().toSet();
    final ids = <String>[], histories = <List<String>>[];
    for (final row in rows) {
      final history = row
          .skip(1)
          .whereType<String>()
          .where(available.contains)
          .take(20);
      final id =
          row.first ??
          [...history, ...starterPins, ...available]
              .where(
                (candidate) =>
                    available.contains(candidate) && occupied.add(candidate),
              )
              .firstOrNull;
      if (id is! String || !available.contains(id)) continue;
      ids.add(id);
      histories.add(history.toList().reversed.toList());
    }
    _restorePins(ids, histories);
  }

  String _id() =>
      'user-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x7fffffff)}';

  LibraryBrush create(String name, LibraryBrush base) {
    final title = name.trim();
    if (title.isEmpty || title.length > 60 || custom.length >= 200)
      throw const FormatException(
        'Use a tip name of 1–60 characters. The library holds 200 custom tips.',
      );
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
    if (!custom.remove(id)) return false;
    brushes.removeWhere((brush) => brush.id == id);
    _hiddenTips.remove('draw:brush:$id');
    _ownedDefaults.remove(id);
    favorites.remove(id);
    _libraryOrder.remove(id);
    _eraserTips.remove(id);
    if (penId == id) penId = null;
    if (eraserId == id) eraserId = null;
    for (final members in categories.values) {
      members.remove(id);
    }
    for (final history in _pinHistory) {
      history.remove(id);
    }
    final slot = _pins.indexOf(id);
    if (slot >= 0) {
      final available = brushes.map((b) => b.id).toSet()..removeAll(_pins);
      final replacement = [
        ..._pinHistory[slot].reversed,
        ...starterPins,
        ...available,
      ].where(available.contains).firstOrNull;
      if (replacement == null) {
        _pins.removeAt(slot);
        _pinHistory.removeAt(slot);
      } else {
        _pins[slot] = replacement;
      }
    }
    return true;
  }

  bool showDockPins = true;

  bool hasCategory(String name) => categories.keys.any(
    (existing) => existing.toLowerCase() == name.trim().toLowerCase(),
  );

  // Restoring a starter is additive, including when the artist has edited
  // a group under its original name.
  void addStarterGroup(String template) {
    final available = brushes.map((brush) => brush.id).toSet();
    final ids = starterTipGroups[template]!.where(available.contains).toSet();
    if (ids.isEmpty) return;
    var name = template;
    for (var n = 2; hasCategory(name); n++) {
      name = '$template $n';
    }
    category(name);
    categories[name]!.addAll(ids);
  }

  void category(String name) {
    if (name.trim().isEmpty ||
        name.trim().length > 80 ||
        categories.length >= 64 && !categories.containsKey(name.trim()))
      throw const FormatException(
        'Use a category name of 1–80 characters. The library holds 64 categories.',
      );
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
    target..clear()..addAll(ids);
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
    if (custom.length + installed.length > 200)
      throw const FormatException('The library holds 200 custom tips.');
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
    custom.addAll(installed.map((brush) => brush.id));
    if (group != null) categories[group]!.addAll(memberIds);
    return members;
  }

  static final _pendingWrites = <String, Future<void>>{};

  // Decode textures on a worker. A damaged legacy file must not prevent the
  // editor from opening its existing shared brushes.
  static List<({LibraryBrush brush, bool owned})>? _readNativeLibrary(
    String path,
  ) {
    final file = File(path);
    if (file.lengthSync() > 32 * 1024 * 1024) return null;
    final entries = jsonDecode(file.readAsStringSync());
    if (entries is! List || entries.length > 200) return null;
    final tips = <({LibraryBrush brush, bool owned})>[];
    for (final entry in entries) {
      final data = Map<String, dynamic>.from(entry as Map);
      final owned = data.remove('ownsDefault') == true;
      final reset = data.remove('resetPreset');
      final current = LibraryBrush.fromPackage(data);
      if (reset is Map<String, dynamic>) {
        if (reset['id'] != current.id) return null;
        final baseline = LibraryBrush.fromPackage({
          ...reset,
          for (final key in ['name', 'author', 'description']) key: data[key],
        })..restore(current.preferences());
        tips.add((brush: baseline, owned: owned));
      } else {
        tips.add((brush: current, owned: owned));
      }
    }
    return tips;
  }

  Future<void> _importNativeFile(String path) async {
    try {
      if (!await File(path).exists()) return;
      final entries = await Isolate.run(() => _readNativeLibrary(path));
      if (entries == null) return;
      final known = brushes.map((b) => b.id).toSet();
      final incoming = entries.where((e) => known.add(e.brush.id)).toList();
      if (custom.length + incoming.length > 200) return;
      for (final entry in incoming) {
        brushes.add(entry.brush);
        custom.add(entry.brush.id);
        if (entry.owned) _ownedDefaults.add(entry.brush.id);
      }
      _importedNativeLibrary = true;
    } on FormatException {
      return;
    } on FileSystemException {
      return;
    } on TypeError {
      return;
    }
  }

  static void _restoreNativeTip(
    LibraryBrush tip,
    Object? package,
    Map? tuning,
    String prefix,
  ) {
    if (package is String) {
      try {
        final packed = LibraryBrush.fromPackage(
          jsonDecode(package) as Map<String, dynamic>,
        );
        if (packed.id == tip.id) tip.restore(packed.preferences());
      } on FormatException {
        // Independently saved adjustments can still be restored.
      } on TypeError {
        // Ignore obsolete packages with incompatible field types.
      }
    }
    if (tuning == null) return;
    const numeric = {
      'size': 'size',
      'opacity': 'opacity',
      'hardness': 'hardness',
      'pencil_point_size': 'pointSize',
      'pencil_grain': 'grain',
      'pencil_tilt_sensitivity': 'tiltSensitivity',
      'pencil_shade_size': 'shadeSize',
      'pencil_shade_opacity': 'shadeOpacity',
      'pencil_shade_start': 'shadeStart',
      'pencil_shade_transition': 'shadeTransition',
      'pressure_size_start': 'minWidth',
      'pressure_size_exponent': 'widthExponent',
      'pressure_opacity_start': 'minOpacity',
      'pressure_opacity_exponent': 'opacityExponent',
      'speed_taper_amount': 'speedTaper',
    };
    tip.restore({
      for (final e in numeric.entries)
        if (tuning[prefix + e.key] is num) e.value: tuning[prefix + e.key],
      if (tuning['${prefix}pressure_size'] == false) 'minWidth': 1,
      if (tuning['${prefix}pressure_opacity'] == false) 'minOpacity': 1,
      if (tuning['${prefix}speed_taper'] == false) 'speedTaper': 0,
      if (tuning['${prefix}pencil_tilt_mode'] is String)
        'gradualTilt': tuning['${prefix}pencil_tilt_mode'] == 'GRADUAL',
    });
  }

  void _restoreNativeTuning(Map legacy, Map prefs) {
    final android = legacy['androidTuning'] as Map?;
    final pens = legacy['penPackages'] as Map?,
        erasers = legacy['eraserPackages'] as Map?;
    final sharedPens = prefs['presets'] as Map? ?? const {};
    final sharedErasers = prefs['eraserTips'] as Map? ?? const {};
    for (final brush in brushes) {
      final id = brush.id;
      if (!sharedPens.containsKey(id)) {
        _restoreNativeTip(
          brush,
          pens?[id] ?? android?['preset_$id'],
          android,
          'brush_${id}_',
        );
        if (id == legacy['penId'])
          brush.restore({
            'size': legacy['penSize'],
            'opacity': legacy['penOpacity'],
          });
      }
      if (!sharedErasers.containsKey(id) &&
          (erasers?[id] != null || id == legacy['eraserId'])) {
        final eraser = LibraryBrush.fromPackage(brush.package());
        _restoreNativeTip(eraser, erasers?[id], android, 'eraser_');
        _eraserTips[id] = eraser;
      }
    }
    String? available(Object? id) =>
        brushes.any((brush) => brush.id == id) ? id as String : null;
    if (!prefs.containsKey('penId')) penId = available(legacy['penId']);
    if (!prefs.containsKey('eraserId'))
      eraserId = available(legacy['eraserId']);
    final saved = prefs['tipAdjustments'] as Map? ?? const {};
    if (!saved.containsKey('screenSize') && android?['size_unit'] is String) {
      tips.useScreenSize = android!['size_unit'] == 'SCREEN_DP';
    }
    final size = android?['eraser_size'], opacity = android?['eraser_opacity'];
    if (size is num && size.isFinite)
      tips.sizes.putIfAbsent('eraser', () => size.toDouble().clamp(1, 65536));
    if (opacity is num && opacity.isFinite)
      tips.opacities.putIfAbsent(
        'eraser',
        () => opacity.toDouble().clamp(.05, 1),
      );
  }

  PixelTip? pixelTool(LibraryBrush? brush) =>
      brush == null || custom.contains(brush.id)
      ? null
      : PixelTip.values.where((tip) => tip.id == brush.id).firstOrNull;

  Future<BrushPreferences> factoryShelf() async {
    final catalog = await rootBundle.loadString(
      'assets/brushes/android_presets.json',
    );
    final pack = await _experimentalPack();
    return BrushPreferences(file, LibraryBrush.parse(catalog))
      .._addPixelTools()
      .._addExperimental(pack);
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

  static (BrushPreferences, Map<String, dynamic>, Map<String, dynamic>)
  _readSaved(File file, String catalog, Uint8List experimental) {
    final result = BrushPreferences(file, LibraryBrush.parse(catalog));
    Map<String, dynamic> savedGestures = {};
    Map<String, dynamic> prefs = {};
    if (file.existsSync()) {
      prefs = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      if (prefs['finger'] case final bool finger) {
        result.finger = finger;
        savedGestures['drag'] = result.gestures.drag.name;
      }
      if (prefs['gestures'] case final Map<String, dynamic> saved) {
        savedGestures.addAll(saved);
        result.gestures.restore(saved);
      }
      if (prefs['layerPreviews'] case final Map<String, dynamic> saved) {
        result.layerPreviews = (
          background: LayerPreviewBackground.values.asNameMap()[saved['background']] ??
              defaultLayerPreviews.background,
          artworkOnly: saved['artworkOnly'] == true,
        );
      }
      if (prefs['tipAdjustments'] case final Map<String, dynamic> saved) {
        result.tips.restore(saved);
      }
      final entries = prefs['custom'] as List? ?? [];
      // Older versions could migrate four retired presets into a full library.
      if (entries.length > 200 + _retiredIds.length)
        throw const FormatException('Too many saved tips.');
      for (final item in entries.cast<Map<String, dynamic>>()) {
        if (_retiredIds.contains(item['id'])) continue;
        if (result.custom.length >= 200)
          throw const FormatException('Too many saved tips.');
        final brush = LibraryBrush.fromPackage(item);
        if (result.brushes.any((b) => b.id == brush.id))
          throw const FormatException('Duplicate saved tip.');
        result.brushes.add(brush);
        result.custom.add(brush.id);
      }
      result._addPixelTools();
      result._addExperimental(experimental);
      result._ownedDefaults.addAll(
        (prefs['ownedDefaults'] as List? ?? []).whereType<String>().where(
          result.custom.contains,
        ),
      );
      if (prefs['nibSlots'] case final Map<String,dynamic> slots) {
        for (final entry in slots.entries) {
          if (entry.value case final int index) result._nibSlots[entry.key] = index;
        }
      }
      result._hiddenTips.addAll((prefs['hiddenTips'] as List? ?? []).whereType<String>());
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
      result._restorePins(prefs['pins'], prefs['pinHistory']);
      for (final entry
          in (prefs['categories'] as Map<String, dynamic>? ?? {}).entries) {
        final members = (entry.value as List).whereType<String>().toSet()
          ..removeAll(_retiredIds);
        if (entry.key == 'Fluids' && members.isEmpty &&
            (entry.value as List).isNotEmpty) continue;
        result.category(entry.key);
        result.categories[entry.key]!.addAll(members);
      }
      final defaults = prefs['categoryDefaults'];
      if (defaults is Map) {
        for (final entry in result.categories.entries) {
          final id = defaults[entry.key];
          if (id is String && entry.value.contains(id)) result.categoryDefaults[entry.key] = id;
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
        final values = result.pixelTool(brush) == null ? saved[brush.id] : null;
        if (values is Map<String, dynamic>) {
          // Upgrade only retired factory variants. A custom outline or a
          // deliberately edited stamp retains its own behavior.
          if (brush.style == TipStyle.soap && result._experimental.contains(brush.id) &&
              prefs['soapBubble'] != true && (values['bubble'] == true ||
                values['stamp'] is Map && prefs['bubbleOutline'] != true)) {
            brush.restore({...values, 'bubble': 'soap'}..remove('stamp'));
          } else {
            brush.restore(values);
          }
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
            !result._eraserTips.containsKey(result.eraserId ?? 'jetpack-round-v1')) {
          final prior = erasers[old];
          result.editorEraser?.restore({
            'size': prior is Map ? prior['size'] : result.tips.sizes['eraser'],
            'opacity': prior is Map ? prior['opacity'] : result.tips.opacities['eraser'],
          });
        }
      }
    } else {
      result._addPixelTools();
      result._addExperimental(experimental);
    }
    return (result, prefs, savedGestures);
  }

  static Future<BrushPreferences> load(Directory directory) async {
    final source = await rootBundle.loadString(
      'assets/brushes/android_presets.json',
    );
    final experimental = await _experimentalPack();
    final file = File('${directory.path}/brushes.json');
    await _pendingWrites[file.absolute.path];
    final (result, prefs, savedGestures) = await Isolate.run(
      () => _readSaved(file, source, experimental),
    );
    result.activity = await StudioActivity.open(directory);
    final readTuning = prefs['checkedNativeTuning'] != true;
    result._checkedNativeTuning = !readTuning;
    result._importedNativeLibrary = prefs['importedNativeLibrary'] == true;
    if (readTuning ||
        !result._importedNativeLibrary ||
        !prefs.containsKey('favorites') ||
        !prefs.containsKey('libraryOrder') ||
        !prefs.containsKey('categories') ||
        !prefs.containsKey('pins')) {
      Map<dynamic, dynamic>? legacy;
      try {
        legacy = await const MethodChannel(
          'dev.tipstroke/media',
        ).invokeMapMethod('legacyBrushLibrary', {'readTuning': readTuning});
      } on MissingPluginException {
        // The standalone editor has no native library.
      } on PlatformException {
        // A host preference read can be retried on the next open.
      }
      if (!result._importedNativeLibrary && legacy?['path'] is String) {
        await result._importNativeFile(legacy!['path'] as String);
      }
      if (readTuning && legacy != null) {
        result._restoreNativeTuning(legacy, prefs);
        result._checkedNativeTuning = true;
      }
      if (!prefs.containsKey('pins')) result._restoreNativePins(legacy);
      if (!prefs.containsKey('categories')) {
        final categories = _nativeList(legacy?['categories']);
        if (categories is List) {
          for (final item in categories.take(64).whereType<Map>()) {
            final name = item['name'], members = item['tips'];
            if (name is! String ||
                name.trim().isEmpty ||
                name.trim().length > 80 ||
                members is! List)
              continue;
            result.category(name);
            result.categories[name.trim()]!.addAll(
              members.whereType<String>().take(200),
            );
            if (item['showInDock'] == false)
              result.hiddenDockCategories.add(name.trim());
          }
        }
      }
      Iterable<String> ids(String key) {
        final value = _nativeList(legacy?[key]);
        if (value == null) return const [];
        return value
            .whereType<String>()
            .where((id) => id.isNotEmpty)
            .toSet()
            .take(200);
      }

      if (!prefs.containsKey('favorites')) {
        result.favorites.addAll(legacy?['favorites'] == null
            ? const ['pencil-v1', 'ink-v1', 'airbrush-v1']
            : ids('favorites'));
      }
      if (!prefs.containsKey('libraryOrder'))
        result._libraryOrder.addAll(ids('libraryOrder'));
    }
    result.showDockPins = prefs['showDockPins'] != false;
    if (prefs['starterTipGroupsAdded'] != true) {
      // Existing names, membership, visibility and order belong to the artist.
      for (final name in starterTipGroups.keys) {
        if (result.categories.length >= 64) break;
        if (!result.hasCategory(name)) result.addStarterGroup(name);
      }
    }
    if (!savedGestures.containsKey('primary') ||
        !savedGestures.containsKey('secondary')) {
      final legacy = await StylusHost.legacyButtonMappings();
      result.gestures.restore({
        for (final key in ['primary', 'secondary'])
          if (!savedGestures.containsKey(key) && legacy.containsKey(key))
            key: legacy[key],
      });
    }
    const nativeDrawingKeys = [
      'drag',
      'hold',
      'two',
      'three',
      'focusedDrawing',
      'rotationLocked',
      'hover',
      'holdMs',
      'fillAnimationMs',
      'smudge',
      'imageSnapping',
      'imageSnapAngle',
      'imageSnapStrength',
    ];
    if (nativeDrawingKeys.any((key) => !savedGestures.containsKey(key))) {
      final legacy = await StylusHost.legacyDrawingPreferences();
      result.gestures.restore({
        for (final key in nativeDrawingKeys)
          if (!savedGestures.containsKey(key) && legacy.containsKey(key))
            key: legacy[key],
      });
    }
    return result;
  }

  static Future<void> _writeSnapshot(
    String path,
    Map<String, dynamic> snapshot,
  ) => Isolate.run(() {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final tmp = File('$path.tmp');
    tmp.writeAsStringSync(jsonEncode(snapshot), flush: true);
    tmp.renameSync(path);
  });

  Future<void> get drained async {
    await Future.wait([activity.drained, if (_pendingWrites[file.absolute.path] case final write?) write]);
  }

  Future<void> save() {
    final snapshot = <String, dynamic>{
      'soapBubble': true,
      'finger': finger,
      'gestures': gestures.toJson(),
      'layerPreviews': {
        'background': layerPreviews.background.name,
        'artworkOnly': layerPreviews.artworkOnly,
      },
      'tipAdjustments': tips.toJson(),
      'penId': penId,
      'eraserId': eraserId,
      'penNib': penNib,
      'eraserTips': {
        for (final e in _eraserTips.entries) e.key: e.value.preferences(),
      },
      if (_importedNativeLibrary) 'importedNativeLibrary': true,
      if (_checkedNativeTuning) 'checkedNativeTuning': true,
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
      'showDockPins': showDockPins,
      'pins': List.of(_pins),
      'pinHistory': [for (final entries in _pinHistory) List.of(entries)],
      'categoryDefaults': {
        for (final e in categoryDefaults.entries)
          if (categories[e.key]?.contains(e.value) == true) e.key: e.value,
      },
      'hiddenDockCategories': hiddenDockCategories.toList(),
      'categories': {
        for (final e in categories.entries) e.key: e.value.toList(),
      },
      'presets': {
        for (final brush in brushes) brush.id: brush.preferences(),
      },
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
