part of 'world_book.dart';

enum WorldExportPhase { preparing, remix, tiles, encoding, verifying, saving }

/// A single job. Sample the real output, never rerender a thumbnail scene.
/// The PNG row budget can reduce the band height even for a square export.
class WorldExportProgress {
  WorldExportProgress(this.width, this.height) {
    final size = math.max(width, height);
    previewWidth = (width * limit ~/ size).clamp(1, width);
    previewHeight = (height * limit ~/ size).clamp(1, height);
    rgba = Uint8List(previewWidth * previewHeight * 4);
  }

  static const limit = 192;
  static int tilesFor(int width, int height) {
    final band = worldBandRows(width, _out);
    return ((width + _out - 1) ~/ _out) * ((height + band - 1) ~/ band);
  }

  final int width, height;
  late final int previewWidth, previewHeight;
  late final Uint8List rgba;
  late final total = tilesFor(width, height);
  final _watch = Stopwatch()..start();
  int get elapsedMs => _watch.elapsedMilliseconds;
  var phase = WorldExportPhase.preparing;
  int remixed = 0, commands = 0, completed = 0;
  int _started = 0;
  int right = 0, top = 0, bottom = 0;

  void beginRemix(int count) {
    commands = count;
    phase = WorldExportPhase.remix;
  }

  void beginTiles() {
    phase = WorldExportPhase.tiles;
    _started = elapsedMs;
  }

  // Unknown proof, verification and platform wait times are never projected
  // from a count of equally weighted tiles or unequal brush commands.
  int? remainingTileMs({int? nowMs}) {
    final duration = (nowMs ?? elapsedMs) - _started;
    if (phase != WorldExportPhase.tiles || completed < 3 || duration < 250) {
      return null;
    }
    return (duration * (total - completed) / completed).round();
  }

  void tile(int x, int y, int w, int h, Uint8List bytes) {
    // Sample centers in absolute output coordinates so partial edge tiles
    // and band splits have precisely the same mapping as the first tile.
    for (var py = y * previewHeight ~/ height; py < previewHeight; py++) {
      final sy = (py * 2 + 1) * height ~/ (2 * previewHeight) - y;
      if (sy >= h) break;
      if (sy < 0) continue;
      for (var px = x * previewWidth ~/ width; px < previewWidth; px++) {
        final sx = (px * 2 + 1) * width ~/ (2 * previewWidth) - x;
        if (sx >= w) break;
        if (sx < 0) continue;
        final from = (sy * w + sx) * 4;
        final to = (py * previewWidth + px) * 4;
        final a = bytes[from + 3];
        // Flutter raw image input is premultiplied. Never modify the PNG.
        for (var channel = 0; channel < 3; channel++) {
          rgba[to + channel] = (bytes[from + channel] * a + 127) ~/ 255;
        }
        rgba[to + 3] = a;
      }
    }
    right = x + w;
    top = y;
    bottom = y + h;
    if (++completed == total) phase = WorldExportPhase.encoding;
  }
}

/// Keep only the last timing for each scale and wash mode on this open
/// document. A different crop or edit invalidates all previous timings.
class WorldExportTimings {
  Rect? _area;
  int? _revision;
  final _ms = <(int, bool), int>{};

  void record(Rect area, int revision, int density, bool remix, int ms) {
    if (_area != area || _revision != revision) _ms.clear();
    _area = area;
    _revision = revision;
    _ms[(density, remix)] = ms;
  }

  // A range based on both output pixels and the number of render calls.
  // A wet replay can have non-linear cost, so require the identical scale.
  (int, int)? estimate(Rect area, int revision, int density, bool remix) {
    if (_area != area || _revision != revision) return null;
    int pixels(int d) => (area.width * d).ceil() * (area.height * d).ceil();
    int tiles(int d) => WorldExportProgress.tilesFor(
      (area.width * d).ceil(),
      (area.height * d).ceil(),
    );
    final choices =
        _ms.keys
            .where(
              (k) =>
                  k.$2 == remix && (!remix || k.$1 == density) && _ms[k]! > 0,
            )
            .toList()
          ..sort(
            (a, b) => (a.$1 - density).abs().compareTo((b.$1 - density).abs()),
          );
    if (choices.isEmpty) return null;
    final last = choices.first;
    final t = _ms[last]!;
    final byPixels = t * pixels(density) / pixels(last.$1);
    final byTiles = t * tiles(density) / tiles(last.$1);
    // Approximate headroom, not a statistical confidence interval.
    return (
      (math.min(byPixels, byTiles) * .7).floor(),
      (math.max(byPixels, byTiles) * 1.4).ceil(),
    );
  }
}
