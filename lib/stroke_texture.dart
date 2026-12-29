part of 'sketch.dart';

/// One local coordinate frame per straight input segment. The distance is
/// measured along the path in document pixels, never in input samples.
class _TextureFrame {
  const _TextureFrame(this.origin, this.along, this.x, this.y);
  final Offset origin;
  final double along, x, y;

  @pragma('vm:prefer-inline')
  double sample(StampGrainTile tile, double px, double py) {
    final dx = px - origin.dx, dy = py - origin.dy;
    return tile.sample(along + dx * x + dy * y, dy * x - dx * y);
  }
}

extension _StudioStroke on Sketch {
  _TextureFrame? _textureFrame(LibraryBrush brush, int copy) {
    final mode = brush.texturePosition;
    if (mode != TexturePosition.path && mode != TexturePosition.start)
      return null;
    final follow = mode == TexturePosition.path;
    Offset project(Offset p) =>
        copy == 0 ? p : aids.copyPoint(p, copy, documentSize);
    final start = project(follow ? _pathSegment : _pathStart);
    final direction = follow && _pathLength > 0
        ? (project(_pathEnd) - start) / _pathLength
        : const Offset(1, 0);
    return _TextureFrame(
      start * _dabPixelSize + _dabDocumentOrigin,
      follow ? _pathTravel * _dabPixelSize : 0,
      direction.dx,
      direction.dy,
    );
  }

  int _tipPigment(LibraryBrush brush, double pressure, double travel, int ink) {
    final studio = brush.studio;
    if (studio.mix == 0 || tool != DrawingTool.pen || !brush.supportsTexture)
      return ink;
    final amount = switch (studio.input) {
      MixInput.pressure => pressure,
      MixInput.speed => strokeSpeed / 2500,
      MixInput.travel => travel / math.max(1, _strokeDiameter * 4),
    };
    return Sketch.blend(ink, studio.accent, studio.mix * amount.clamp(0, 1));
  }
}
