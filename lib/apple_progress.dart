import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'package:plist_parser/plist_parser.dart';
import 'native_import.dart' show addNativePngTile;
import 'sketch.dart';

typedef _AppleFrame = ({
  Map<int, Uint8List> tiles,
  int bytes,
  int paper,
  double opacity,
});

/// Original Apple recordings contain a flattened tile delta per action.
class AppleProgress {
  AppleProgress._(
    this.directory,
    this.width,
    this.height,
    this.count,
    this.bytes,
  );
  final Directory directory;
  final int width, height, count, bytes;
  int _cursor = -1;
  _AppleFrame? _last;

  static Future<AppleProgress?> open(Directory directory) async {
    final index = File('${directory.path}/index.json');
    if (!await index.exists()) return null;
    if (await index.length() > 4096)
      throw const FormatException('Invalid replay index.');
    final data = jsonDecode(await index.readAsString());
    if (data
        case {
          'version': 1,
          'width': final int w,
          'height': final int h,
          'count': final int count,
          'bytes': final int bytes,
        }
        when w >= 16 &&
            h >= 16 &&
            w <= 8192 &&
            h <= 8192 &&
            count >= 0 &&
            count <= 30000 &&
            bytes >= 0 &&
            bytes <= 32 * 1024 * 1024) {
      return AppleProgress._(directory, w, h, count, bytes);
    }
    throw const FormatException('Invalid Apple drawing progress.');
  }

  void releaseFrame() {
    _last = null;
    _cursor = -1;
  }

  Future<Sketch> frame(int index) async {
    RangeError.checkValidIndex(index, this, 'frame', count);
    final forward = _cursor <= index;
    final start = forward ? _cursor + 1 : 0;
    final state = start > index
        ? _last!
        : await compute(_readSteps, (
            path: directory.path,
            width: width,
            height: height,
            start: start,
            end: index,
            prior: forward ? _last : null,
            bytes: bytes,
            count: count,
          ));
    _cursor = index;
    _last = state;
    final sketch = Sketch(width: width, height: height)
      ..setBackground(state.paper, state.opacity);
    final columns = (width + 255) ~/ 256;
    for (final entry in state.tiles.entries) {
      await addNativePngTile(
        entry.value,
        (entry.key % columns) * 256,
        (entry.key ~/ columns) * 256,
        sketch,
        0,
        false,
      );
    }
    return sketch;
  }
}

_AppleFrame _readSteps(
  ({
    String path,
    int width,
    int height,
    int start,
    int end,
    _AppleFrame? prior,
    int bytes,
    int count,
  })
  args,
) {
  final columns = (args.width + 255) ~/ 256;
  final rows = (args.height + 255) ~/ 256;
  final tiles = Map<int, Uint8List>.of(args.prior?.tiles ?? {});
  var used = args.prior?.bytes ?? 0;
  var paper = 0xffffffff;
  var opacity = 1.0;
  for (var index = args.start; index <= args.end; index++) {
    final file = File(
      '${args.path}/${index.toString().padLeft(5, '0')}.action',
    );
    final size = file.lengthSync();
    used += size;
    if (size < 40 || used > args.bytes)
      throw const FormatException('Invalid replay step size.');
    final step = PlistParser().parseBinaryBytes(file.readAsBytesSync());
    if (step
        case {
          'paper': final int color,
          'opacity': final num alpha,
          'reset': final bool reset,
          'patches': final List patches,
        }
        when alpha.isFinite &&
            alpha >= 0 &&
            alpha <= 1 &&
            patches.length <= 1024) {
      paper = color;
      opacity = alpha.toDouble();
      if (reset) tiles.clear();
      for (final patch in patches) {
        if (patch case {
          'tile': {'x': final int x, 'y': final int y},
        } when x >= 0 && x < columns && y >= 0 && y < rows) {
          final key = y * columns + x;
          final png = patch['png'];
          if (png == null) {
            tiles.remove(key);
          } else if (png is Uint8List && png.length <= 2 * 1024 * 1024) {
            tiles[key] = png;
          } else {
            throw const FormatException('Invalid replay image.');
          }
        } else {
          throw const FormatException('Invalid replay tile coordinates.');
        }
      }
    } else {
      throw const FormatException('Invalid Apple replay step.');
    }
  }
  if (args.end == args.count - 1 && used != args.bytes) {
    throw const FormatException('Incomplete Apple drawing progress.');
  }
  return (tiles: tiles, bytes: used, paper: paper, opacity: opacity);
}
