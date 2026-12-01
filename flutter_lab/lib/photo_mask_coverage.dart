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

  void deposit(int x, int y, double amount, {required bool accumulate}) {
    final alpha = (255 * amount.clamp(0, 1)).round();
    if (alpha == 0) return;
    final tile = _tiles.putIfAbsent((
      x: x ~/ 256,
      y: y ~/ 256,
    ), _CoverageTile.new);
    tile.add(x % 256, y % 256, alpha, accumulate);
  }

  void drawTile(Canvas canvas, ({int x, int y}) key, Paint paint) {
    final tile = _tiles[key];
    if (tile == null) return;
    canvas.saveLayer(const Rect.fromLTWH(0, 0, 256, 256), paint);
    canvas.drawPicture(tile.picture);
    canvas.restore();
  }

  void dispose() {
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
  void add(int x, int y, int amount, bool accumulate) {
    final index = y * 256 + x, old = alpha[index];
    final next = accumulate
        ? old + ((255 - old) * amount / 255).round()
        : math.max(old, amount);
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
