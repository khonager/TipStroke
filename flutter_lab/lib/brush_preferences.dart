import 'stylus_input.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'brush_exchange.dart';
import 'gesture_options.dart';
import 'tip_adjustments.dart';
import 'package:flutter/services.dart';
import 'brush_catalog.dart';

class BrushPreferences {
  BrushPreferences(this.file, this.brushes);
  final File file;
  final List<LibraryBrush> brushes;
  final favorites = <String>{}, custom = <String>{};
  final categories = <String, Set<String>>{};
  final gestures = GestureOptions();
  final tips = TipAdjustments();
  String? penId, eraserId;
  String penNib = 'direct';
  final _eraserTips = <String, LibraryBrush>{};
  LibraryBrush? get penTip => brushes.where((b) => b.id == penId).firstOrNull;
  LibraryBrush? get eraserTip {
    final base = brushes.where((b) => b.id == eraserId).firstOrNull;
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

  String _id() =>
      'user-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(0x7fffffff)}';

  LibraryBrush create(String name, LibraryBrush base) {
    final title = name.trim();
    if (title.isEmpty || title.length > 60 || brushes.length >= 200)
      throw const FormatException(
        'Use a brush name of 1–60 characters. The library holds 200 tips.',
      );
    final b = LibraryBrush.fromPackage({
      ...base.package(),
      'name': title,
      'id': _id(),
    });
    brushes.add(b);
    custom.add(b.id);
    return b;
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

  List<LibraryBrush> importFile(Uint8List bytes) {
    final incoming = decodeBrushFile(bytes);
    if (brushes.length + incoming.brushes.length > 200)
      throw const FormatException('The library holds 200 tips.');
    final ids = brushes.map((b) => b.id).toSet();
    final added = [
      for (final b in incoming.brushes)
        if (ids.add(b.id))
          b
        else
          LibraryBrush.fromPackage({...b.package(), 'id': _id()}),
    ];
    if (incoming.group != null) category(incoming.group!);
    brushes.addAll(added);
    custom.addAll(added.map((b) => b.id));
    if (incoming.group != null)
      categories[incoming.group]!.addAll(added.map((b) => b.id));
    return added;
  }

  Future<void> _lastWrite = Future.value();

  static Future<BrushPreferences> load(Directory directory) async {
    final source = await rootBundle.loadString(
      'assets/brushes/android_presets.json',
    );
    final result = BrushPreferences(
      File('${directory.path}/brushes.json'),
      LibraryBrush.parse(source),
    );
    Map<String, dynamic> savedGestures = {};
    if (await result.file.exists()) {
      final prefs =
          jsonDecode(await result.file.readAsString()) as Map<String, dynamic>;
      result.finger = prefs['finger'] as bool? ?? true;
      if (prefs['gestures'] case final Map<String, dynamic> saved) {
        savedGestures = saved;
        result.gestures.restore(saved);
      }
      if (prefs['tipAdjustments'] case final Map<String, dynamic> saved) {
        result.tips.restore(saved);
      }
      final entries = prefs['custom'] as List? ?? [];
      if (entries.length > 200 - result.brushes.length)
        throw const FormatException('Too many saved tips.');
      for (final item in entries.cast<Map<String, dynamic>>()) {
        final brush = LibraryBrush.fromPackage(item);
        if (result.brushes.any((b) => b.id == brush.id))
          throw const FormatException('Duplicate saved tip.');
        result.brushes.add(brush);
        result.custom.add(brush.id);
      }
      result.favorites.addAll(
        (prefs['favorites'] as List? ?? []).whereType<String>(),
      );
      for (final entry
          in (prefs['categories'] as Map<String, dynamic>? ?? {}).entries) {
        result.category(entry.key);
        result.categories[entry.key]!.addAll(
          (entry.value as List).whereType<String>(),
        );
      }
      result.penId = prefs['penId'] as String?;
      result.eraserId = prefs['eraserId'] as String?;
      result.penNib = prefs['penNib'] as String? ?? 'direct';
      final erasers = prefs['eraserTips'] as Map<String, dynamic>? ?? {};
      final saved = prefs['presets'] as Map<String, dynamic>? ?? {};
      for (final brush in result.brushes) {
        final values = saved[brush.id];
        if (values is Map<String, dynamic>) brush.restore(values);
        if (erasers[brush.id] case final Map<String, dynamic> values) {
          result._eraserTips[brush.id] = LibraryBrush.fromPackage(
            brush.package(),
          )..restore(values);
        }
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
    return result;
  }

  Future<void> save() {
    final json = jsonEncode({
      'finger': finger,
      'gestures': gestures.toJson(),
      'tipAdjustments': tips.toJson(),
      'penId': penId,
      'eraserId': eraserId,
      'penNib': penNib,
      'eraserTips': {
        for (final e in _eraserTips.entries) e.key: e.value.preferences(),
      },
      'custom': [
        for (final b in brushes)
          if (custom.contains(b.id)) b.source,
      ],
      'favorites': favorites.toList(),
      'categories': {
        for (final e in categories.entries) e.key: e.value.toList(),
      },
      'presets': {for (final brush in brushes) brush.id: brush.preferences()},
    });
    final write = _lastWrite.then((_) async {
      await file.parent.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(json, flush: true);
      await tmp.rename(file.path);
    });
    _lastWrite = write.catchError((Object _) {});
    return write;
  }
}
