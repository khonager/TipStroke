import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// One eraser pass in source pixels. The editor preview and mask encoder draw
/// the same cached coverage. Untouched image tiles never allocate a buffer.
class PhotoMaskCoverage {
  PhotoMaskCoverage(this.width, this.height);
  final int width, height;
  final _tiles = <({int x, int y}), _CoverageTile>{};
  Iterable<({int x, int y})> get keys => _tiles.keys;

  Iterable<Rect> get touchedBounds sync* {
    for (final entry in _tiles.entries) {
      final tile = entry.value;
      final left = entry.key.x * 256, top = entry.key.y * 256;
      yield Rect.fromLTRB(
        (left + tile.x0).toDouble(),
        (top + tile.y0).toDouble(),
        (left + tile.x1 + 1).toDouble(),
        (top + tile.y1 + 1).toDouble(),
      );
    }
  }

  int alphaAt(int x, int y) {
    if (x < 0 || y < 0 || x >= width || y >= height) return 0;
    return _tiles[(x: x ~/ 256, y: y ~/ 256)]?.alpha[(y % 256) * 256 +
            x % 256] ??
        0;
  }

  /// Fully covered interior of a hard eraser dab, clipped to this mask.
  void coverSpan(int y, int start, int end) {
    if (y < 0 || y >= height) return;
    end = math.min(end, width);
    for (var x = math.max(0, start); x < end;) {
      final tile = _tiles.putIfAbsent((x: x ~/ 256, y: y ~/ 256), _CoverageTile.new);
      final count = math.min(end - x, 256 - x % 256);
      tile.cover(x % 256, y % 256, count);
      x += count;
    }
  }

  void deposit(int x, int y, double amount, {required bool accumulate}) {
    if (x < 0 || y < 0 || x >= width || y >= height) return;
    amount = amount.clamp(0, 1);
    if ((255 * (1 - amount)).round() == 255) return;
    final tile = _tiles.putIfAbsent((
      x: x ~/ 256,
      y: y ~/ 256,
    ), _CoverageTile.new);
    tile.add(x % 256, y % 256, amount, accumulate);
  }

  void drawTile(Canvas canvas, ({int x, int y}) key, Paint paint) {
    final tile = _tiles[key];
    if (tile == null) return;
    canvas.saveLayer(const Rect.fromLTWH(0, 0, 256, 256), paint);
    canvas.drawPicture(tile.picture);
    canvas.restore();
  }

  void dispose() => clear();

  void clear() {
    for (final tile in _tiles.values) {
      tile.cached?.dispose();
    }
    _tiles.clear();
  }
}

class _CoverageTile {
  final alpha = Uint8List(256 * 256);
  int x0 = 256, y0 = 256, x1 = -1, y1 = -1;
  Picture? cached;
  void cover(int x, int y, int count) {
    final start = y * 256 + x;
    alpha.fillRange(start, start + count, 255);
    cached?.dispose();
    cached = null;
    x0 = math.min(x, x0);
    y0 = math.min(y, y0);
    x1 = math.max(x1, x + count - 1);
    y1 = math.max(y, y1);
  }

  void add(int x, int y, double amount, bool accumulate) {
    final index = y * 256 + x, old = alpha[index];
    final next = accumulate
        ? 255 - ((255 - old) * (1 - amount)).round()
        : math.max(old, 255 - (255 * (1 - amount)).round());
    if (next == old) return;
    alpha[index] = next;
    cached?.dispose();
    cached = null;
    x0 = math.min(x, x0);
    y0 = math.min(y, y0);
    x1 = math.max(x, x1);
    y1 = math.max(y, y1);
  }

  Picture get picture {
    if (cached != null) return cached!;
    final recorder = PictureRecorder(), paint = Paint()..isAntiAlias = false;
    final canvas = Canvas(recorder);
    for (var y = y0; y <= y1; y++) {
      var x = x0;
      while (x <= x1) {
        final start = x, a = alpha[y * 256 + x++];
        while (x <= x1 && alpha[y * 256 + x] == a) {
          x++;
        }
        if (a == 0) continue;
        paint.color = Color(a << 24);
        canvas.drawRect(
          Rect.fromLTWH(
            start.toDouble(),
            y.toDouble(),
            (x - start).toDouble(),
            1,
          ),
          paint,
        );
      }
    }
    return cached = recorder.endRecording();
  }
}
