part of 'world_book.dart';

// Derived display tiles. Their size never depends on scene dimensions.
const _out = 256;
const worldTileLimit = 24;

typedef _Key = ({int tx, int ty, double density});

extension on _Key {
  Rect get rect => Rect.fromLTWH(
    tx * _out / density,
    ty * _out / density,
    _out / density,
    _out / density,
  );
  Rect get padded => rect.inflate(2 / density);
}

Future<Image> _texture(
  Uint32List pixels, {
  int width = _side,
  int height = _side,
}) async {
  final bytes = Uint8List(pixels.length * 4);
  var i = 0;
  for (final v in pixels) {
    final a = v >>> 24;
    bytes[i++] = (((v >>> 16) & 255) * a + 127) ~/ 255;
    bytes[i++] = (((v >>> 8) & 255) * a + 127) ~/ 255;
    bytes[i++] = ((v & 255) * a + 127) ~/ 255;
    bytes[i++] = a;
  }
  final ready = Completer<Image>();
  decodeImageFromPixels(
    bytes,
    width,
    height,
    PixelFormat.rgba8888,
    ready.complete,
  );
  return ready.future;
}

class _Interrupted implements Exception {}

void _check(WorldBook book, int rev) {
  if (book._closed) throw StateError('Closed canvas');
  if (rev != book._revision) throw _Interrupted();
}

Future<Image?> _image(
  WorldBook book,
  _Key key,
  int revision,
  bool reuse,
  void Function()? checkView,
  Map<int, _Line>? paths,
) async {
  final r = key.padded;
  final d = key.density;
  final lines = book._index.query(r);
  if (lines.isEmpty) return null;
  final cached = reuse ? book._cache.remove(key) : null;
  if (cached != null) {
    book._cache[key] = cached;
    return cached;
  }
  final recorder = PictureRecorder();
  final c = Canvas(recorder);
  try {
    for (final i in lines) {
      checkView?.call();
      final object = book._disk == null
          ? book._at(i)
          : paths?[i] ?? await book._disk.geometry(i);
      _check(book, revision);
      if (paths != null &&
          paths.length < 8 &&
          object is _Line &&
          object.samples.length <= 256) {
        paths[i] = object;
      }
      if (object is _Logo) {
        await book._projection.draw(book, revision, c, r.topLeft, d, object);
        _check(book, revision);
      } else {
        if (reuse && object is _Line) {
          drawRoundPen(
            c,
            r.topLeft,
            d,
            object.samples,
            object.width,
            object.color,
          );
        } else {
          object.draw(c, r.topLeft, d);
        }
      }
    }
    checkView?.call();
    final picture = recorder.endRecording();
    final Image image;
    try {
      image = await picture.toImage(_out + 4, _out + 4);
    } finally {
      picture.dispose();
    }
    if (book._revision != revision || book._closed) {
      image.dispose();
      _check(book, revision);
    }
    if (reuse) {
      book._cache.remove(key)?.dispose();
      book._cache[key] = image;
      while (book.cachedTiles > worldTileLimit) {
        book._cache.remove(book._cache.keys.first)!.dispose();
      }
    }
    book.preparedTiles++;
    return image;
  } finally {
    if (recorder.isRecording) recorder.endRecording().dispose();
  }
}

Future<Image> _upload(WorldBook book, _Cell cell, int rev) async {
  final data = await book._read(cell);
  _check(book, rev);
  if (data == null) throw StateError('Missing wet tile');
  return _texture(data);
}

// Native pigment is independent of zoom. Upload each visible cell once,
// directly beneath the transparent geometry pass. Never decode the same
// wet cell again for every AA gutter and level-of-detail tile it touches.
Future<void> _paintCells(
  Canvas c,
  WorldBook book,
  Rect area,
  double d,
  int rev,
  void Function()? cancel,
  double? pigmentPitch,
) async {
  if (book.adaptive)
    return _adaptiveLayer(c, book, area, d, rev, cancel, pigmentPitch);
  final cells = (book._disk?.index ?? book._paint.index).query(area);
  if (book._disk == null ||
      cells.length <= 32 ||
      d >= 1 ||
      area.width * d * area.height * d >=
          cells.length * Sketch.tilePixels / 2) {
    await _paintBatch(c, book, area, d, rev, cells);
    return;
  }
  // A recorded Picture holds all of its images even after an LRU eviction.
  // Collapse long zoomed-out ranges in bounded batches at screen resolution.
  // The retained picture contains at most the requested viewport plus fringe,
  // never hundreds of off-screen resolution textures. Export density >= 1
  // always follows the direct path.
  final w = (area.width * d).ceil(), h = (area.height * d).ceil();
  final blit = Paint()
    ..isAntiAlias = false
    ..filterQuality = FilterQuality.none;
  Image? previous;
  try {
    for (int i = 0; i < cells.length; i += 32) {
      _check(book, rev);
      final rec = PictureRecorder();
      try {
        final target = Canvas(rec);
        if (previous != null) target.drawImage(previous, Offset.zero, blit);
        await _paintBatch(
          target,
          book,
          area,
          d,
          rev,
          cells.sublist(i, math.min(cells.length, i + 32)),
        );
        final part = rec.endRecording();
        try {
          final next = await part.toImage(w, h);
          previous?.dispose();
          previous = next;
          _check(book, rev);
        } finally {
          part.dispose();
        }
      } finally {
        if (rec.isRecording) rec.endRecording().dispose();
      }
    }
    if (previous != null) c.drawImage(previous, Offset.zero, blit);
  } finally {
    previous?.dispose();
  }
}

Future<void> _paintBatch(
  Canvas c,
  WorldBook book,
  Rect area,
  double d,
  int rev,
  List<int> cells,
) async {
  final wet = book._paint;
  final ink = Paint()
    ..isAntiAlias = false
    ..filterQuality = FilterQuality.none;
  for (int offset = 0; offset < cells.length; offset += 8) {
    _check(book, rev);
    final keys = [
      for (final id in cells.skip(offset).take(8))
        book._disk?.cellAt(id) ?? wet.cells[id],
    ];
    final batch = await Future.wait([
      for (final cell in keys)
        book._native.containsKey(cell)
            ? Future.value(book._native[cell]!.clone())
            : _upload(book, cell, rev),
    ], cleanUp: (image) => image.dispose());
    try {
      _check(book, rev);
      for (int i = 0; i < keys.length; i++) {
        final key = keys[i];
        final tile = batch[i];
        book._native[key] = book._native.remove(key) ?? tile.clone();
        while (book._native.length > 32) {
          book._native.remove(book._native.keys.first)!.dispose();
        }
        c.drawImageRect(
          tile,
          const Rect.fromLTWH(0, 0, _side * 1.0, _side * 1.0),
          Rect.fromLTWH(
            (key.$1 * _side - area.left) * d,
            (key.$2 * _side - area.top) * d,
            _side * d,
            _side * d,
          ),
          ink,
        );
      }
    } finally {
      for (final image in batch) {
        image.dispose();
      }
    }
  }
}

/// Use the next octave for display and only prepare tiles intersecting
/// the viewport. Export requests its own exact density, even between octaves.
Future<Picture> _scene(
  WorldBook book,
  Rect area,
  double d, {
  int? exportRevision,
  double? pigmentPitch,
  ({Picture picture, int x, int y})? sharedWash,
  void Function()? cancel,
  void Function(Picture)? split,
  bool overview = false,
  bool rawPlanes = false,
}) async {
  if (!area.isFinite || area.isEmpty || !d.isFinite || d <= 0)
    throw ArgumentError('Invalid window');
  final reusable = exportRevision == null;
  final checkView = reusable ? cancel : null;
  final lod = reusable
      ? math.pow(2.0, (math.log(d) / math.ln2).ceil()).toDouble()
      : d;
  if (!lod.isFinite ||
      !(area.width * d).isFinite ||
      !(area.height * d).isFinite)
    throw RangeError('Zoom outside numeric range');
  final left = (area.left * lod / _out).floor(),
      top = (area.top * lod / _out).floor();
  final right = (area.right * lod / _out).ceil(),
      bottom = (area.bottom * lod / _out).ceil();
  while (true) {
    final rev = exportRevision ?? book._revision;
    final recorder = PictureRecorder();
    final pigment = split == null ? null : PictureRecorder();
    final clip = Rect.fromLTWH(0, 0, area.width * d, area.height * d);
    final c = Canvas(recorder)..clipRect(clip);
    final p = Paint()
      ..isAntiAlias = false
      ..filterQuality = lod == d ? FilterQuality.none : FilterQuality.low;
    try {
      checkView?.call();
      _check(book, rev);
      final target = pigment == null ? c : (Canvas(pigment)..clipRect(clip));
      // The editor already groups each live overlay with its committed
      // plane. Covers, play and PNG need the same operation here instead.
      final composite = split == null && !rawPlanes;
      final wash = composite ? book.layers.pigment.alpha : 1.0;
      final pathsAlpha = composite ? book.layers.paths.alpha : 1.0;
      void isolate(double alpha) => c.saveLayer(
        clip,
        Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
      );
      if (wash > 0) {
        if (wash < 1) isolate(wash);
        if (sharedWash == null) {
          await _paintCells(target, book, area, d, rev, cancel, pigmentPitch);
        } else {
          target
            ..save()
            ..translate(-sharedWash.x.toDouble(), -sharedWash.y.toDouble())
            ..drawPicture(sharedWash.picture)
            ..restore();
        }
        if (wash < 1) c.restore();
      }
      _check(book, rev);
      if (pathsAlpha == 0) return recorder.endRecording();
      if (pathsAlpha < 1) isolate(pathsAlpha);
      if (overview) {
        // The entire overview is smaller than two display tiles per axis.
        // Read each intersecting stroke once, without evicting sharp tiles.
        for (final id in book._index.query(area)) {
          cancel?.call();
          final path = await book._disk!.geometry(id);
          cancel?.call();
          _check(book, rev);
          path.draw(c, area.topLeft, d);
        }
        if (pathsAlpha < 1) c.restore();
        if (pigment != null) split!(pigment.endRecording());
        return recorder.endRecording();
      }
      // Reading a stored path requires its record and source. A line crossing
      // several tiles needs that read only once in this revision. Drop these
      // references at the end of this frame, even on supersession.
      final paths = reusable && book.adaptive && book._index.length > 0
          ? <int, _Line>{}
          : null;
      for (var y = top; y < bottom; y++) {
        for (var x = left; x < right; x++) {
          final key = (tx: x, ty: y, density: lod);
          // Reject a stale handle if another view evicted it before recording.
          checkView?.call();
          final tile = await _image(book, key, rev, reusable, checkView, paths);
          if (tile == null) continue;
          try {
            _check(book, rev);
            if (reusable && !identical(book._cache[key], tile))
              throw _Interrupted();
            final r = key.rect;
            final target = Rect.fromLTWH(
              (r.left - area.left) * d,
              (r.top - area.top) * d,
              _out * d / lod,
              _out * d / lod,
            );
            c.save();
            c.clipRect(target, doAntiAlias: false);
            c.drawImageRect(
              tile,
              const Rect.fromLTWH(0, 0, _out + 4.0, _out + 4.0),
              target.inflate(2 * d / lod),
              p,
            );
            c.restore();
          } finally {
            if (!reusable) tile.dispose();
          }
        }
      }
      _check(book, rev);
      checkView?.call();
      if (pathsAlpha < 1) c.restore();
      if (pigment != null) split!(pigment.endRecording());
      return recorder.endRecording();
    } on _Interrupted {
      if (!reusable) throw StateError('Drawing changed during export');
    } finally {
      if (recorder.isRecording) recorder.endRecording().dispose();
      if (pigment != null && pigment.isRecording)
        pigment.endRecording().dispose();
    }
  }
}

Future<void> _export(
  WorldBook book,
  IOSink out,
  Rect region,
  num density,
  void Function()? check,
  WorldExportProgress? progress,
) async {
  await book.settled;
  final revision = book._revision;
  if (density <= 0 || region.isEmpty || !region.isFinite)
    throw ArgumentError('Invalid export');
  final w = (region.width * density).ceil(),
      h = (region.height * density).ceil();
  // Pick the pigment lattice once. Choosing it independently in each PNG
  // band creates a discontinuity where a fine patch ends inside coarse ink.
  final pigmentPitch = book._disk?.adaptive?.finest(region);
  // If the entire pigment crop fits a single sampled patch, reuse that
  // recording at integer output offsets. Geometry remains strip-local and
  // no full-size bitmap is allocated. Keep wider exports on the strip path.
  Picture? sharedWash;
  progress?.beginTiles();
  Future<Uint8List> render(int xOrigin, int y, int w, int rows) async {
    final band = Uint8List(w * 4 * rows);
    for (var x = 0; x < w; x += _out) {
      check?.call();
      final cols = math.min(_out, w - x);
      final area = Rect.fromLTWH(
        region.left + (xOrigin + x) / density,
        region.top + y / density,
        cols / density,
        rows / density,
      );
      final pic = await _scene(
        book,
        area,
        density.toDouble(),
        exportRevision: revision,
        pigmentPitch: pigmentPitch,
        sharedWash: sharedWash == null
            ? null
            : (picture: sharedWash, x: xOrigin + x, y: y),
        cancel: check,
      );
      try {
        final image = await pic.toImage(cols, rows);
        try {
          final data = await image.toByteData(
            format: ImageByteFormat.rawStraightRgba,
          );
          if (data == null) throw StateError('Missing export pixels');
          final bytes = Uint8List.sublistView(data);
          for (int row = 0; row < rows; row++) {
            final offset = (row * w + x) * 4;
            band.setRange(offset, offset + cols * 4, bytes, row * cols * 4);
          }
          // The same finalized straight RGBA as the encoder receives.
          progress?.tile(xOrigin + x, y, cols, rows, bytes);
        } finally {
          image.dispose();
        }
      } finally {
        pic.dispose();
      }
      if (book._closed || book._revision != revision)
        throw StateError('Drawing changed during export');
    }
    return band;
  }

  try {
    if (pigmentPitch != null &&
        pigmentPitch.isFinite &&
        pigmentPitch > 1 &&
        pigmentPitch * density >= 2 &&
        region.longestSide / pigmentPitch <= 253 &&
        (w > _out || h > _out) &&
        w <= 1 << 22 &&
        h <= 1 << 22) {
      final recorder = PictureRecorder();
      try {
        await _adaptiveLayer(
          Canvas(recorder),
          book,
          region,
          density.toDouble(),
          revision,
          check,
          pigmentPitch,
        );
        sharedWash = recorder.endRecording();
      } finally {
        if (recorder.isRecording) recorder.endRecording().dispose();
      }
    }
    await writeWorldPng(
      out,
      width: w,
      height: h,
      rowsPerBand: _out,
      rgba: (y, rows) => render(0, y, w, rows),
      rowSlice: (x, y, columns) => render(x, y, columns, 1),
    );
  } finally {
    sharedWash?.dispose();
  }
  check?.call();
  if (book.isClosed || book.revision != revision)
    throw StateError('Drawing changed during export');
}
