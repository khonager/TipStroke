import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';

typedef DrawingPreset = ({String name, int width, int height});
typedef CanvasSize = ({int width, int height});

class CanvasPresets {
  CanvasPresets(this.file);
  final File file;
  final custom = <DrawingPreset>[];
  final favorites = <String>[];
  bool _importedNative = false;
  String defaultName = 'Max one-layer square';

  static Future<int?> layerMemoryAllowance() async {
    const channel = MethodChannel('dev.tipstroke/media');
    try {
      final bytes = await channel.invokeMethod<int>('canvasLayerBytes');
      return bytes != null && bytes > 0 ? bytes : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static const _sizes = <String, Map<String, DrawingPreset>>{
    'Everyday': {
      'full-hd': (name: 'Full HD', width: 1920, height: 1080),
      'square-2048': (name: 'Square', width: 2048, height: 2048),
      'uhd-4k': (name: '4K UHD', width: 3840, height: 2160),
    },
    'Comics': {
      'manga-page': (
        name: 'Manga page (A4, 300 dpi)',
        width: 2480,
        height: 3508,
      ),
      'manga-panel': (name: 'Manga panel', width: 1200, height: 1800),
    },
    'Icons': {
      'icon-64': (name: 'Small icon', width: 64, height: 64),
      'icon-256': (name: 'App icon', width: 256, height: 256),
      'icon-512': (name: 'Large icon', width: 512, height: 512),
    },
    'Pixel art': {
      'pixel-16': (name: 'Pixel art 16', width: 16, height: 16),
      'pixel-32': (name: 'Pixel art 32', width: 32, height: 32),
      'pixel-64': (name: 'Pixel art 64', width: 64, height: 64),
      'pixel-128': (name: 'Pixel art 128', width: 128, height: 128),
    },
  };

  static String category(DrawingPreset preset) {
    if (preset.name == 'Screen size' || preset.name == 'Max one-layer square')
      return 'Everyday';
    for (final group in _sizes.entries) {
      if (group.value.containsValue(preset)) return group.key;
    }
    return 'Saved';
  }

  static Future<List<DrawingPreset>> standard(Size screen) async {
    final budget = await layerMemoryAllowance() ?? 32 * 1024 * 1024;
    final w = screen.width.round().clamp(16, 8192);
    final h = screen.height.round().clamp(16, 8192);
    const tile = 256;
    final tiles = math.min(
      budget ~/ (tile * tile * 4),
      2 * w * h ~/ (tile * tile),
    );
    final side = math.sqrt(tiles.clamp(1, 1024)).floor() * tile;
    DrawingPreset preset(String name, int width, int height) =>
        (name: name, width: width, height: height);
    return [
      preset('Screen size', w, h),
      preset('Max one-layer square', side, side),
      for (final group in _sizes.values) ...group.values,
    ];
  }

  Future<void> load() async {
    final data = await file.exists()
        ? jsonDecode(await file.readAsString())
        : const [];
    _importedNative = data is Map && data['importedNative'] == true;
    final entries = data is Map ? data['custom'] ?? const [] : data;
    if (entries is! List) throw const FormatException('Invalid canvas presets');
    for (final entry in entries) {
      final decoded = switch (entry) {
        [int width, int height] => (width, height, '$width × $height'),
        {'name': String label, 'width': int width, 'height': int height} => (
          width,
          height,
          label,
        ),
        _ => null,
      };
      if (decoded == null) continue;
      final (w, h, name) = decoded;
      if (w >= 1 &&
          h >= 1 &&
          w <= 8192 &&
          h <= 8192 &&
          name.trim().isNotEmpty &&
          !custom.any((p) => p.name == name)) {
        custom.add((name: name, width: w, height: h));
      }
    }
    if (data is Map) {
      if (data['default'] is String) defaultName = data['default'];
      final pinned = data['favorites'];
      if (pinned is List)
        favorites.addAll(pinned.whereType<String>().toSet().take(8));
    }
    if (!_importedNative) {
      await _importNative(
        keepDefault: data is Map && data['default'] is String,
        keepFavorites: data is Map && data['favorites'] is List,
      );
    }
  }

  Future<void> _importNative({
    required bool keepDefault,
    required bool keepFavorites,
  }) async {
    const channel = MethodChannel('dev.tipstroke/media');
    final Map<String, dynamic>? native;
    try {
      native = await channel.invokeMapMethod<String, dynamic>(
        'legacyCanvasPresets',
      );
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    if (native == null || native.isEmpty) return;

    List list(Object? value) {
      if (value is String) {
        try {
          value = jsonDecode(value);
        } on FormatException {
          return const [];
        }
      }
      return value is List ? value : const [];
    }

    final names = {
      'screen': 'Screen size',
      'max-square': 'Max one-layer square',
      for (final sizes in _sizes.values)
        for (final e in sizes.entries) e.key: e.value.name,
    };
    final used = {...names.values, for (final p in custom) p.name};
    for (final item in list(native['custom'])) {
      if (item case {
        'id': String id,
        'name': String raw,
        'width': int w,
        'height': int h,
      }) {
        final label = raw.trim();
        if (id.isEmpty ||
            names.containsKey(id) ||
            label.isEmpty ||
            w < 16 ||
            h < 16 ||
            w > 8192 ||
            h > 8192)
          continue;
        var name = label;
        var serial = 1;
        while (used.contains(name) &&
            !custom.contains((name: name, width: w, height: h))) {
          name = serial == 1 ? '$label ($w × $h)' : '$label ($w × $h, $serial)';
          serial++;
        }
        if (used.add(name)) custom.add((name: name, width: w, height: h));
        names[id] = name;
      }
    }
    if (!keepFavorites) {
      for (final id in list(native['favorites'])) {
        final name = names[id];
        if (name != null && !favorites.contains(name)) favorites.add(name);
        if (favorites.length == 8) break;
      }
    }
    if (!keepDefault) defaultName = names[native['default']] ?? defaultName;
    _importedNative = true;
    try {
      await save();
    } on FileSystemException {
      // The chooser can still use the imported sizes. A later save retries.
    }
  }

  Future<void> save() async {
    final staged = File('${file.path}.tmp');
    await staged.writeAsString(
      jsonEncode({
        if (_importedNative) 'importedNative': true,
        'custom': [
          for (final p in custom)
            {'name': p.name, 'width': p.width, 'height': p.height},
        ],
        'default': defaultName,
        'favorites': favorites,
      }),
      flush: true,
    );
    await staged.rename(file.path);
  }
}
