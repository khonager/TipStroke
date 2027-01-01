import 'drawing_time.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'gallery_store.dart';
import 'page_book.dart';

enum GalleryField {
  name('Name'),
  canvasType('Canvas type'),
  modified('Date'),
  content('Content'),
  storage('File size'),
  layers('Layers'),
  dimensions('Dimensions'),
  frames('Frames / pages'),
  time('Active time');

  const GalleryField(this.label);
  final String label;
}

const defaultGalleryFields = {GalleryField.name, GalleryField.canvasType, GalleryField.modified};

enum DrawingContent {
  empty('Empty'),
  hidden('Hidden artwork'),
  drawn('Artwork'),
  media('Media');

  const DrawingContent(this.label);
  final String label;
}

class GalleryFacts {
  const GalleryFacts({
    this.vector = false,
    this.activeMs,
    this.content,
    this.bytes,
    this.layers,
    this.width,
    this.height,
    this.frames,
    this.pages,
  });

  final DrawingContent? content;
  final bool vector;
  final int? activeMs;
  final int? bytes, layers, width, height, frames, pages;

  static String size(int bytes) {
    var value = bytes.toDouble();
    var unit = 0;
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    while (value >= 1000 && unit < units.length - 1) {
      value /= 1000;
      unit++;
    }
    return '${value.toStringAsFixed(unit == 0 || value >= 100 ? 0 : 1)} ${units[unit]}';
  }

  String label(GalleryField field) => switch (field) {
    GalleryField.time => activeMs == null ? '—' : activeDuration(activeMs!),
    GalleryField.content => content?.label ?? 'Unknown',
    GalleryField.storage => bytes == null ? '—' : size(bytes!),
    GalleryField.layers =>
      layers == null
          ? '—'
          : layers == 1
          ? '1 layer'
          : '$layers layers',
    GalleryField.dimensions => width == null ? '—' : '$width × $height px',
    GalleryField.frames =>
      pages != null
          ? (pages == 1 ? '1 page' : '$pages pages')
          : frames == null
          ? '—'
          : frames == 1
          ? '1 frame'
          : '$frames frames',
    _ => '',
  };
}

// Read sparse references, including invisible layers and non-current cels.
// An empty thumbnail, a missing drawing or a damaged manifest cannot establish
// that a project is empty. No paint, photo or recording data is decoded here.
class _Artwork {
  int layers = 0, frames = 0, width = 0, height = 0;
  bool vector = false;
  bool visible = false, hidden = false, media = false;

  void read(File file) {
    final path = file.existsSync() ? file : File('${file.path}.previous');
    final data = jsonDecode(path.readAsStringSync()) as Map;
    if (data['format'] != 'tipstroke.tiles' || !const {1, 2}.contains(data['version']))
      throw const FormatException();
    final list = data['layers'] as List;
    final w = data['width'] as int, h = data['height'] as int;
    if (list.isEmpty || w <= 0 || h <= 0) throw const FormatException();
    final rotated = ((data['galleryRotationQuarterTurns'] ?? 0) as int).isOdd;
    width = rotated ? h : w;
    height = rotated ? w : h;
    layers += list.length;
    final timeline = data['timeline'] as Map?;
    frames += (timeline?['frames'] as List?)?.length ?? 1;
    media |=
        timeline?['videoEdit'] != null ||
        (timeline?['sounds'] as List? ?? const []).isNotEmpty;
    vector |= data['vectorFrames'] != null ||
        list.any((layer) => layer['vectorFile'] != null);
    for (final svg in data['vectorFrames'] as List? ?? const []) {
      if (!RegExp(r'^<svg[^>]*>\s*</svg>$').hasMatch(svg as String))
        visible = true;
    }
    for (final layer in list) {
      final meta = layer['metadata'] as Map;
      final paint =
          (layer['tiles'] as Map).isNotEmpty ||
          (layer['cels'] as Map? ?? const {}).values.any(
            (tiles) => (tiles as Map).isNotEmpty,
          );
      final photo = layer['photoFile'] != null || meta['photo'] != null;
      if (!paint && !photo) continue;
      if (meta['visible'] == false || meta['opacity'] == 0) {
        hidden = true;
      } else {
        visible |= paint;
        media |= photo;
      }
    }
  }

  DrawingContent get content => visible
      ? DrawingContent.drawn
      : hidden
      ? DrawingContent.hidden
      : media
      ? DrawingContent.media
      : DrawingContent.empty;
}

typedef _Source = ({String folder, bool book});

Future<GalleryFacts> _inspect(
  _Source project,
  bool withMetadata,
  bool withStorage,
) async {
  final folder = Directory(project.folder);
  int? bytes, pages;
  if (withStorage) {
    try {
      var total = 0;
      for (final item in folder.listSync(recursive: true, followLinks: false)) {
        if (item is File) total += item.lengthSync();
      }
      bytes = total;
    } on FileSystemException {
      // A file moved during the scan. Never report a partial total.
    }
  }
  if (!withMetadata) return GalleryFacts(bytes: bytes);
  final art = _Artwork();
  try {
    if (project.book) {
      final book = await PageBook.open(folder);
      pages = book.count;
      for (var i = 0; i < book.count; i++) {
        art.read(book.artwork(await book.idAt(i)));
      }
    } else {
      art.read(File('${project.folder}/sketch.bin'));
    }
    return GalleryFacts(
      vector: art.vector,
      activeMs: (await DrawingTime.read(folder)).values.fold<int>(0,(a,b)=>a+b),
      content: art.content,
      bytes: bytes,
      layers: art.layers,
      frames: art.frames,
      pages: pages,
      width: art.width,
      height: art.height,
    );
  } on Exception {
    return GalleryFacts(bytes: bytes);
  } on TypeError {
    return GalleryFacts(bytes: bytes);
  }
}

typedef _Request = ({List<_Source> sources, bool metadata, bool storage});

Future<List<GalleryFacts>> _readBatch(_Request request) async => [
  for (final project in request.sources)
    await _inspect(project, request.metadata, request.storage),
];

/// Batch visible cards together. Only visible sketches request their type or details. A new list of saved projects invalidates the corresponding cards.
class GalleryInspector {
  GalleryInspector({required this.metadata, required this.storage});
  final bool metadata, storage;
  final _cache = <GalleryProject, Completer<GalleryFacts>>{};
  final _waiting = <GalleryProject>[];
  bool _active = false;

  Future<GalleryFacts> read(GalleryProject project) {
    if (_cache[project] case final existing?) return existing.future;
    final entry = _cache[project] = Completer<GalleryFacts>();
    _waiting.add(project);
    if (!_active) {
      _active = true;
      scheduleMicrotask(_drain);
    }
    return entry.future;
  }

  Future<void> _drain() async {
    while (_waiting.isNotEmpty) {
      final batch = _waiting.take(24).toList();
      _waiting.removeRange(0, batch.length);
      try {
        final results = await compute(_readBatch, (
          sources: [
            for (final p in batch)
              (folder: p.directory.path, book: p.book != null),
          ],
          metadata: metadata,
          storage: storage,
        ));
        for (final (i, p) in batch.indexed) {
          _cache[p]!.complete(results[i]);
        }
      } catch (_) {
        for (final p in batch) {
          if (!_cache[p]!.isCompleted)
            _cache[p]!.complete(const GalleryFacts());
        }
      }
    }
    _active = false;
  }
}
