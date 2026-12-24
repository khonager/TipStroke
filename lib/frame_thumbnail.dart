import 'dart:collection';
import 'dart:async';
import 'dart:math' as math;
import 'cel_tiles.dart';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'gallery_resample.dart';
import 'sketch.dart';

/// One thumbnail job at a time. Cached frames keep only their small rendered
/// image and weak identities of the tiles that produced it.
class FrameThumbnailCache {
  final _entries = LinkedHashMap<String, _FramePreview>();
  final _queue = LinkedHashSet<_FramePreview>();
  bool _working = false;
  bool _disposed = false;

  _FramePreview _use(Sketch doc, int index, int edge) {
    final id = doc.frameId(index);
    final entry = _entries.remove(id) ?? _FramePreview();
    _entries[id] = entry;
    entry.users++;
    entry.prepare(doc, index, edge);
    if (entry.pending != null) {
      _queue.add(entry);
      if (!_working) {
        _working = true;
        scheduleMicrotask(_drain);
      }
    }
    _trim();
    return entry;
  }

  void _detach(_FramePreview entry) {
    entry.users--;
    if (entry.users == 0 && (entry.pending != null || entry.work != null)) {
      _queue.remove(entry);
      entry.pending = null;
      entry.work?.cancel();
      entry.invalid = true;
    }
    _trim();
  }

  void releaseUnused() => _trim(limit: 0);

  void _trim({int limit = 32}) {
    while (_entries.length > limit) {
      final evict = _entries.entries
          .where((e) => e.value.users == 0)
          .firstOrNull;
      if (evict == null) return;
      _entries.remove(evict.key);
      _queue.remove(evict.value);
      evict.value.dispose();
    }
  }

  Future<void> _drain() async {
    try {
      while (!_disposed && _queue.isNotEmpty) {
        final entry = _queue.first;
        _queue.remove(entry);
        final job = entry.pending;
        entry.pending = null;
        if (job == null) continue;
        final (snapshot, edge) = job;
        final work = entry.work = PreviewWork();
        try {
          for (final layer in snapshot.layers) {
            if (layer.tiles case final CelTiles cold) {
              await cold.prepare(
                stillNeeded: () => !work.cancelled && !entry.closed,
              );
            }
          }
          if (work.cancelled || entry.closed) continue;
          final scale = math.min(
            1.0,
            edge / math.max(snapshot.width, snapshot.height),
          );
          final w = math.max(1, (snapshot.width * scale).round());
          final h = math.max(1, (snapshot.height * scale).round());
          final rgba = await resamplePreview(
            snapshot,
            w,
            h,
            null,
            previewWork: work,
          );
          if (rgba == null ||
              work.cancelled ||
              entry.closed ||
              entry.pending != null)
            continue;
          final image = await decodePreviewPixels(rgba, w, h);
          if (work.cancelled || entry.closed || entry.pending != null) {
            image.dispose();
            continue;
          }
          final previous = entry.value;
          entry.value = image;
          previous?.dispose();
        } catch (error) {
          debugPrint('Frame thumbnail failed: $error');
          entry.invalid = true;
        } finally {
          entry.work = null;
        }
      }
    } finally {
      _working = false;
    }
  }

  void dispose() {
    _disposed = true;
    _queue.clear();
    for (final entry in _entries.values) {
      entry.dispose();
    }
    _entries.clear();
  }
}

class _FramePreview extends ValueNotifier<ui.Image?> {
  _FramePreview() : super(null);
  Sketch? doc;
  int revision = -1, edge = -1;
  int users = 0;
  bool closed = false, invalid = false;
  PreviewWork? work;
  (SketchDiskImage, int)? pending;
  List<Object?> _properties = const [];
  List<Map<int, WeakReference<Object>>> _tiles = const [];

  void prepare(Sketch source, int index, int target) {
    if (!invalid &&
        doc == source &&
        revision == source.artworkRevision &&
        edge == target) {
      return;
    }
    doc = source;
    revision = source.artworkRevision;
    final snapshot = source.snapshotForFramePreview(index);
    final properties = [
      snapshot.width,
      snapshot.height,
      snapshot.backgroundColor,
      snapshot.backgroundOpacity,
      snapshot.paperSurface,
      for (final layer in snapshot.layers)
        (
          layer.metadata['id'],
          layer.metadata['visible'],
          layer.metadata['opacity'],
          layer.metadata['blendMode'],
          layer.metadata['clipSourceId'],
          layer.metadata['linkedColor'],
        ),
    ];
    if (!invalid &&
        edge == target &&
        _properties.length == properties.length &&
        Iterable<int>.generate(
          properties.length,
        ).every((index) => properties[index] == _properties[index]) &&
        Iterable<int>.generate(_tiles.length).every((index) {
          final before = _tiles[index], after = snapshot.layers[index].tiles;
          return before.length == after.length &&
              after.keys.every(
                (key) => identical(
                  before[key]?.target,
                  CelTiles.identityOf(after, key),
                ),
              );
        })) {
      return;
    }
    invalid = false;
    edge = target;
    _properties = properties;
    _tiles = [
      for (final layer in snapshot.layers)
        {
          for (final key in layer.tiles.keys)
            key: WeakReference(CelTiles.identityOf(layer.tiles, key)!),
        },
    ];
    pending = (snapshot, target);
    work?.cancel();
  }

  @override
  void dispose() {
    closed = true;
    pending = null;
    work?.cancel();
    value?.dispose();
    super.dispose();
  }
}

class FrameThumbnail extends StatefulWidget {
  const FrameThumbnail({
    super.key,
    required this.doc,
    required this.index,
    required this.cache,
    required this.size,
  });
  final Sketch doc;
  final int index;
  final FrameThumbnailCache cache;
  final double size;

  @override
  State<FrameThumbnail> createState() => _FrameThumbnailState();
}

class _FrameThumbnailState extends State<FrameThumbnail> {
  _FramePreview? entry;
  FrameThumbnailCache? cache;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bind();
  }

  @override
  void didUpdateWidget(FrameThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bind();
  }

  void _bind() {
    final edge = (widget.size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(1, 128);
    final next = widget.cache._use(widget.doc, widget.index, edge);
    if (entry case final previous?) cache!._detach(previous);
    cache = widget.cache;
    entry = next;
  }

  @override
  void dispose() {
    if (entry case final preview?) cache!._detach(preview);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size,
    child: ValueListenableBuilder<ui.Image?>(
      valueListenable: entry!,
      builder: (context, image, child) => image == null
          ? child!
          : RotatedBox(
              quarterTurns: widget.doc.galleryRotationQuarterTurns,
              child: RawImage(image: image, fit: BoxFit.contain),
            ),
      child: const SizedBox.shrink(),
    ),
  );
}
