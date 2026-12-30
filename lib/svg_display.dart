part of 'main.dart';

// Display-only. Keys include the cel, layer identity, linked ink and revision:
// a command, reorder or frame change can never install a late upload under a
// different layer. Don't hold a reference to editable pigment buffers.
typedef _SvgTextureKey = (
  ({Object layer, String? cel, bool covered}),
  int,
  int,
  int?,
);

class _SvgTexture {
  ui.Image? image;
}

class _SvgDisplay {
  final _tiles = <_SvgTextureKey, _SvgTexture>{};
  final _pictures = <VectorSource, ui.Picture>{};
  int _pictureBytes = 0;
  int _pending = 0;

  void clear() {
    for (final texture in _tiles.values) {
      texture.image?.dispose();
    }
    _tiles.clear();
    for (final picture in _pictures.values) {
      picture.dispose();
    }
    _pictures.clear();
    _pictureBytes = 0;
  }

  // A picture records drawing commands, not a bitmap. Replaying it under the
  // existing camera sends the original paths to the display at device scale.
  void _drawPaths(Canvas canvas, VectorSource source) {
    if (_pictures[source] case final existing?) {
      canvas.drawPicture(existing);
      return;
    }
    final recorder = ui.PictureRecorder();
    source.paint(Canvas(recorder));
    final picture = recorder.endRecording();
    canvas.drawPicture(picture);
    final bytes = picture.approximateBytesUsed;
    if (_pictureBytes + bytes > 4 * 1024 * 1024) {
      picture.dispose();
    } else {
      _pictureBytes += bytes;
      _pictures[source] = picture;
    }
  }

  bool paint(Canvas canvas, _PaperState owner, double physicalScale) {
    final doc = owner.widget.doc;
    final visible = canvas.getLocalClipBounds().intersect(
      Offset.zero & doc.documentSize,
    );
    final stack = doc.svgDisplayStack(visible.inflate(1 / physicalScale));
    if (visible.isEmpty || stack == null) {
      clear();
      return false;
    }
    // Resolve coverage separately from visibility. An invisible clip source
    // still contributes its full original alpha, including its own clips.
    final planes = <int>{};
    final clips = <int, List<int>>{};
    for (final layer in stack) {
      planes.add(layer.index);
      var source = doc.layerClip(layer.index);
      while (source != null) {
        if (source < 0) return false;
        planes.add(source);
        (clips[layer.index] ??= []).add(source);
        source = doc.layerClip(source);
      }
    }

    const edge = Sketch.tileSize;
    final columns = doc.columns;
    final x0 = (visible.left / edge).floor();
    final y0 = (visible.top / edge).floor();
    final x1 = (visible.right / edge).ceil();
    final y1 = (visible.bottom / edge).ceil();
    // Same 16 MiB texture ceiling as the blend wheel. On constrained devices
    // reserve at most 4 MiB. Oversized stacks keep the native compositor.
    final limit = doc.hasMemoryWarning ? 64 : 256;
    final retained = <_SvgTextureKey>{};
    final sources = <VectorSource>{};
    final needed = <(int, Offset, _SvgTextureKey, Uint32List)>[];
    for (final i in planes) {
      final paths = doc.vectorSource(i);
      if (paths != null) {
        if (paths.bounds.inflate(1 / physicalScale).overlaps(visible)) {
          sources.add(paths);
        }
        continue;
      }
      final identity = doc.layerThumbnailIdentity(i);
      final ink = doc.layerLinkedColor(i);
      for (var y = y0; y < y1; y++) {
        final row = doc.touchedColumns(y);
        final end = math.min(row.end, x1);
        for (var x = math.max(row.first, x0); x < end; x++) {
          final index = y * columns + x;
          final raw = doc.rawPaintTile(index, i);
          if (raw == null) continue;
          final key = (identity, index, doc.contentRevision(index), ink);
          retained.add(key);
          if (retained.length > limit) {
            clear();
            return false;
          }
          needed.add((
            i,
            Offset((x * edge).toDouble(), (y * edge).toDouble()),
            key,
            raw,
          ));
        }
      }
    }
    if (sources.isEmpty) {
      clear();
      return false;
    }
    _pictures.removeWhere((key, picture) {
      if (sources.contains(key)) return false;
      _pictureBytes -= picture.approximateBytesUsed;
      picture.dispose();
      return true;
    });
    _tiles.removeWhere((key, texture) {
      if (retained.contains(key)) return false;
      texture.image?.dispose();
      return true;
    });
    // Preflight before decoding. Repeated fallback on a dense document must
    // not reissue partial batches of uploads on every paint.
    final rows = <int, List<(Offset, _SvgTexture)>>{};
    var uploads = 0;
    var complete = true;
    for (final (layer, at, key, raw) in needed) {
      var texture = _tiles[key];
      if (texture == null) {
        if (uploads >= 4 || _pending >= 8) {
          complete = false;
          break;
        }
        uploads++;
        final slot = _SvgTexture();
        texture = _tiles[key] = slot;
        _pending++;
        slot.image = owner._uploadTile(raw, 1, (image) {
          _pending--;
          if (!owner.mounted || !identical(_tiles[key], slot)) {
            image.dispose();
          } else {
            slot.image = image;
          }
          if (owner.mounted) owner._schedule();
        }, linkedColor: key.$4);
        if (slot.image != null) _pending--;
      }
      if (texture.image == null) complete = false;
      (rows[layer] ??= []).add((at, texture));
    }
    // Always show one complete version of the stack. In particular never
    // draw foreground vectors over a still-baked, stale copy of themselves.
    if (!complete) {
      if (_pending == 0) {
        WidgetsBinding.instance.scheduleFrameCallback((_) {
          if (owner.mounted) owner._schedule();
        });
      }
      return false;
    }

    final ink = Paint()
      ..isAntiAlias = false
      ..filterQuality = FilterQuality.none;
    bool empty(int index) => doc.vectorSource(index) == null
        ? !rows.containsKey(index)
        : !sources.contains(doc.vectorSource(index));
    void drawSource(int index) {
      if (doc.vectorSource(index) case final paths?) {
        _drawPaths(canvas, paths);
      } else if (rows[index] case final tiles?) {
        for (final (at, texture) in tiles) {
          canvas.drawImage(texture.image!, at, ink);
        }
      }
    }

    for (final layer in stack) {
      final masks = clips[layer.index];
      if (empty(layer.index) || (masks != null && masks.any(empty))) continue;
      final isolate =
          masks != null ||
          layer.opacity != 1 ||
          layer.mode != LayerBlendMode.normal;
      if (isolate) {
        // Apply opacity and blending to a layer once, even where its own
        // semitransparent paths overlap. Bounds never scale with page size.
        canvas.saveLayer(
          visible,
          Paint()
            ..color = Colors.white.withValues(alpha: layer.opacity)
            ..blendMode = switch (layer.mode) {
              LayerBlendMode.normal => BlendMode.srcOver,
              LayerBlendMode.add => BlendMode.plus,
              _ => BlendMode.values.byName(layer.mode.name),
            },
        );
      }
      drawSource(layer.index);
      if (masks != null) {
        for (final mask in masks) {
          // An isolated mask includes the transparent area between tiles.
          canvas.saveLayer(visible, Paint()..blendMode = BlendMode.dstIn);
          drawSource(mask);
          canvas.restore();
        }
      }
      if (isolate) canvas.restore();
    }
    return true;
  }
}
