part of 'world_book.dart';

abstract interface class _Geometry {
  Rect get bounds;
  void draw(Canvas c, Offset camera, double density);
}

/// A logo is an immutable small local artboard. The tree holds one leaf for
/// its original slot, even when a later node edit changes the silhouette.
final class _Logo implements _Geometry {
  _Logo(this.id, this.source, this.origin, this.scale) {
    if (id.isEmpty ||
        !origin.isFinite ||
        !scale.isFinite ||
        scale <= 0 ||
        !bounds.isFinite ||
        bounds.isEmpty)
      throw ArgumentError('Invalid logo placement');
  }
  final String id;
  final VectorSource source;
  final Offset origin;
  final double scale;
  @override
  Rect get bounds => origin & (source.size * scale);
  @override
  void draw(Canvas c, Offset camera, double density) {
    final offset = (origin - camera) * density;
    c.save();
    c.translate(offset.dx, offset.dy);
    c.scale(scale * density);
    c.clipRect(Offset.zero & source.size);
    source.paint(c);
    c.restore();
  }
}

final class _EditLogo {
  _EditLogo(this.before, VectorSource next)
    : after = _Logo(before.id, next, before.origin, before.scale) {
    if (before.source.size != next.size)
      throw ArgumentError('The local artboard must be stable.');
  }
  final _Logo before, after;
}

extension LogoOperations on WorldBook {
  VectorSource? logo(String id) {
    if (persistent) throw StateError('Use readLogo for a paged document');
    return _logos[id]?.source;
  }

  Future<void> addLogo(
    String id,
    VectorSource source,
    Offset origin, {
    double scale = 1,
  }) => _schedule(() async {
    if (_logos.containsKey(id) || (_disk?.logoRefs.containsKey(id) ?? false))
      throw ArgumentError('Duplicate logo');
    await _append(_Logo(id, source, origin, scale));
  });
  Future<void> editLogo(String id, PathCommand command) => _schedule(() async {
    final before = _disk == null ? _logos[id] : await _disk.logo(id);
    if (before == null) throw ArgumentError('Logo not found');
    final next = command.apply(before.source);
    if (next == null || next.metadata == before.source.metadata) return;
    await _append(_EditLogo(before, next));
  });
}

// AA subdivision can vary when a recording is clipped to different tiles.
// Render an icon-sized local artboard once at the target density, then take
// the same edge pixels for every intersecting tile. Retain at most one
// projection, and fall back to bounded tile rendering above this footprint.
final class _Projection {
  (_Logo, double, Offset)? key;
  Image? _image;
  int get bytes => _image == null ? 0 : _image!.width * _image!.height * 4;
  void clear() {
    _image?.dispose();
    _image = null;
    key = null;
  }

  Future<void> draw(
    WorldBook doc,
    int revision,
    Canvas canvas,
    Offset camera,
    double d,
    _Logo item,
  ) async {
    final delta = (item.origin - camera) * d;
    final offset = Offset(delta.dx.floorToDouble(), delta.dy.floorToDouble());
    final sub = delta - offset;
    final w = (item.bounds.width * d + sub.dx).ceil(),
        h = (item.bounds.height * d + sub.dy).ceil();
    if (w <= 0 || h <= 0 || w > 1024 || h > 1024) {
      item.draw(canvas, camera, d);
      return;
    }
    final fresh = (item, d, sub);
    if (key != fresh) {
      final recorder = PictureRecorder();
      final c = Canvas(recorder);
      c.translate(sub.dx, sub.dy);
      c.scale(item.scale * d);
      c.clipRect(Offset.zero & item.source.size);
      item.source.paint(c);
      final picture = recorder.endRecording();
      final Image projection;
      try {
        projection = await picture.toImage(w, h);
      } finally {
        picture.dispose();
      }
      if (doc._closed || doc._revision != revision) {
        projection.dispose();
        _check(doc, revision);
      }
      clear();
      key = fresh;
      _image = projection;
    }
    canvas.drawImage(
      _image!,
      offset,
      Paint()..filterQuality = FilterQuality.none,
    );
  }
}
