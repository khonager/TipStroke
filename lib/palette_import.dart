import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'quick_crop.dart';

const paletteByteLimit = 256 * 1024;
const _invalid = FormatException(
  'Invalid palette. Check the file and try again.',
);
typedef PaletteDraft = ({String name, List<int> colors});

String paletteName(String filename) {
  final stem = filename.replaceFirst(RegExp(r'\.[^.]*$'), '').trim();
  return stem.isEmpty ? 'Imported palette' : stem;
}

PaletteDraft parsePalette(String filename, Uint8List bytes) {
  if (bytes.length > paletteByteLimit)
    throw const FormatException('Choose a palette under 256 KiB.');
  final colors = <int>{};
  void add(int rgb) {
    colors.add(0xff000000 | rgb);
    if (colors.length > 64)
      throw const FormatException(
        'Choose a palette with up to 64 distinct colors.',
      );
  }

  var name = paletteName(filename);
  final ext = filename.split('.').last.toLowerCase();
  if (ext == 'ase') {
    name = _readAse(ByteData.sublistView(bytes), add) ?? name;
  } else if (['gpl', 'hex', 'txt'].contains(ext)) {
    final String text;
    try {
      text = utf8.decode(bytes).trim();
    } on FormatException {
      throw _invalid;
    }
    if (ext == 'gpl') {
      final lines = const LineSplitter().convert(text);
      if (lines.firstOrNull != 'GIMP Palette') throw _invalid;
      var i = 1;
      if (i < lines.length && lines[i].startsWith('Name:')) {
        final label = lines[i++].substring(5).trim();
        if (label.isNotEmpty) name = label;
        if (i < lines.length && lines[i].startsWith('Columns:')) {
          final columns = int.tryParse(lines[i++].substring(8).trim());
          if (columns == null || columns < 0 || columns > 256) throw _invalid;
        }
      }
      final row = RegExp(r'^(\d{1,3})\s+(\d{1,3})\s+(\d{1,3})(?:\s|$)');
      for (final line in lines.skip(i)) {
        final entry = line.trim();
        if (entry.isEmpty || entry.startsWith('#')) continue;
        final match = row.firstMatch(entry);
        if (match == null) throw _invalid;
        var rgb = 0;
        for (var j = 1; j <= 3; j++) {
          final value = int.parse(match[j]!);
          if (value > 255) throw _invalid;
          rgb = (rgb << 8) | value;
        }
        add(rgb);
      }
    } else {
      final hex = RegExp(r'^#?[a-fA-F0-9]{6}$');
      for (final token in text.split(RegExp(r'[,\s]+'))) {
        if (!hex.hasMatch(token))
          throw const FormatException(
            'Use six-digit hex colors separated by spaces, commas or lines.',
          );
        add(int.parse(token.replaceFirst('#', ''), radix: 16));
      }
    }
  } else {
    throw const FormatException(
      'Choose a GIMP .gpl, RGB .ase, .hex or .txt palette.',
    );
  }
  if (colors.isEmpty ||
      name.length > 256 ||
      name.contains(RegExp(r'[\x00-\x1f]')))
    throw _invalid;
  return (name: name, colors: colors.toList());
}

String? _readAse(ByteData data, void Function(int) add) {
  var offset = 0, end = data.lengthInBytes;
  int take(int length) {
    final at = offset;
    offset += length;
    if (offset > end) throw _invalid;
    return at;
  }

  int short() => data.getUint16(take(2));
  int word() => data.getUint32(take(4));
  int channel() {
    final value = data.getFloat32(take(4));
    if (!value.isFinite || value < 0 || value > 1) throw _invalid;
    return (value * 255).round();
  }

  if (word() != 0x41534546 || word() != 0x00010000) throw _invalid;
  final count = word();
  String? group;
  var depth = 0;
  for (var i = 0; i < count; i++) {
    final type = short(), length = word();
    if (offset + length > end) throw _invalid;
    end = offset + length;
    if (type == 0xc002) {
      if (--depth < 0) throw _invalid;
    } else {
      final size = short();
      final label = String.fromCharCodes([
        for (var j = 1; j < size; j++) short(),
      ]).trim();
      if (size > 0 && short() != 0) throw _invalid;
      if (type == 0xc001) {
        depth++;
        if (label.isNotEmpty) group ??= label;
      } else if (type == 1) {
        if (word() != 0x52474220)
          throw const FormatException(
            'Only RGB swatches are supported in ASE files.',
          );
        add((channel() << 16) | (channel() << 8) | channel());
        if (short() > 2) throw _invalid;
      } else {
        throw _invalid;
      }
    }
    if (offset != end) throw _invalid;
    end = data.lengthInBytes;
  }
  if (offset != end || depth != 0) throw _invalid;
  return group;
}

class _Bin {
  int weight = 0, r = 0, g = 0, b = 0;
  void sample(int rgb, int alpha) {
    weight += alpha;
    r += ((rgb >> 16) & 255) * alpha;
    g += ((rgb >> 8) & 255) * alpha;
    b += (rgb & 255) * alpha;
  }

  int get color =>
      0xff000000 |
      ((r / weight).round() << 16) |
      ((g / weight).round() << 8) |
      (b / weight).round();
}

Future<List<int>> photoPalette(ImportPhoto photo, Crop area) async {
  final image = await photo.decode(limit: 1024);
  try {
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (bytes == null)
      throw const FormatException('Could not read the image colors.');
    int project(int x, int source, int target) => (x * target / source).round();
    final left = project(
      area.left,
      photo.bounds.width,
      image.width,
    ).clamp(0, image.width - 1);
    final top = project(
      area.top,
      photo.bounds.height,
      image.height,
    ).clamp(0, image.height - 1);
    final right = math.max(
      left + 1,
      project(area.right, photo.bounds.width, image.width),
    );
    final bottom = math.max(
      top + 1,
      project(area.bottom, photo.bounds.height, image.height),
    );
    final bins = <int, _Bin>{};
    for (
      var y = top;
      y < bottom;
      y += math.max(1, (bottom - top + 191) ~/ 192)
    ) {
      for (
        var x = left;
        x < right;
        x += math.max(1, (right - left + 191) ~/ 192)
      ) {
        final rgba = bytes.getUint32((y * image.width + x) * 4);
        final alpha = rgba & 255;
        if (alpha < 20) continue;
        final rgb = rgba >>> 8;
        (bins[rgb & 0xf0f0f0] ??= _Bin()).sample(rgb, alpha);
      }
    }
    final ranked = bins.entries.toList()
      ..sort((a, b) {
        final order = b.value.weight.compareTo(a.value.weight);
        return order == 0 ? a.key.compareTo(b.key) : order;
      });
    final result = <int>[];
    for (final entry in ranked) {
      final color = entry.value.color;
      if (result.any((other) {
        int diff(int shift) =>
            ((color >> shift) & 255) - ((other >> shift) & 255);
        final r = diff(16), g = diff(8), b = diff(0);
        return r * r + g * g + b * b < 36 * 36;
      }))
        continue;
      result.add(color);
      if (result.length == 16) break;
    }
    if (result.isEmpty)
      throw const FormatException('No visible colors in this selection.');
    return result;
  } finally {
    image.dispose();
  }
}
