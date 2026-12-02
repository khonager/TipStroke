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
      preset('Full HD', 1920, 1080),
      preset('Square', 2048, 2048),
      preset('4K UHD', 3840, 2160),
      preset('Manga page (A4, 300 dpi)', 2480, 3508),
      preset('Manga panel', 1200, 1800),
      preset('Small icon', 64, 64),
      preset('App icon', 256, 256),
      preset('Large icon', 512, 512),
      for (final n in [16, 32, 64, 128]) preset('Pixel art $n', n, n),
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
