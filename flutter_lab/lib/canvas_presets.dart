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

  static const _sizes = <String, List<DrawingPreset>>{
    'Everyday': [
      (name: 'Full HD', width: 1920, height: 1080),
      (name: 'Square', width: 2048, height: 2048),
      (name: '4K UHD', width: 3840, height: 2160),
    ],
    'Comics': [
      (name: 'Manga page (A4, 300 dpi)', width: 2480, height: 3508),
      (name: 'Manga panel', width: 1200, height: 1800),
    ],
    'Icons': [
      (name: 'Small icon', width: 64, height: 64),
      (name: 'App icon', width: 256, height: 256),
      (name: 'Large icon', width: 512, height: 512),
    ],
    'Pixel art': [
      (name: 'Pixel art 16', width: 16, height: 16),
      (name: 'Pixel art 32', width: 32, height: 32),
      (name: 'Pixel art 64', width: 64, height: 64),
      (name: 'Pixel art 128', width: 128, height: 128),
    ],
  };

  static String category(DrawingPreset preset) {
    if (preset.name == 'Screen size' || preset.name == 'Max one-layer square')
      return 'Everyday';
    for (final group in _sizes.entries) {
      if (group.value.contains(preset)) return group.key;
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
      for (final group in _sizes.values) ...group,
    ];
  }

  Future<void> load() async {
    if (!await file.exists()) return;
    final data = jsonDecode(await file.readAsString());
    final entries = data is Map ? data['custom'] : data;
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
  }

  Future<void> save() async {
    final staged = File('${file.path}.tmp');
    await staged.writeAsString(
      jsonEncode({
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
