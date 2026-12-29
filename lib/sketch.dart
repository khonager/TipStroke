import 'ink_mode.dart';
import 'paper_surface.dart';
export 'paper_surface.dart';
import 'lettering.dart';
import 'vector_source.dart';
import 'vector_art.dart';
import 'vector_objects.dart';
import 'tip_studio_settings.dart';

import 'dart:async' show Timer;
import 'dart:isolate';
import 'dart:developer' show Timeline;
import 'dart:collection' show MapBase;
import 'dart:convert';
import 'dart:io' show File, Directory, ZLibEncoder;
import 'video_edit.dart';
export 'video_edit.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/foundation.dart' show ChangeNotifier, ValueNotifier, listEquals, mapEquals;
import 'photo_layer.dart';
import 'photo_mask_projection.dart';
import 'layer_blend.dart';
import 'layer_filters.dart';
import 'linked_paint.dart';
export 'layer_filters.dart' show RasterFilter, FilterSettings, ColorizeInputs;
export 'layer_blend.dart' show LayerBlendMode;
import 'brush_catalog.dart';
import 'stamp_dynamics.dart';
import 'desk_stroke.dart';
import 'native_graphite_grain.g.dart';
import 'brush_aids.dart';
export 'brush_aids.dart';
import 'tip_adjustments.dart';

import 'selection_geometry.dart';
import 'canvas_resize.dart';
import 'page_orientation.dart';
import 'cel_tiles.dart';
import 'paint_coverage.dart';
part 'selection_edits.dart';
part 'layer_actions.dart';
part 'merge_storage.dart';
part 'text_layers.dart';
part 'layer_content.dart';
part 'path_commands.dart';
part 'character.dart';
part 'shadow_pull.dart';
part 'wet_paint.dart';
part 'shape_rows.dart';
part 'flood_fill.dart';
part 'fill_bridge.dart';
part 'fill_grain.dart';
part 'smart_selection.dart';
part 'color_push.dart';
part 'retouch_filter.dart';
part 'clone_stamp.dart';
part 'pixel_tip.dart';
part 'bubble_tip.dart';
part 'plume_tip.dart';
part 'soft_dab.dart';
part 'continuous_stroke.dart';
part 'even_paint.dart';
part 'stroke_texture.dart';
part 'stamp_mask.dart';
part 'last_stroke.dart';
part 'ink_replay.dart';
part 'ordered_ink.dart';
part 'undo_branches.dart';
part 'multi_layer_erase.dart';
part 'lasso_fill.dart';
part 'sketch_effects.dart';
part 'replace_color.dart';

part 'sketch_timeline.dart';
part 'motion_guides.dart';
part 'motion_selection.dart';
part 'gesture_take.dart';
part 'resolution_reduction.dart';

int? _readLinkedColor(Object? value) {
  if (value == null) return null;
  if (value is! int || value < 0xff000000 || value > 0xffffffff) {
    throw const FormatException('Invalid linked paint color.');
  }
  return value;
}

enum DrawingTool {
  pencil, pen, eraser, smudge, select, blur, pixelate, cloneStamp;

  bool get filtersPixels => this == blur || this == pixelate;
  bool get retouches => this == smudge || filtersPixels || this == cloneStamp;
}

enum InkNib { pressure, direct, chisel, stabilized, tiltShading }

class _LayerGroup {
  _LayerGroup(this.id, {this.visible = true, this.opacity = 1});
  final String id;
  bool visible;
  double opacity;
}

class _Layer {
  _Layer({this.name = ''});
  final thumbnailIdentity = Object();
  String name;
  String id = '';
  String? clipSourceId, filterSourceId;
  _LayerGroup? group;
  String? get groupId => group?.id;
  bool get shown => visible && (group?.visible ?? true);
  double get strength => opacity * (group?.opacity ?? 1);
  CharacterPart? part;
  int? linkedColor;
  String? pageColorId;

  int paintPixel(int pixel) => linkedPaintPixel(pixel, linkedColor);
  Uint32List? paintTile(Uint32List? tile) => linkedPaintTile(tile, linkedColor);

  ColorizeInputs? colorize;
  FilterSettings? filter;
  bool visible = true;
  double opacity = 1;
  LayerBlendMode blendMode = LayerBlendMode.normal;
  bool alphaLocked = false;
  Lettering? lettering;
  VectorSource? vectorSource;
  bool userLocked = false;
  bool get locked => userLocked || lettering != null || vectorSource != null;
  set locked(bool value) => userLocked = value;
  bool reference = false;
  PhotoLayer? photo;
  final photoPoses = <String, PhotoLayer>{};

  Map<String, dynamic> metadata({
    Map<String, Uint8List>? maskBytes,
    bool rasterPreview = false,
  }) {
    Map<String, Map<String, String>>? edits;
    late final refs = Map<Map<int, Uint8List>, String>.identity();
    late final blobs = Map<Uint8List, String>.identity();
    void retain(String ref, PhotoLayer p) {
      if (p.retouch.isEmpty || refs.containsKey(p.retouch)) return;
      refs[p.retouch] = ref;
      final tiles = (edits ??= {})[ref] = <String, String>{};
      for (final e in p.retouch.entries) {
        tiles['${e.key}'] = blobs.putIfAbsent(e.value, () {
          if (maskBytes == null) return base64Encode(e.value);
          final name = 'retouch-${blobs.length}';
          maskBytes[name] = e.value;
          return name;
        });
      }
    }
    if (!rasterPreview && photo != null) retain('base', photo!);
    final maskRefs = Map<Uint8List, String>.identity();
    final sets = <String, dynamic>{};
    if (!rasterPreview)
      for (final entry in photoPoses.entries) {
        final p = entry.value;
        retain(entry.key, p);
        if (identical(p.original, photo?.original) ||
            (p.masks.isEmpty && photo?.masks.isEmpty == true) ||
            maskRefs.containsKey(p.original))
          continue;
        maskRefs[p.original] = entry.key;
        final data = p.maskBytes;
        maskBytes?[entry.key] = data;
        sets[entry.key] = {
          'masks': p.metadata['masks'],
          if (maskBytes == null) 'inline': base64Encode(data),
        };
      }
    return {
      if (edits != null) 'photoRetouches': edits,
      if (sets.isNotEmpty) 'photoMaskSets': sets,
      'name': name,
      if (linkedColor != null) 'linkedColor': linkedColor,
      if (pageColorId != null) 'pageColorId': pageColorId,
      if (backgroundTiles != null) 'timelineBackground': true,
      if (colorize != null) 'colorizeMask': colorize!.metadata,
      if (filter != null) 'filter': filter!.metadata,
      if (filterSourceId != null) 'filterSourceId': filterSourceId,
      'id': id,
      if (clipSourceId != null) 'clipSourceId': clipSourceId,
      if (groupId != null) 'groupId': groupId,
      if (part case final p?) 'characterPart': [p.character, p.slot, p.choice],
      // Keep the effective appearance readable by existing raster consumers.
      'visible': shown && (!rasterPreview || activePhoto?.coverageOnly != true),
      'opacity': strength,
      if (!rasterPreview && group != null && (!group!.visible || group!.opacity != 1))
        'groupAppearance': {
          'visible': group!.visible,
          'opacity': group!.opacity,
          'memberVisible': visible,
          'memberOpacity': opacity,
        },
      'blendMode': blendMode.storage,
      'alphaLocked': alphaLocked,
      'locked': userLocked,
      if (lettering != null) 'lettering': lettering!.metadata,
      if (!rasterPreview && vectorSource != null) 'vectorSource': vectorSource!.metadata,
      'reference': reference,
      if (!rasterPreview && photo != null) 'photo': photo!.metadata,
      if (!rasterPreview && photoPoses.isNotEmpty)
        'photoPoses': {
          for (final e in photoPoses.entries)
            e.key: {
              if (maskRefs[e.value.original] != null)
                'maskRef': maskRefs[e.value.original],
              if (e.value.retouch.isNotEmpty) 'retouchRef': refs[e.value.retouch],
              ...e.value.poseMetadata,
            },
        },
    };
  }

  void restoreMetadata(
    Map<String, dynamic> values, {
    Uint8List? photoBytes,
    Map<String, Uint8List> maskBytes = const {},
  }) {
    final metadata = values['photo'];
    if (metadata != null) {
      final inline = values['photoSource'];
      final bytes =
          photoBytes ?? (inline is String ? base64Decode(inline) : null);
      if (metadata is! Map<String, dynamic> || bytes == null)
        throw const FormatException('Missing image source.');
      photo = PhotoLayer.fromMetadata(metadata, bytes);
    } else if (photoBytes != null) {
      throw const FormatException('Unexpected image attachment.');
    }
    final title = values['name'],
        shown = values['visible'],
        strength = values['opacity'],
        mode = values['blendMode'],
        lock = values['alphaLocked'];
    if (title is! String ||
        shown is! bool ||
        strength is! num ||
        !strength.isFinite ||
        strength < 0 ||
        strength > 1 ||
        mode is! String ||
        lock is! bool) {
      throw const FormatException('Invalid layer settings');
    }
    final priorId = values['id'],
        clip = values['clipSourceId'],
        group = values['groupId'];
    if ((priorId != null && priorId is! String) ||
        (clip != null && clip is! String) ||
        (group != null && group is! String))
      throw const FormatException('Invalid layer links');
    linkedColor = _readLinkedColor(values['linkedColor']);
    lettering = Lettering.read(values['lettering']);
    vectorSource = VectorSource.read(values['vectorSource']);
    pageColorId = values['pageColorId'] as String?;
    id = priorId as String? ?? '';
    clipSourceId = clip as String?;
    if (group is String) this.group = _LayerGroup(group);
    part = _readPart(values['characterPart']);
    final colors = values['colorizeMask'],
        effect = values['filter'],
        sourceId = values['filterSourceId'];
    if ((colors != null && colors is! Map<String, dynamic>) ||
        (effect != null && effect is! Map<String, dynamic>) ||
        (sourceId != null && sourceId is! String))
      throw const FormatException('Invalid layer adjustment');
    colorize = colors == null
        ? null
        : ColorizeInputs.fromMetadata(colors as Map<String, dynamic>);
    filter = effect == null ? null : readFilter(effect as Map<String, dynamic>);
    filterSourceId = sourceId as String?;
    if (values['timelineBackground'] == true) backgroundTiles = {};
    if (photo != null) {
      final poses = (values['photoPoses'] as Map<String, dynamic>?) ?? {};
      final sources = PhotoFrameSources(photo!, values, maskBytes);
      photo = sources.base;
      for (final frame in poses.keys) {
        photoPoses[frame] = sources.forFrame(frame);
      }
    }
    name = title;
    visible = shown;
    opacity = strength.toDouble();
    final appearance = values['groupAppearance'];
    if (appearance != null && this.group != null) {
      if (appearance is! Map ||
          appearance['visible'] is! bool || appearance['memberVisible'] is! bool ||
          appearance['opacity'] is! num || appearance['memberOpacity'] is! num) {
        throw const FormatException('Invalid group appearance');
      }
      final scale = (appearance['opacity'] as num).toDouble();
      final member = (appearance['memberOpacity'] as num).toDouble();
      if (!scale.isFinite || scale < 0 || scale > 1 ||
          !member.isFinite || member < 0 || member > 1) {
        throw const FormatException('Invalid group opacity');
      }
      this.group!.visible = appearance['visible'] as bool;
      this.group!.opacity = scale;
      visible = appearance['memberVisible'] as bool;
      opacity = member;
    }
    blendMode = LayerBlendMode.fromStorage(mode);
    alphaLocked = lock;
    locked = values['locked'] as bool? ?? false;
    reference = values['reference'] as bool? ?? false;
    if (vectorSource != null && (lettering != null || photo != null ||
        filter != null || filterSourceId != null || colorize != null ||
        alphaLocked || linkedColor != null || pageColorId != null ||
        backgroundTiles == null)) {
      throw const FormatException('Invalid SVG layer configuration.');
    }
  }

  PhotoLayer? get activePhoto =>
      backgroundTiles == null ? photoPoses[frameId] ?? photo : photo;
  Map<int, Uint32List>? backgroundTiles;
  Iterable<Map<int, Uint32List>> get paintStores sync* {
    if (backgroundTiles case final shared?) yield shared;
    yield* cels.values;
  }
  String frameId = 'frame-1';
  final cels = <String, Map<int, Uint32List>>{};
  Map<int, Uint32List> get existingTiles => backgroundTiles ?? cels[frameId] ?? const {};
  Map<int, Uint32List> get tiles =>
      backgroundTiles ?? cels.putIfAbsent(frameId, () => {});
}

// Swapping moves tile ownership between history and the document, on both undo and redo.
class _Edit {
  _Edit(this.weight, this.swap, {this.selectedBefore, this.selectedAfter, this.videoEdit = false, this.retouch});
  final _RetouchStep? retouch;
  final Object token = Object();
  final bool videoEdit;
  final PixelSelection? selectedBefore, selectedAfter;
  final int weight;
  final void Function() swap;
}

typedef _TileState = Map<int, Uint32List?>;

// The same copy-on-write buffers used by Undo. While an edit is on _undo,
// its swap map contains the pixels immediately before that stroke.
typedef _RetouchStep = ({
  PhotoLayer source, PhotoLayer result, _TileState pixels, int geometry,
});

// A committed tile buffer remains immutable while a background save is in flight.
class SketchDiskLayer {
  SketchDiskLayer(
    this.metadata,
    this.tiles, {
    this.photoBytes,
    this.maskBytes = const {},
  });
  final Map<String, Uint8List> maskBytes;
  final Uint8List? photoBytes;
  final Map<String, dynamic> metadata;
  final Map<int, Uint32List> tiles;
  final cels = <String, Map<int, Uint32List>>{};

  // The empty frame ID denotes the current raster or a shared background.
  // Include references explicitly because Expandos do not cross isolates.
  final paint = <String, Map<int, PaintCoverage>>{};
  Map<int, Uint32List> frameTiles(String id) => id.isEmpty ? tiles : cels[id]!;

  void capturePaint() {
    if (!PaintCoverage.hasData) return;
    void capture(String id, Map<int, Uint32List> raster) {
      for (final k in raster.keys) {
        final tile = CelTiles.identityOf(raster, k)!;
        if (PaintCoverage.lookup(tile) case final mark?) {
          (paint[id] ??= {})[k] = mark;
        }
      }
    }
    capture('', tiles);
    cels.forEach(capture);
  }

  void restorePaint() {
    for (final frame in paint.entries) {
      final raster = frameTiles(frame.key);
      for (final e in frame.value.entries) {
        e.value.attach(CelTiles.identityOf(raster, e.key)!);
      }
    }
  }
}

class SketchDiskImage {
  SketchDiskImage(
    this.width,
    this.height,
    this.active,
    this.layers, {
    this.timeline,
    this.vectorFrames,
    this.galleryRotationQuarterTurns = 0,
    this.backgroundColor = 0xffffffff,
    this.backgroundOpacity = 1,
    this.paperSurface = PaperSurface.solid,
    this.videoSources = const {},
    this.nativeReplayDirectory,
    this.progressDirectory,
  });
  final Map<String, dynamic>? timeline;
  final List<String>? vectorFrames;
  final int galleryRotationQuarterTurns;
  final int backgroundColor;
  final double backgroundOpacity;
  final PaperSurface paperSurface;
  final Map<String, File> videoSources;
  final Directory? nativeReplayDirectory, progressDirectory;
  final int width, height, active;
  final List<SketchDiskLayer> layers;
}

// A suspended impression owns its original paint exchange. Restart only
// the geometry calculation, never the pickup or the rows already visited.
class _DabSlice {
  _DabSlice(this.copy, this.row, int width, this.pigment, this.opacity,
      this.wet, this.edge, this.burn, this.gradation)
      : rows = (4096 ~/ width).clamp(1, 64);
  final int copy, rows, pigment;
  final double opacity, edge, burn, gradation;
  final _PaintReservoir? wet;
  int row, remaining = 0;
  _VisibleRows? visible;
}

// A permutation of the stamp's y coordinates, fixed for this impression
// even if the viewport changes before it drains. The deadline cursor still
// counts monotonically. Each row is visited once using its true coordinates.
class _VisibleRows {
  _VisibleRows(this.top, this.first, this.focus, this.end);
  final int top, first, focus, end;

  int row(int index) {
    if (index >= end) return index;
    final offset = index - top;
    // Visible rows from contact to bottom, then the rest of the visible
    // band. Finally fill the offscreen rows above and below the viewport.
    if (offset < end - focus) return focus + offset;
    if (offset < end - first) return first + offset - (end - focus);
    return index - (end - first);
  }
}

class Sketch {
  // Only the isolated factory Jetpack Soft comparison pad redirects particles.
  void Function(Offset, double, double)? labSoftDab;
  // SVG frames are authoritative in a vector project. The raster layer is
  // a replaceable cover for the gallery and older still-image consumers.
  List<String>? vectorFrames;
  int galleryRotationQuarterTurns = 0;
  PageOrientation get page => PageOrientation(width, height, galleryRotationQuarterTurns);
  int get pageWidth => page.displayWidth;
  int get pageHeight => page.displayHeight;

  Future<bool> resizePage(CanvasEdges edges) {
    // Undo each clockwise turn of the visible edge labels.
    for (var i = 0; i < galleryRotationQuarterTurns; i++) {
      edges = CanvasEdges(edges.top, edges.right, edges.bottom, edges.left);
    }
    return resizeArtwork(edges.width(width), edges.height(height),
        offsetX: edges.left, offsetY: edges.top);
  }

  int _onionBefore = 1, _onionAfter = 1;
  double _onionOpacity = .3;
  bool _onionPreview = false;
  bool _explicitTimeline = false;
  _RevealCapture? _capture;
  final guides = MotionGuides();
  _LiveRecording? _live;
  final _frames = [_Frame('frame-1')];
  List<int>? _frameEndTicks;
  final _repeatSections = <RepeatSection>[];
  int _selectedFrame = 0, _frameSerial = 1, _fps = 12;
  PlaybackMode _playbackMode = PlaybackMode.loop;
  // Snapshots share immutable, committed tile buffers with the editor.
  Map<int, Uint32List> _committedLayerTiles(
    _Layer layer, {
    bool rowMajor = false,
  }) {
    int index(int key) =>
        rowMajor ? key ~/ _stride * columns + key % _stride : key;
    final tiles = rowMajor
        ? {for (final e in layer.existingTiles.entries) index(e.key): e.value}
        : CelTiles.snapshotOf(layer.existingTiles);
    // A save started during the next gesture must contain only finished edits.
    final provisional =
        _selectionEdit?.before[layer] ??
        _eraseTargets
            ?.where((target) => target.layer == layer)
            .firstOrNull
            ?.before ??
        (identical(layer, _layers[_active]) ? _before : null);
    if (provisional != null) {
      for (final e in provisional.entries) {
        if (e.value == null) {
          tiles.remove(index(e.key));
        } else {
          tiles[index(e.key)] = e.value!;
        }
      }
    }
    return tiles;
  }

  /// A sparse read-only snapshot for an individual layer thumbnail. Keys are
  /// row-major tile positions within the current canvas; buffers stay shared.
  Map<int, Uint32List> layerThumbnailTiles(int index) {
    final layer = _layers[index];
    if (!mediaDrawingActive && layer.backgroundTiles == null) return const {};
    return _committedLayerTiles(layer, rowMajor: true);
  }

  ({Object layer, String? cel, bool covered}) layerThumbnailIdentity(
    int index,
  ) {
    final layer = _layers[index];
    final shared = layer.backgroundTiles != null;
    return (
      layer: layer.thumbnailIdentity,
      cel: shared ? null : frameId(_selectedFrame),
      covered: shared || mediaDrawingActive,
    );
  }

  SketchDiskImage snapshotForDisk({
    bool currentFrameOnly = false,
    bool backgroundOnly = false,
  }) => _snapshot(
    currentFrameOnly: currentFrameOnly,
    backgroundOnly: backgroundOnly,
  );

  // Share only row-major tile addresses with the live preview. In-progress
  // buffers stay private to the editor and never enter a save snapshot.
  Iterable<int> get strokeTileIndices sync* {
    final targets = _eraseTargets;
    final keys = targets == null
        ? _before?.keys ?? const <int>[]
        : targets.expand((target) => target.before.keys).toSet();
    for (final key in keys) {
      yield key ~/ _stride * columns + key % _stride;
    }
  }

  SketchDiskImage snapshotForCanvasPreview() =>
      _snapshot(currentFrameOnly: true, showAppearancePreview: true);

  SketchDiskImage snapshotForFramePreview(int index) =>
      _snapshot(currentFrameOnly: true, previewFrameId: frameId(index));

  SketchDiskImage snapshotForMediaPreview(int timeUs) {
    final frame = drawingFrameAtUs(timeUs);
    return frame < 0
        ? snapshotForDisk(currentFrameOnly: true, backgroundOnly: true)
        : snapshotForFramePreview(frame);
  }

  SketchDiskImage _snapshot({
    required bool currentFrameOnly,
    bool backgroundOnly = false,
    bool showAppearancePreview = false,
    String? previewFrameId,
  }) {
    final layers = <SketchDiskLayer>[];
    final displayOnly = previewFrameId != null || showAppearancePreview;
    final clipSources = displayOnly
        ? _layers.map((layer) => layer.clipSourceId).whereType<String>().toSet()
        : const <String>{};
    final displayOrder = showAppearancePreview ? (_dropPreviewOrder ?? _layers) : _layers;
    for (final layer in displayOrder) {
      final otherFrame =
          previewFrameId != null &&
          layer.backgroundTiles == null &&
          layer.frameId != previewFrameId;
      final maskBytes = <String, Uint8List>{};
      final metadata = layer.metadata(
        maskBytes: maskBytes,
        rasterPreview: currentFrameOnly,
      );
      if (showAppearancePreview && (_groupPreview != null || _dropAppearance.isNotEmpty)) {
        metadata['opacity'] = _displayOpacity(layer);
        metadata['visible'] = _displayVisible(layer) && layer.activePhoto?.coverageOnly != true;
      }
      final preview = showAppearancePreview ? _layerPreview : null;
      if (preview != null && identical(preview.layer, layer)) {
        metadata['opacity'] = preview.opacity;
        metadata['blendMode'] = preview.mode.storage;
      }
      if (otherFrame) {
        final photo = layer.photoPoses[previewFrameId] ?? layer.photo;
        metadata['visible'] = layer.shown && photo?.coverageOnly != true;
      }
      // Retain hidden clipping sources. Other invisible paint cannot contribute
      // to a display preview, including an inactive cel still on compressed tiles.
      final skipPaint = displayOnly &&
          (metadata['visible'] == false || metadata['opacity'] == 0) &&
          !clipSources.contains(layer.id);
      final Map<int, Uint32List> tiles;
      if (skipPaint ||
          (currentFrameOnly && layer.backgroundTiles == null &&
              (backgroundOnly || (previewFrameId == null && !mediaDrawingActive)))) {
        tiles = {};
      } else if (otherFrame) {
        final otherTiles = layer.cels[previewFrameId];
        tiles = otherTiles is CelTiles ? otherTiles.snapshot() : Map.of(otherTiles ?? const {});
      } else {
        tiles = _committedLayerTiles(layer);
      }
      layers.add(
        SketchDiskLayer(
          metadata,
          tiles,
          photoBytes: currentFrameOnly ? null : layer.photo?.original,
          maskBytes: maskBytes,
        ),
      );
    }
    if (!currentFrameOnly)
      for (var i = 0; i < layers.length; i++) {
        for (final e in _layers[i].cels.entries) {
          if ((e.key != frameId(_selectedFrame) ||
                  _layers[i].backgroundTiles != null) &&
              e.value.isNotEmpty)
            layers[i].cels[e.key] = e.value is CelTiles
                ? (e.value as CelTiles).snapshot()
                : Map.of(e.value);
        }
        layers[i].capturePaint();
      }
    return SketchDiskImage(
      width,
      height,
      _active,
      layers,
      timeline: currentFrameOnly ? null : _timelineMetadata,
      vectorFrames: currentFrameOnly ? null : vectorFrames,
      progressDirectory: currentFrameOnly ? null : progressDirectory,
      nativeReplayDirectory: currentFrameOnly ? null : nativeReplayDirectory,
      videoSources: currentFrameOnly
          ? const {}
          : {
              for (final a in [
                ...?_videoEdit?.assets.values,
                ...sounds.map((s) => s.asset),
              ])
                if (pendingVideoSources[a.fileName] != null ||
                    videoDirectory != null)
                  a.fileName:
                      pendingVideoSources[a.fileName] ??
                      File('${videoDirectory!.path}/media/${a.fileName}'),
            },
      galleryRotationQuarterTurns: galleryRotationQuarterTurns,
      paperSurface: showAppearancePreview ? displaySurface : paperSurface,
      backgroundColor: showAppearancePreview
          ? _paperPreview?.$1 ?? backgroundColor
          : backgroundColor,
      backgroundOpacity: showAppearancePreview
          ? _paperPreview?.$2 ?? backgroundOpacity
          : backgroundOpacity,
    );
  }

  void restoreFromDisk(SketchDiskImage image) {
    if (!_validSize(image.width, image.height) ||
        image.layers.isEmpty ||
        image.layers.length > maxLayers ||
        image.active < 0 ||
        image.active >= image.layers.length) {
      throw const FormatException('Invalid canvas dimensions or layers');
    }
    final cols = (image.width + tileSize - 1) ~/ tileSize;
    final rows = (image.height + tileSize - 1) ~/ tileSize;
    final timeline = Sketch().._restoreTimeline(image.timeline);
    final frameIds = timeline._frames.map((f) => f.id).toSet();
    final restored = <_Layer>[];
    for (final saved in image.layers) {
      final layer = _Layer()
        ..restoreMetadata(
          saved.metadata,
          photoBytes: saved.photoBytes,
          maskBytes: saved.maskBytes,
        );
      if (layer.vectorSource case final source?) {
        if (source.size != Size(image.width.toDouble(), image.height.toDouble()) ||
            saved.cels.isNotEmpty) throw const FormatException('Invalid SVG layer geometry.');
      }
      layer.frameId = timeline.frameId(timeline.selectedFrame);
      if (saved.cels.keys.any(
        (id) =>
            !frameIds.contains(id) ||
            (id == layer.frameId && layer.backgroundTiles == null),
      ))
        throw const FormatException('Unknown cel frame');
      void restoreTiles(
        Map<int, Uint32List> tiles,
        Map<int, Uint32List> store,
      ) {
        for (final tile in tiles.entries) {
          if (tile.key < 0 ||
              tile.key % _stride >= cols ||
              tile.key ~/ _stride >= rows ||
              tile.value.length != tilePixels) {
            throw const FormatException('Invalid layer tile');
          }
          store[tile.key] = tile.value;
        }
      }

      if (saved.tiles.isNotEmpty) restoreTiles(saved.tiles, layer.tiles);
      for (final cel in saved.cels.entries) {
        final tiles = cel.value;
        if (tiles is CelTiles) {
          if (tiles.keys.any((key) => key < 0 || key % _stride >= cols || key ~/ _stride >= rows)) {
            throw const FormatException('Invalid layer tile');
          }
          layer.cels[cel.key] = tiles.snapshot();
        } else {
          restoreTiles(tiles, layer.cels.putIfAbsent(cel.key, () => {}));
        }
      }
      saved.restorePaint();
      restored.add(layer);
    }
    _prepareLayerLinks(restored);
    if (!image.backgroundOpacity.isFinite ||
        image.backgroundOpacity < 0 ||
        image.backgroundOpacity > 1) {
      throw const FormatException('Invalid canvas background opacity');
    }
    cancel();
    _layers
      ..clear()
      ..addAll(restored);
    _restoreTimeline(image.timeline);
    vectorFrames = image.vectorFrames;
    _syncVideoCel();
    galleryRotationQuarterTurns = image.galleryRotationQuarterTurns % 4;
    _backgroundColor = image.backgroundColor;
    _backgroundOpacity = image.backgroundOpacity;
    _surface = image.paperSurface;
    _active = image.active;
    _clearHistory();
    _before = null;
    _selectionEdit = null;
    _last = null;
    selection = null;
    _setGeometry(image.width, image.height);
  }

  Sketch({int width = 768, int height = 1024}) {
    if (!_validSize(width, height))
      throw ArgumentError('Unsupported canvas size');
    _setGeometry(width, height);
  }

  /// An isolated dab can sample a larger document footprint per raster pixel
  /// when the viewport covers too many document pixels for a live preview.
  factory Sketch.forTipPreview({
    required int width,
    required int height,
    required int documentPixelsPerSample,
    Offset? documentOrigin,
  }) => Sketch(width: width, height: height)
    .._dabPixelSize = documentPixelsPerSample.toDouble()
    // Keep the paper grain anchored when the preview crop grows or shrinks.
    .._dabDocumentOrigin = documentOrigin ?? Offset(
      (maxDimension - width * documentPixelsPerSample) / 2,
      (maxDimension - height * documentPixelsPerSample) / 2,
    );

  double _dabPixelSize = 1;
  Offset _dabDocumentOrigin = Offset.zero;

  static const tileSize = 128;
  static const tilePixels = tileSize * tileSize;
  static const maxDimension = 8192;
  static const maxLayers = 64;
  static const historyTileBudget = 256;
  static const _tileReferenceBytes = 32;
  static int _sharedCelHistoryWeight(Iterable<Map<int, Uint32List>> cels) {
    final references = cels.fold<int>(0, (n, cel) => n + cel.length);
    const tileBytes = tilePixels * 4;
    return (references * _tileReferenceBytes + tileBytes - 1) ~/ tileBytes;
  }
  int? layerMemoryAllowance;
  bool _receivedMemoryPressure = false;

  int get undoBudgetTiles {
    final allowance = layerMemoryAllowance;
    if (allowance == null) return historyTileBudget;
    const mib = 1024 * 1024;
    const tileBytes = tilePixels * 4;
    final maximum = _receivedMemoryPressure ? historyTileBudget : 96 * mib ~/ tileBytes;
    const minimum = 8 * mib ~/ tileBytes;
    // Leave room for the editor and viewport. Charge allocated paint rather
    // than every empty tile position of a large canvas.
    var remaining = allowance * 6 - 32 * mib - math.min(tileCount * tileBytes, 16 * mib);
    final countedPhotos = Set<Uint8List>.identity();
    late final retouches = Set<Map<int, Uint8List>>.identity();
    var references = 0;
    for (final layer in _layers) {
      references += layer.backgroundTiles?.length ?? 0;
      for (final cel in layer.cels.values) {
        references += cel.length;
      }
      void chargePhoto(PhotoLayer? photo) {
        if (photo != null && photo.retouch.isNotEmpty && retouches.add(photo.retouch)) {
          for (final bytes in photo.retouch.values) {
            if (countedPhotos.add(bytes)) remaining -= bytes.length;
          }
        }
        if (photo != null && countedPhotos.add(photo.original)) {
          remaining -= photo.original.length;
        }
      }
      if (layer.vectorSource case final source?) remaining -= source.metadata.length * 2;
      chargePhoto(layer.photo);
      for (final pose in layer.photoPoses.values) {
        chargePhoto(pose);
      }
    }
    // Each cel owns its map, while duplicated frames share paint buffers
    // until a stroke changes a tile. Avoid traversing pixels when even the
    // pessimistic buffer count leaves the full history allowance available.
    remaining -= references * _tileReferenceBytes;
    if (remaining - references * tileBytes >= maximum * tileBytes) return maximum;
    if (remaining <= minimum * tileBytes) return minimum;
    final counted = Set<TypedData>.identity();
    for (final layer in _layers) {
      for (final tiles in layer.paintStores) {
        final retained = tiles is CelTiles ? tiles.retainedData : tiles.values;
        for (final buffer in retained) {
          if (counted.add(buffer)) remaining -= buffer.lengthInBytes;
          if (remaining <= minimum * tileBytes) return minimum;
        }
      }
    }
    return (remaining ~/ tileBytes).clamp(minimum, maximum);
  }

  void reportMemoryPressure() {
    _copiedPaint = null;
    _forgetBranches();
    if (_previewOwner == null) _strokes = [];
    _pendingStroke = null;
    hasMemoryWarning = true;
    _receivedMemoryPressure = true;
    for (final layer in _layers) {
      for (final cel in layer.cels.entries) {
        if (cel.key != layer.frameId && cel.value is CelTiles) {
          (cel.value as CelTiles).evict();
        }
      }
    }
  }
  // Document tile keys stay stable as canvas dimensions change.
  static const _stride = maxDimension ~/ tileSize;
  late int _width, _height;
  int get width => _width;
  int get height => _height;
  int get columns => (width + tileSize - 1) ~/ tileSize;
  int get rows => (height + tileSize - 1) ~/ tileSize;
  int get tileCount => columns * rows;
  int generation = 0;
  late List<int> revisions;
  // Concurrent fill preparations share this token until a displayed tile changes.
  Object? _preparedFillRevision;
  PreparedFill? _fillPreview;
  // Bound the tile scan in sparse fitted views. Once a tile has contributed,
  // keep its column eligible through undo, erasure and pending texture uploads.
  late Uint8List _firstTouchedColumn, _pastTouchedColumn;
  ({int first, int end}) touchedColumns(int row) =>
      (first: _firstTouchedColumn[row], end: _pastTouchedColumn[row]);
  late List<int> _contentRevisions;
  int contentRevision(int index) => _contentRevisions[index];
  ({String name, int width, int height, Map<int, Uint32List> tiles})? _copiedPaint;
  final _layers = [_Layer(name: 'Layer 1')..id = '1'];
  List<TimedClip> _sounds = const [];
  List<TimedClip> get sounds => _sounds;

  // Commit extraction and muting the original as one undoable operation.
  void setSounds(List<TimedClip> next, {VideoEdit? video}) {
    if (next.any((s) => s.asset.kind != "audio" && s.asset.kind != "video") ||
        next.length > 1000 ||
        next.map((s) => s.clip.id).toSet().length != next.length)
      throw const FormatException('Invalid sound list');
    var pending = List<TimedClip>.unmodifiable(next);
    void swap() {
      final old = _sounds;
      _sounds = pending;
      pending = old;
      if (video != null) {
        final oldVideo = _videoEdit;
        _videoEdit = video;
        video = oldVideo;
      }
    }

    swap();
    _remember(1, swap, videoEdit: true);
  }
  VideoEdit? _videoEdit;
  int _videoPositionUs = 0;
  bool _covered = true;
  DrawingCoverage? _mediaCoverage;
  VideoEdit? get videoEdit => _videoEdit;
  // Transient only. Autosave and export always read the committed edit.
  ({VideoEdit edit, int us})? clipDraft;
  VideoEdit? get previewEdit => clipDraft?.edit ?? _videoEdit;
  int get previewTimeUs => clipDraft?.us ?? _videoPositionUs;
  int get videoPositionUs => _videoPositionUs;
  final Map<String, File> pendingVideoSources = {};
  Directory? videoDirectory;
  Directory? nativeReplayDirectory, progressDirectory;
  int Function(int, int)? previewBase;
  Map<String, int Function(int, int)> previewMediaAbove = const {};


  bool setVideoEdit(VideoEdit? edit, {int? positionUs}) {
    if (identical(_videoEdit, edit)) return false;
    final attachSequence = _videoEdit == null && edit != null && _hasUntimedSequence;
    final originalFrame = _selectedFrame;
    var pos = edit == null ? 0 : (positionUs ?? _videoPositionUs).clamp(0, edit.durationUs - 1);
    void swap() {
      final old = _videoEdit, oldPos = _videoPositionUs;
      _videoEdit = edit;
      _frameEndTicks = null;
      _videoPositionUs = pos;
      if (attachSequence) {
        if (edit == null) {
          for (final frame in _frames) {
            frame.sourceTimeUs = null;
            frame.durationUs = null;
          }
          selectFrame(originalFrame);
        } else {
          _timeSequenceByExposure();
        }
      }
      if (attachSequence && _videoEdit != null) _updateDrawingEnd();
      _syncVideoCel();
      edit = old;
      pos = oldPos;
    }

    swap();
    _remember(1, swap, videoEdit: true);
    return true;
  }

  bool get canUndoVideoEdit => canUndo && _undo.last.videoEdit;
  bool get canRedoVideoEdit => canRedo && _redo.last.videoEdit;

  bool seekVideo(int us) {
    final edit = _videoEdit;
    if (edit == null) return false;
    final pos = us.clamp(0, edit.durationUs - 1);
    if (pos == _videoPositionUs) return false;
    cancel();
    _videoPositionUs = pos;
    _syncVideoCel();
    return true;
  }

  PaperSurface _surface = PaperSurface.solid;
  PaperSurface get paperSurface => _surface;
  PaperSurface get displaySurface => _paperPreview?.$3 ?? _surface;
  int backgroundAt(int x, int y) => _surface.pixel(effectiveBackground, x, y);
  int displayBackgroundAt(int x, int y) => displaySurface.pixel(displayBackground, x, y);
  int _backgroundColor = 0xffffffff;
  double _backgroundOpacity = 1;
  int get backgroundColor => _backgroundColor;
  double get backgroundOpacity => _backgroundOpacity;
  int get effectiveBackground =>
      _paperColor(_backgroundColor, _backgroundOpacity);
  static int _paperColor(int color, double opacity) =>
      ((color >>> 24) * opacity).round() << 24 | (color & 0xffffff);
  // Normal source-over layers can be drawn directly onto the paper by the renderer.
  bool get needsBackgroundInTiles =>
      _layers.any((l) => l.shown && l.blendMode != LayerBlendMode.normal);

  ({_Layer layer, double opacity, LayerBlendMode mode})? _layerPreview;
  bool get previewingLayerOpacity =>
      _groupPreview != null || _layerPreview != null && _layerPreview!.opacity != _layerPreview!.layer.strength;

  bool get _hasOnionNeighbors => _onionPreview && _onionOpacity > 0 &&
      ((_onionBefore > 0 && _selectedFrame > 0) ||
       (_onionAfter > 0 && _selectedFrame + 1 < frameCount));

  /// A normal paint layer can fade directly on tiles where it is the only ink.
  /// The stored pixels and export compositor continue to use straight ARGB.
  ({int index, double opacity})? get isolatedPaint {
    final preview = _layerPreview;
    if (_fillPreview != null || guides.subject != null || guides.gesture != null || _hasOnionNeighbors || _videoEdit != null || _motionLayer != null ||
        displayNeedsBackgroundInTiles) return null;
    final layer = preview?.layer ?? _layers[_active];
    if (_layers.length > 1 && layer.existingTiles.isEmpty) return null;
    if (!_displayVisible(layer) || layer.photo != null || layer.clipSourceId != null ||
        layer.blendMode != LayerBlendMode.normal) return null;
    return (index: _layers.indexOf(layer), opacity: preview?.opacity ?? _displayOpacity(layer));
  }

  bool isIsolatedPaintTile(int index, int layerIndex) {
    if (_layers.length == 1) return true;
    final key = index ~/ columns * _stride + index % columns;
    if (!_layers[layerIndex].existingTiles.containsKey(key)) return false;
    for (var i = 0; i < _layers.length; i++) {
      final other = _layers[i];
      if (i != layerIndex && _displayVisible(other) && _displayOpacity(other) > 0 && other.existingTiles.containsKey(key)) {
        return false;
      }
    }
    return true;
  }

  // Every normal source-over layer above the adjusted one multiplies both
  // endpoints by the same transmittance and adds the same foreground color.
  int? get interpolatedOpacityLayer {
    final preview = _layerPreview;
    if (preview == null || preview.mode != LayerBlendMode.normal) return null;
    final index = _layers.indexOf(preview.layer);
    return canInterpolateLayerOpacity(index) ? index : null;
  }

  bool canInterpolateLayerOpacity(int index) =>
      _validLayer(index) && _layers.length >= 2 && _layers[index].shown &&
      _canCacheOpacity && _paperPreview == null && previewBase == null &&
      effectiveBackground >>> 24 == 255 &&
      !_layers.any((layer) => layer.shown && (layer.activePhoto != null ||
          layer.clipSourceId != null || layer.blendMode != LayerBlendMode.normal));

  (Uint32List, Uint32List)? opacityEndpoints(int index, int layerIndex) {
    final key = index ~/ columns * _stride + index % columns;
    if (!_layers[layerIndex].existingTiles.containsKey(key)) return null;
    final without = _compositeTile(index, includeBackground: true, opacityOverride: (layerIndex, 0.0));
    if (without == null) return null;
    final full = _compositeTile(index, includeBackground: true, opacityOverride: (layerIndex, 1.0));
    return full == null ? null : (without, full);
  }

  Uint32List? rawPaintTile(int index, int layerIndex) =>
      _layers[layerIndex].existingTiles[index ~/ columns * _stride + index % columns];

  static const _opacityCacheTileLimit = 128;
  _Layer? _opacityPrefixLayer;
  // Solid fills share tile buffers. During one opacity adjustment neighboring
  // tiles with the same two inputs also share the exact composed pixels.
  ({Uint32List below, Uint32List above, Uint32List pixels})? _lastOpacityBlend;
  final _opacityPrefix = <int, Uint32List>{};
  (int, double, PaperSurface)? _paperPreview;

  int get displayBackground => switch (_paperPreview) {
    (final color, final opacity, _) => _paperColor(color, opacity),
    null => effectiveBackground,
  };

  bool get displayNeedsBackgroundInTiles {
    if (previewMediaAbove.isNotEmpty) return true;
    final preview = _layerPreview;
    if (preview == null && _dropAppearance.isEmpty) return needsBackgroundInTiles;
    return _layers.any(
      (layer) =>
          _displayVisible(layer) &&
          (preview != null && identical(layer, preview.layer) ? preview.mode : layer.blendMode) !=
              LayerBlendMode.normal,
    );
  }

  void _touchLayerAppearance(_Layer layer, {bool preview = false}) {
    void touch(int key) => _touch(key, appearanceOnly: preview);
    layer.existingTiles.keys.forEach(touch);
    if (_hasOnionNeighbors && layer.backgroundTiles == null) {
      final start = math.max(0, _selectedFrame - _onionBefore);
      final end = math.min(frameCount - 1, _selectedFrame + _onionAfter);
      for (var i = start; i <= end; i++) {
        if (i != _selectedFrame) layer.cels[frameId(i)]?.keys.forEach(touch);
      }
    }
  }

  void _touchDisplay() => _layers.forEach(_touchLayerAppearance);

  (_LayerGroup, double)? _groupPreview;

  void previewGroupOpacity(int index, double opacity) {
    if (!_validLayer(index) || !opacity.isFinite) return;
    final group = _layers[index].group;
    if (group == null) return;
    if (_layerPreview != null || (_groupPreview != null && _groupPreview!.$1 != group)) {
      clearLayerAppearancePreview();
    }
    _groupPreview = (group, opacity.clamp(0.0, 1.0));
    for (final layer in _layers) {
      if (layer.group == group) _touchLayerAppearance(layer);
    }
  }

  bool _displayVisible(_Layer layer) => _dropAppearance[layer]?.visible ?? layer.shown;

  double _displayOpacity(_Layer layer) {
    final preview = _groupPreview;
    return preview != null && layer.group == preview.$1
        ? layer.opacity * preview.$2
        : _dropAppearance[layer]?.opacity ?? layer.strength;
  }

  void previewLayerAppearance(int i, double opacity, LayerBlendMode mode) {
    if (!_validLayer(i) || !opacity.isFinite) return;
    final layer = _layers[i];
    if (_groupPreview != null) clearLayerAppearancePreview();
    final previous = _layerPreview;
    final next = (layer: layer, opacity: opacity.clamp(0.0, 1.0) * (layer.group?.opacity ?? 1), mode: mode);
    if (previous == next) return;
    _lastOpacityBlend = null;
    if (!identical(_opacityPrefixLayer, layer)) {
      _opacityPrefix.clear();
      _opacityPrefixLayer = layer;
    }
    final usedBackdrop = displayNeedsBackgroundInTiles;
    _layerPreview = next;
    // A one-layer normal preview draws cached raw tiles with the new alpha.
    // Once that path is active, moving the slider changes no tile image.
    if (_layers.length == 1 && previous?.mode == LayerBlendMode.normal &&
        mode == LayerBlendMode.normal && isolatedPaint != null) return;
    if (usedBackdrop != displayNeedsBackgroundInTiles) {
      _touchDisplay();
    } else {
      if (previous != null && !identical(previous.layer, layer)) {
        _touchLayerAppearance(previous.layer);
      }
      _touchLayerAppearance(layer, preview: true);
    }
  }

  bool clearLayerAppearancePreview() {
    if (_groupPreview != null) {
      _groupPreview = null;
      _touchDisplay();
      return true;
    }
    final previous = _layerPreview;
    if (previous == null) return false;
    final usedBackdrop = displayNeedsBackgroundInTiles;
    _layerPreview = null;
    _lastOpacityBlend = null;
    if (usedBackdrop != needsBackgroundInTiles) {
      _touchDisplay();
    } else {
      _touchLayerAppearance(previous.layer, preview: true);
    }
    return true;
  }

  // Transient system feedback for this open document.
  bool hasMemoryWarning = false;

  void releaseOpacityPreviewCache() {
    _lastOpacityBlend = null;
    _opacityPrefix.clear();
    _opacityPrefixLayer = null;
  }

  bool get canCacheBlendPreview =>
      tileCount > 1 && !_hasOnionNeighbors && _motionLayer == null &&
      _videoEdit == null && previewBase == null && previewMediaAbove.isEmpty &&
      _fillPreview == null && guides.subject == null && guides.gesture == null;

  // Isolate one source over transparent black using the normal mask and
  // linked-colour paths. The display texture applies opacity when drawn.
  Uint32List? blendSourceTile(int layer, int index) => _compositeTile(
    index,
    fromLayer: layer,
    beforeLayer: layer + 1,
    opacityOverride: (layer, 1),
    showPhotoPreview: true,
  );

  bool get _canCacheOpacity =>
      !displayNeedsBackgroundInTiles &&
      !_hasOnionNeighbors &&
      _motionLayer == null && guides.gesture == null &&
      _videoEdit == null;

  _Layer? _opacityWarmTarget(int layerIndex) {
    if (!_validLayer(layerIndex) ||
        !_canCacheOpacity ||
        _layerPreview != null) {
      return null;
    }
    final layer = _layers[layerIndex];
    return layer.shown && layer.blendMode == LayerBlendMode.normal
        ? layer
        : null;
  }

  List<int> opacityWarmTiles(int layerIndex, Rect visible, {bool includeForeground = false}) {
    final layer = _opacityWarmTarget(layerIndex);
    if (layer == null || visible.isEmpty) return const [];
    final available = identical(layer, _opacityPrefixLayer)
        ? _opacityCacheTileLimit - _opacityPrefix.length
        : _opacityCacheTileLimit;
    final viewport = visible.intersect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    if (available <= 0 || viewport.isEmpty) return const [];
    final firstX = (viewport.left / tileSize).floor();
    final firstY = (viewport.top / tileSize).floor();
    final lastX = (viewport.right / tileSize).ceil();
    final lastY = (viewport.bottom / tileSize).ceil();
    final target = layer.existingTiles;
    final neighbors = [
      for (final other in (includeForeground ? _layers : _layers.take(layerIndex)))
        if (!identical(other, layer) && other.shown &&
            other.strength > 0 &&
            other.activePhoto?.coverageOnly != true)
          other.existingTiles,
    ];
    // At high zoom the viewport can be much smaller than either paint map.
    final neighborCount = neighbors.fold<int>(0, (sum, map) => sum + map.length);
    final visibleCount = (lastX - firstX) * (lastY - firstY);
    final scanViewport = visibleCount < math.min(target.length, neighborCount);
    final scanTarget = target.length <= neighborCount;
    Iterable<int> visibleKeys() sync* {
      for (var y = firstY; y < lastY; y++) {
        for (var x = firstX; x < lastX; x++) {
          yield y * _stride + x;
        }
      }
    }

    final Iterable<int> keys;
    if (scanViewport) {
      keys = visibleKeys();
    } else if (scanTarget) {
      keys = target.keys;
    } else {
      keys = neighbors.expand((map) => map.keys);
    }
    final tiles = <int>{};
    for (final key in keys) {
      final x = key % _stride, y = key ~/ _stride;
      if (x < firstX || x >= lastX || y < firstY || y >= lastY) continue;
      if (identical(layer, _opacityPrefixLayer) &&
          _opacityPrefix.containsKey(key))
        continue;
      if ((scanViewport || !scanTarget) && !target.containsKey(key)) continue;
      if ((scanViewport || scanTarget) &&
          !neighbors.any((map) => map.containsKey(key))) continue;
      tiles.add(y * columns + x);
      if (tiles.length >= available) break;
    }
    return tiles.toList();
  }

  /// Precompute a visible prefix before a drag without changing its preview.
  bool warmOpacityTile(int layerIndex, int index) {
    final layer = _opacityWarmTarget(layerIndex);
    if (layer == null || index < 0 || index >= tileCount) return false;
    if (!identical(_opacityPrefixLayer, layer)) {
      _opacityPrefix.clear();
      _opacityPrefixLayer = layer;
    }
    if (_opacityPrefix.length >= _opacityCacheTileLimit) return false;
    final key = (index ~/ columns) * _stride + index % columns;
    if (layerIndex > 0 && layer.existingTiles.containsKey(key) && !_opacityPrefix.containsKey(key)) {
      final backdrop = _compositeTile(index, beforeLayer: layerIndex);
      if (backdrop != null) _opacityPrefix[key] = backdrop;
    }
    return true;
  }

  void previewPaper(int color, double opacity, {PaperSurface? surface}) {
    final next = (color, opacity, surface ?? paperSurface);
    if (next == _paperPreview) return;
    _paperPreview = next;
    if (displayNeedsBackgroundInTiles) _touchDisplay();
  }

  bool clearPaperPreview() {
    if (_paperPreview == null) return false;
    _paperPreview = null;
    if (displayNeedsBackgroundInTiles) _touchDisplay();
    return true;
  }

  bool setBackground(int color, double opacity, {PaperSurface? surface}) {
    var next = surface ?? paperSurface;
    if (!opacity.isFinite || opacity < 0 || opacity > 1) return false;
    color = color.toUnsigned(32);
    if (color == _backgroundColor && opacity == _backgroundOpacity && next == _surface)
      return false;
    cancel();
    void swap() {
      final oldColor = _backgroundColor, oldOpacity = _backgroundOpacity;
      final oldSurface = _surface;
      _surface = next;
      next = oldSurface;
      _backgroundColor = color;
      _backgroundOpacity = opacity;
      color = oldColor;
      opacity = oldOpacity;
      for (final layer in _layers) {
        layer.tiles.keys.forEach(_touch);
      }
    }

    swap();
    _remember(1, swap);
    return true;
  }

  int _active = 0;
  int get activeLayer => _active;
  int get layerCount => _layers.length;
  int get allocatedTileCount =>
      _layers.fold(0, (n, layer) => n + layer.existingTiles.length);
  bool get activeLayerVisible => _layers[_active].shown;
  bool get activeLayerOnTop =>
      activeLayerVisible && !_layers.skip(_active + 1).any((l) => l.shown);
  Iterable<Uint32List> get tiles => _layers[_active].existingTiles.values;

  final _branches = <UndoBranch>[];
  int _branchCount = 0, _branchWeight = 0;
  _BranchPreview? _endingPreview;
  final _undo = <_Edit>[];
  final _redo = <_Edit>[];
  int _artworkRevision = 0;
  int get artworkRevision => _artworkRevision;
  bool retainLastStroke = false;
  _Gesture? _pendingStroke;
  List<_Gesture> _strokes = [];
  LastStrokeEdit? _previewOwner;
  double _lightRotation = 0;
  _TileState? _before;
  Map<int, Uint16List>? _glassDepth;
  List<Offset>? _bubbleOutline;
  Map<int, Uint8List>? _inkCoverage;
  Map<int, Uint32List>? _emission;
  _EvenPaint? _evenPaint;
  Uint32List? _filterSums;
  final _filteredPatches = <int>{};
  (DrawingTool, int, double)? _filterSettings;
  Uint32List? _smudgePickup;
  (int, int, double, double, double, double, double)? _smudgeFootprint;
  Float64List? _smudgeWeights;
  bool _smudgeWeightsReady = false;
  List<_EraseTarget>? _eraseTargets;
  _EraseTarget? _eraseTarget;
  _Layer get _paintingLayer => _eraseTarget?.layer ?? _layers[_active];
  Offset? _pushPoint;
  Uint32List? _pushBuffer;
  Offset? _last;
  int _contactId = 0;
  int get contactId => _contactId;
  Offset? _trailHead;
  Offset? get wetEndpoint => _trailHead ?? _last;
  // A single input segment can span thousands of mask impressions. Keep
  // its original interpolation endpoints and resume at the next interval.
  void Function(bool Function()? deadline)? _stampContinuation;
  // Session experiment only. Switch between contacts, never serialize a
  // scheduling preference into a document, recorded gesture or brush.
  InkMode _inkMode = const bool.fromEnvironment('TIPSTROKE_SLICE_DABS')
      ? InkMode.sliced : InkMode.baseline;
  InkMode get inkMode => _inkMode;
  set inkMode(InkMode value) {
    if (_before == null && !hasPendingStamps) _inkMode = value;
  }
  bool get sliceLargeStamps => inkMode != InkMode.baseline;
  set sliceLargeStamps(bool enabled) =>
      inkMode = enabled ? InkMode.sliced : InkMode.baseline;

  // A temporary path cannot predict clipping sources or underlying pigment.
  // Keep the neutral guide on restricted layers and for other tools.
  bool get canTraceInk {
    final layer = _layers[_active];
    return (inkMode == InkMode.preview || inkMode == InkMode.stamps || inkMode == InkMode.frame || inkMode == InkMode.viewport) && wetStroke &&
        tool == DrawingTool.pen && activeBrush?.usesStamps == true &&
        activeBrush?.dynamics != null && activeLayerOnTop &&
        !layer.locked && !layer.alphaLocked && layer.clipSourceId == null &&
        layer.strength == 1 && layer.blendMode == LayerBlendMode.normal &&
        layer.linkedColor == null && layer.photo == null && !_inside &&
        !aids.paintInside && !hasReferenceLayer && aids.mirrorCopies == 1;
  }
  double get contactDiameter => _strokeDiameter;

  // Only the editor scheduler can paint a pending-input overlay. A direct
  // caller supplying a slice deadline still expects the first rows now.
  bool _guideFrame = false;
  void withInputGuide(void Function() start) {
    final prior = _guideFrame;
    _guideFrame = true;
    try {
      start();
    } finally {
      _guideFrame = prior;
    }
  }

  // Scheduling only. Large stamps whose pigment can't be previewed should
  // give the neutral pointer guide the first frame, even in Standard. The
  // exact cursor, including Standard's whole-dab boundaries, stays unchanged.
  static const guideDiameter = tileSize * 2;
  bool get guideFirst => _strokeDiameter >= guideDiameter && wetStroke &&
      tool == DrawingTool.pen && activeBrush?.usesStamps == true &&
      activeBrush?.dynamics != null && !canTraceInk;
  int get guideSeed => _colorSeed;
  int get guideIndex => _stampIndex;
  double get guideSpacing => _slice != null || _pendingStamp ? 0 : _untilStamp;
  double get guidePressure => _pressure;

  // Optional document-space scheduling hint. Never clips committed ink.
  Rect? inkViewport;
  int _visibleContact = -1;
  bool get usedVisibleRows => _visibleContact == _contactId;
  _DabSlice? _slice;
  _InkFootprint? _inkFootprint;
  bool _maskFits = false;

  bool _pauseRow(_DabSlice cursor, int y, bool Function()? deadline) {
    if (deadline == null || y - cursor.row < cursor.rows) return false;
    cursor.row = y;
    if (!deadline()) return false;
    _slice = cursor;
    return true;
  }

  // Limit the interactive shortcut to draining a released contact with
  // another already lifted. Preserve the schedule for single strokes.
  bool _catchingUp = false;
  void catchUpInk(void Function() drain) {
    final previous = _catchingUp;
    _catchingUp = true;
    try {
      drain();
    } finally {
      _catchingUp = previous;
    }
  }

  bool get hasPendingStamps => _stampContinuation != null;

  void resumeStamps([bool Function()? deadline]) {
    final next = _stampContinuation;
    _stampContinuation = null;
    _trailHead = null;
    next?.call(deadline);
  }
  double _pressure = 1;
  double _tilt = 0;
  DrawingTool tool = DrawingTool.pencil;
  InkNib nib = InkNib.pressure;
  PixelTip? pixelTip;
  bool usePixelEraser = true;
  // Built-ins share dock settings. Studio tips keep their own identity and values.
  bool get _sharedPixel => pixelTip != null &&
      (tool == DrawingTool.pen || tool == DrawingTool.eraser && usePixelEraser);
  PixelTip? get activePixelTip =>
      _sharedPixel ? pixelTip : PixelTip.forBrush(activeBrush);
  double _pixelSize = 1, _pixelOpacity = 1;
  // Pixel tips share drawing settings. Preview the values that selecting
  // a tip would use, even while the eraser or another tool is active.
  ({double size, double opacity}) pixelPreviewSettings({bool erasing = false}) {
    if (erasing) {
      return (
        size: tips.sizes[_pixelEraserKey] ?? _pixelSize,
        opacity: tips.opacities[_pixelEraserKey] ?? _pixelOpacity,
      );
    }
    return (size: _pixelSize, opacity: pixelTip == null ? 1.0 : _pixelOpacity);
  }

  Offset? _pixelAnchor;
  void choosePixelTip(PixelTip tip) {
    if (pixelTip == null) _pixelOpacity = 1;
    pixelTip = tip;
    usePixelEraser = true;
    tool = DrawingTool.pen;
    size = _pixelSize;
  }

  LibraryBrush? libraryBrush, eraserBrush;
  LibraryBrush? get activeBrush => _sharedPixel
      ? null
      : tool == DrawingTool.pen
      ? libraryBrush
      : tool == DrawingTool.eraser
      ? eraserBrush
      : null;
  PhotoMaskCoverage? _photoMask;
  PhotoLayer? _imageErase;
  bool get erasingPhoto =>
      _imageErase != null ||
      (_eraseTargets?.any(
            (target) => target.photo != null && target.before.isNotEmpty,
          ) ??
          false);

  factory Sketch.forPhotoMask(
    PhotoMaskCoverage mask,
    LibraryBrush? tip, {
    required double diameter,
    required double opacity,
  }) {
    final painter = Sketch(width: 1, height: 1)
      ..tool = DrawingTool.eraser
      ..eraserBrush = tip
      ..size = diameter
      .._photoMask = mask;
    if (tip == null) painter.tipOpacity = opacity;
    return painter;
  }
  double strokeSpeed = 0;
  late _Contact _lastContact;
  LibraryBrush? _sweptTip;
  Offset _pathStart = Offset.zero,
      _pathSegment = Offset.zero,
      _pathEnd = Offset.zero;
  double _pathLength = 0, _pathTravel = 0;
  double _stampTravel = 0, _untilStamp = 0;
  _MaskPath? _maskPath;
  _GrainGrid? _grainGrid;
  _ShapeRows? _shapeRows;
  int _rowCacheContact = -1;
  bool get usedShapeRows => _rowCacheContact == _contactId;
  double? _shapeBearing;
  int _intervalIndex = 0;
  double _peakPressure = 0;

  double _nextInterval(double pressure) {
    final step = _stampSpacing;
    final factor = activeBrush?.dynamics?.interval(
      _colorSeed, _intervalIndex++, pressure, strokeSpeed,
    ) ?? 1.0;
    // The scratch surface uses fewer pixels. Intervals and dynamics must
    // still track the full distance travelled on the document.
    return math.max(math.min(1.0, _strokeDiameter * .25), step * factor) / _dabPixelSize;
  }
  final _reservoirs = <int, _PaintReservoir>{};
  final _wetPigment=<int,int>{};
  int _stampIndex = 0;
  double _dabBearing=0,_dabTravel=0;
  int _colorSequence = 0, _colorSeed = 0;
  bool _pendingStamp = false;
  ({double direction, double speed})? _pendingContact;
  bool get _spacedStroke =>
      activeBrush?.usesStamps == true ||
      (tool == DrawingTool.pen && activeBrush?.plume != null);
  double get _stampSpacing => math.max(
    math.min(1.0, _strokeDiameter * .25),
    _strokeDiameter * activeBrush!.spacing.clamp(.02, 2),
  );
  final aids = BrushAids();
  Size get documentSize => Size(width.toDouble(), height.toDouble());
  MagneticRuler? _magnet;
  bool _inside = false;

  List<Offset> brushAidCopies(Offset point) => [
    for (var index = 0; index < aids.mirrorCopies; index++)
      aids.copyPoint(point, index, documentSize),
  ];

  void beginPaintInside() {
    _inside = aids.paintInside;
    if (_inside) _strokeBase ??= _before;
  }

  int _inkOver(int old, int source, double coverage) =>
      blend(_inside ? old | 0xff000000 : old, source, coverage);

  double smudgeStrength = .45;
  int _ordinaryColor = 0xff292725;
  int get color => _layers[_active].linkedColor ?? _ordinaryColor;
  set color(int value) => _ordinaryColor = value;

  int? layerLinkedColor(int index) => _layers[index].linkedColor;

  bool addLinkedColorLayer(int value, {String name = '', String? pageColorId}) {
    if (layerCount >= maxLayers) return false;
    name = name.trim();
    if (name.isEmpty) {
      name = 'Linked color';
      for (var n = 2; _layers.any((layer) => layer.name == name); n++) {
        name = 'Linked color $n';
      }
    }
    return _insertLayer(_Layer(name: name)
      ..pageColorId = pageColorId
      ..linkedColor = 0xff000000 | (value & 0xffffff));
  }

  String? pageColorId(int index) => _layers[index].pageColorId;

  void resolvePageColors(Map<String, int> colors) {
    for (final layer in _layers) {
      final rgb = colors[layer.pageColorId];
      if (rgb != null && rgb != layer.linkedColor) {
        layer.linkedColor = rgb;
        _touchLayerAppearance(layer);
      }
    }
  }

  void changePageColor(String id, int old, int next, void Function(int) publish) {
    void swap() {
      publish(next);
      resolvePageColors({id: next});
      (old, next) = (next, old);
    }
    cancel();
    swap();
    _remember(1, swap);
  }

  bool changeLinkedColor(int index, int value) {
    if (!_validLayer(index)) return false;
    final layer = _layers[index];
    if (layer.locked || layer.linkedColor == null) return false;
    var next = 0xff000000 | (value & 0xffffff);
    if (layer.linkedColor == next) return false;
    cancel();
    void swap() {
      final old = layer.linkedColor!;
      layer.linkedColor = next;
      next = old;
      _touchLayerAppearance(layer);
    }
    swap();
    _remember(1, swap);
    return true;
  }
  // Path widths and opacity are shared editor preferences, independent of
  // any equipped raster preset. A layer switch must never retune that preset.
  bool get onPathLayer => _layers[_active].vectorSource != null;
  String get _pathTipKey =>
      tool == DrawingTool.eraser ? 'svg.eraser' : 'svg.pen';
  double _paintSize = 10;
  double get size => onPathLayer
      ? tips.sizes[_pathTipKey] ?? (tool == DrawingTool.eraser ? 34 : 10)
      : _paintSize;
  set size(double value) {
    if (onPathLayer) {
      tips.sizes[_pathTipKey] = value;
    } else {
      _paintSize = value;
    }
  }

  void restorePaintSize() => _paintSize = _preferredPaintSize;
  double _strokeDiameter = 10, _strokeScale = 1;

  void _resizeStroke(double diameter) {
    if (diameter == _strokeDiameter) return;
    final oldStep = _spacedStroke ? _stampSpacing : null;
    _maskPath?.resize(diameter);
    _strokeDiameter = diameter;
    if (oldStep != null) _untilStamp *= _stampSpacing / oldStep;
  }

  bool get supportsScreenSize =>
      tool == DrawingTool.pen ||
      tool == DrawingTool.pencil ||
      tool == DrawingTool.eraser;
  double diameterAtScale(double logicalPixelsPerDocumentPixel) {
    final diameter = supportsScreenSize && tips.useScreenSize
      ? size / logicalPixelsPerDocumentPixel.clamp(.0001, double.infinity)
      : size;
    return onPathLayer || activePixelTip == null ? diameter : diameter.roundToDouble().clamp(1, 32);
  }
  final cloneStamp = CloneStamp();
  TipAdjustments tips = TipAdjustments();
  static const _pixelEraserKey = 'eraser.pixel';
  bool colorPushTip = false;
  String get _tipKey => tool == DrawingTool.smudge && colorPushTip
      ? 'colorPush'
      : tool == DrawingTool.pen ? 'pen.${nib.name}' : tool.name;
  String get adjustmentId => onPathLayer ? _pathTipKey :
      '${tool.name}:${activeBrush?.id ?? activePixelTip?.id ?? _tipKey}';
  double get preferredSize => onPathLayer ? size : _preferredPaintSize;
  double get _preferredPaintSize => _sharedPixel
      ? (tool == DrawingTool.eraser ? tips.sizes[_pixelEraserKey] : null) ??
            _pixelSize
      : activeBrush?.size ??
            tips.sizes[_tipKey] ??
            switch (tool) {
              DrawingTool.pencil => 9,
              DrawingTool.eraser || DrawingTool.smudge => 34,
              DrawingTool.blur || DrawingTool.pixelate => 64,
              DrawingTool.cloneStamp => 32,
              _ => 10,
            };
  void changeTipSize(double value) {
    if (onPathLayer) {
      size = value;
      return;
    }
    if (activePixelTip != null) value = value.roundToDouble().clamp(1, 32);
    size = value;
    if (wetStroke) _resizeStroke(diameterAtScale(_strokeScale));
    if (_sharedPixel) {
      if (tool == DrawingTool.eraser) {
        tips.sizes[_pixelEraserKey] = size;
      } else {
        _pixelSize = size;
      }
      return;
    }
    if (activeBrush case final brush?) {
      brush.size = value;
    } else {
      tips.sizes[_tipKey] = value;
    }
  }

  double get tipOpacity => onPathLayer
      ? tips.opacities[_pathTipKey] ?? 1
      : _sharedPixel
      ? (tool == DrawingTool.eraser ? tips.opacities[_pixelEraserKey] : null) ??
            _pixelOpacity
      : activeBrush?.opacity ?? tips.opacities[_tipKey] ?? 1;
  set tipOpacity(double value) {
    if (onPathLayer) {
      tips.opacities[_pathTipKey] = value.clamp(0, 1);
      return;
    }
    if (_sharedPixel) {
      if (tool == DrawingTool.eraser) {
        tips.opacities[_pixelEraserKey] = value.clamp(0, 1);
      } else {
        _pixelOpacity = value.clamp(0, 1);
      }
      return;
    }
    if (activeBrush case final brush?) {
      brush.opacity = value;
    } else {
      tips.opacities[_tipKey] = value;
    }
  }

  // Partial opacity applies to a whole pen pass, independent of sample spacing.
  _TileState? _strokeBase;
  PixelSelection? _region, _lastRegion;
  _SelectionEdit? _selectionEdit;
  final _additionalLayers = <_Layer>{};
  PixelSelection? get region => _region;
  set region(PixelSelection? value) {
    if (value != null) _lastRegion = value;
    _region = value;
  }

  bool get canRestoreSelection => _lastRegion != null;
  void restoreSelection() => _region = _lastRegion;
  Rect? get selection => region?.bounds;
  set selection(Rect? rect) =>
      region = rect == null ? null : PixelSelection.rectangle(rect);
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  Object? get undoToken => _undo.lastOrNull?.token;
  Object? get redoToken => _redo.lastOrNull?.token;
  int get parkedPageBytes {
    // Leave photo and timeline projects disk-backed between visits. Their
    // decoders and source buffers have separate lifetimes from raster undo.
    if (frameCount > 1 || videoEdit != null || _layers.any((l)=>l.photo!=null)) return 1 << 30;
    final history = historyWeight;
    final tiles = _layers.fold<int>(0,(n,l)=>n+l.existingTiles.length);
    return 256*1024 + (tiles+history)*tilePixels*4;
  }
  int get undoCount => _undo.length;
  int _undoWeight = 0;
  int get undoTileWeight => _undoWeight;
  int get redoCount => _redo.length;

  static bool _validSize(int w, int h) =>
      w > 0 && h > 0 && w <= maxDimension && h <= maxDimension;

  void _setGeometry(int w, int h) {
    _strokes = [];
    _lastRegion = null;
    _additionalLayers.removeWhere((layer) => !_layers.contains(layer));
    _mediaCoverage = null;
    releaseOpacityPreviewCache();
    _width = w;
    _height = h;
    generation++;
    _artworkRevision++;
    revisions = List.filled(tileCount, 0);
    _firstTouchedColumn = Uint8List(rows)..fillRange(0, rows, columns);
    _pastTouchedColumn = Uint8List(rows);
    _contentRevisions = List.filled(tileCount, 0);
    for (final layer in _layers) {
      for (final key in layer.existingTiles.keys) {
        _touch(key);
      }
    }
  }

  void _touch(int key, {bool appearanceOnly = false, bool fillPreview = false}) {
    _previousSolidDab = null;
    _lastSpray = null;
    final x = key % _stride, y = key ~/ _stride;
    if (x < columns && y < rows) {
      final index = y * columns + x;
      if (revisions[index]++ == 0) {
        if (x < _firstTouchedColumn[y]) _firstTouchedColumn[y] = x;
        if (x >= _pastTouchedColumn[y]) _pastTouchedColumn[y] = x + 1;
      }
      if (fillPreview) return;
      _preparedFillRevision = null;
      if (!appearanceOnly) _contentRevisions[index]++;
    }
    if (!appearanceOnly) _lastOpacityBlend = null;
    if (!appearanceOnly && _opacityPrefix.isNotEmpty) {
      _opacityPrefix.remove(key);
    }
  }

  Uint32List? _framePreviewTile(_Layer layer, String frame, int key) {
    final tiles = layer.backgroundTiles ?? layer.cels[frame];
    return tiles is CelTiles ? tiles.previewTile(key) : tiles?[key];
  }

  // Raster masks form acyclic chains; source coverage ignores visibility, opacity
  // and blend as in the native document's clipping semantics.
  List<Uint32List>? _maskTiles(_Layer layer, int key, {bool preview = false, String? frame, bool original = false}) {
    var sourceId = layer.clipSourceId;
    final masks = <Uint32List>[];
    while (sourceId != null) {
      final index = _layers.indexWhere((l) => l.id == sourceId);
      if (index < 0) return null;
      final source = _layers[index];
      if (frame == null && !mediaDrawingActive && source.backgroundTiles == null) return null;
      final tile = original && index == _active && _strokeBase?.containsKey(key) == true
          ? _strokeBase![key]
          : frame == null
          ? _displayTile(source, key, preview)
          : _framePreviewTile(source, frame, key);
      if (tile == null) return null;
      masks.add(tile);
      sourceId = source.clipSourceId;
    }
    return masks;
  }

  int _composite(
    _Layer layer,
    int dest,
    int src,
    int offset,
    List<Uint32List>? masks, {
    double? opacityOverride,
    LayerBlendMode? modeOverride,
  }) {
    var opacity = opacityOverride ?? layer.strength;
    if (masks != null) {
      for (final mask in masks) {
        opacity *= (mask[offset] >>> 24) / 255;
      }
    }
    final mode = modeOverride ?? layer.blendMode;
    return mode == LayerBlendMode.normal
        ? blend(dest, src, opacity)
        : compositeLayerPixel(dest, src, opacity, mode);
  }

  bool _canPreviewErase(int i) {
    final layer = _layers[i];
    return isLayerSelected(i) && layer.shown && layer.strength > 0 &&
        !layer.locked && !layer.alphaLocked && !layer.reference &&
        (layer.photo == null || !hasReferenceLayer);
  }

  /// Frontmost artwork at one document pixel, including locked hits so
  /// the picker can explain why it didn't select a layer underneath.
  /// Paper, onion skins and media overlays are never layer targets.
  int? layerAt(Offset point) {
    if (!point.isFinite || point.dx < 0 || point.dy < 0 ||
        point.dx >= width || point.dy >= height) return null;
    return _layerSample(point.dx.floor(), point.dy.floor()).hit;
  }

  /// The picker lens needs original pixel boundaries even when the visible
  /// canvas uses a reduced tile level. Null is outside the paper.
  int? layerPickerPixel(int x, int y) {
    if (x < 0 || y < 0 || x >= width || y >= height) return null;
    return _layerSample(x, y).color;
  }

  ({int? hit, int color}) _layerSample(int x, int y) {
    final key = (y ~/ tileSize) * _stride + x ~/ tileSize;
    final offset = (y % tileSize) * tileSize + x % tileSize;
    var below = previewBase?.call(x, y) ?? backgroundAt(x, y);
    int? hit;
    for (var i = 0; i <= _layers.length; i++) {
      if (i > 0 && previewMediaAbove.isNotEmpty) {
        final media = previewMediaAbove[_layers[i - 1].id];
        if (media != null) {
          final pixel = media(x, y);
          if (pixel >>> 24 == 255) hit = null;
          below = blend(below, pixel, 1);
        }
      }
      if (i == _layers.length) break;
      final layer = _layers[i];
      final preview = identical(layer, _layerPreview?.layer) ? _layerPreview : null;
      final opacity = preview?.opacity ?? _displayOpacity(layer);
      if ((!mediaDrawingActive && layer.backgroundTiles == null) ||
          !_displayVisible(layer) || opacity <= 0 ||
          layer.activePhoto?.coverageOnly == true) continue;
      final src = layer.paintPixel(_displayTile(layer, key, true)?[offset] ?? 0);
      if (src >>> 24 == 0) continue;
      final masks = layer.clipSourceId == null
          ? null : _maskTiles(layer, key, preview: true);
      if (layer.clipSourceId != null && masks == null) continue;
      final mode = preview?.mode ?? layer.blendMode;
      int over(int dest) => _composite(layer, dest, src, offset, masks,
          opacityOverride: opacity, modeOverride: mode);
      final result = over(below);
      // Normal paint owns its coverage even on an identical colour.
      // A neutral blend (e.g. white Multiply) leaves the hit below.
      if (result != below || (mode == LayerBlendMode.normal && over(0) >>> 24 != 0)) {
        hit = i;
      }
      below = result;
    }
    return (hit: hit, color: below);
  }

  int compositePixel(
    int x,
    int y, {
    bool includeBackground = true,
    bool originalImageColors = false,
    int? baseColor,
    double previewErase = 0,
    int? previewActivePixel,
    bool originalMasks = false,
    (int, double, LayerBlendMode)? appearance,
    int Function(int layer, int pixel)? previewColor,
    bool? selectedLayers,
    bool photosOnlySelection = false,
    int firstLayer = 0,
    int? endLayer,
  }) {
    if (x < 0 || x >= width || y < 0 || y >= height) return 0;
    final key = (y ~/ tileSize) * _stride + x ~/ tileSize;
    final offset = (y % tileSize) * tileSize + x % tileSize;
    var result =
        baseColor ??
        (includeBackground
            ? (previewBase?.call(x, y) ?? backgroundAt(x, y))
            : 0);
    if (previewErase > 0) {
      if (_region != null && !_region!.contains(x, y)) previewErase = 0;
      final reference = _layers.where((layer) => layer.reference).firstOrNull;
      if (reference != null) {
        final alpha = (reference.existingTiles[key]?[offset] ?? 0) >>> 24;
        previewErase *= alpha / 255;
      }
    }
    final end = endLayer ?? _layers.length;
    final mediaAbove = includeBackground && baseColor == null ? previewMediaAbove : null;
    for (var i = firstLayer; i <= end; i++) {
      if (i > firstLayer && mediaAbove != null && mediaAbove.isNotEmpty) {
        final sample = mediaAbove[_layers[i - 1].id];
        if (sample != null) result = blend(result, sample(x, y), 1);
      }
      if (i == end) break;
      final layer = _layers[i];
      final photo = layer.activePhoto;
      if (selectedLayers != null &&
          (isLayerSelected(i) && (!photosOnlySelection || photo != null)) != selectedLayers) continue;
      var opacity = appearance?.$1 == i ? appearance!.$2 : originalImageColors && photo != null
          ? 1.0
          : layer.strength;
      if ((!mediaDrawingActive && layer.backgroundTiles == null) ||
          !layer.shown ||
          opacity <= 0 ||
          photo?.coverageOnly == true)
        continue;
      if (previewErase > 0 && _canPreviewErase(i)) {
        opacity *= 1 - previewErase;
        if (opacity == 0) continue;
      }
      var src = previewActivePixel != null && i == _active
          ? previewActivePixel
          : layer.paintPixel(layer.existingTiles[key]?[offset] ?? 0);
      if (previewColor != null) src = previewColor(i, src);
      if (src == 0) continue;
      final masks = layer.clipSourceId == null ? null : _maskTiles(layer, key, original: originalMasks);
      if (layer.clipSourceId != null && masks == null) continue;
      // A clipped layer also loses coverage when its source is erased.
      if (previewErase > 0 && masks != null) {
        var source = layer.clipSourceId;
        while (source != null) {
          final index = _layers.indexWhere((candidate) => candidate.id == source);
          if (index < 0) break;
          if (_canPreviewErase(index)) opacity *= 1 - previewErase;
          source = _layers[index].clipSourceId;
        }
      }
      result = _composite(
        layer,
        result,
        src,
        offset,
        masks,
        opacityOverride: opacity,
        modeOverride: appearance?.$1 == i ? appearance!.$3 : null,
      );
    }
    return result;
  }

  // Ordinary source-over paint above a moving photo can be composited
  // once and drawn above the retained picture for the entire gesture.
  // Bound the extra texture memory. Complex stacks use normal tile rendering.
  Set<int>? photoForegroundKeys(int index) {
    if (_hasOnionNeighbors || _videoEdit != null || previewMediaAbove.isNotEmpty) return null;
    final keys = <int>{};
    for (final layer in _layers.skip(index + 1)) {
      if (!layer.shown) continue;
      if (layer.blendMode != LayerBlendMode.normal || layer.clipSourceId != null) return null;
      for (final key in layer.existingTiles.keys) {
        keys.add(key ~/ _stride * columns + key % _stride);
        if (keys.length > 512) return null;
      }
    }
    return keys;
  }

  Uint32List? photoForegroundTile(int tile, int index) =>
      _compositeTile(tile, fromLayer: index + 1);

  int? _motionEnd;
  _Layer? _motionLayer;
  Map<int, Uint32List>? _motionTiles;

  Uint32List? _displayTile(_Layer layer, int key, bool preview) {
    final fill = _fillPreview;
    if (preview && fill != null && identical(layer, fill.layer) && layer.frameId == fill.frame) {
      return fill._previewTile(key) ?? layer.existingTiles[key];
    }
    if (preview && identical(layer, _motionLayer)) return _motionTiles![key];
    final take = guides.gesture;
    if (preview && take != null && take.subject == null &&
        layer == take.layer && layer.frameId == take.frame) {
      return take._inkTile(key);
    }
    final subject = guides.subject;
    if (preview && subject != null && subject._image != null &&
        layer == subject.layer && layer.frameId == subject.frame &&
        subject.pixels.remaining.containsKey(key)) {
      return subject.pixels.remaining[key];
    }
    return layer.existingTiles[key];
  }

  bool clearPhotoPreview(String layerId) {
    final layer = _motionLayer;
    if (layer == null || layer.id != layerId) return false;
    _motionTiles?.keys.forEach(_touch);
    layer.tiles.keys.forEach(_touch);
    if (_motionEnd != null) {
      _motionEnd = null;
      _touchDisplay();
    }
    _motionTiles = null;
    _motionLayer = null;
    return true;
  }

  /// Only the on-screen compositor opts into this draft. Saves, exports and
  /// history continue to read the original cel until the recording is applied.
  void previewPhotoTiles(int layerIndex, Map<int, Uint32List>? tiles, {bool separateForeground = false}) {
    final layer = _layers[layerIndex];
    if (tiles == null) {
      clearPhotoPreview(layer.id);
      return;
    }
    if (_motionLayer != null && !identical(layer, _motionLayer)) {
      _motionLayer!.tiles.keys.forEach(_touch);
    }
    (_motionTiles ?? layer.tiles).keys.forEach(_touch);
    final end = separateForeground ? layerIndex : null;
    if (_motionEnd != end) {
      _motionEnd = end;
      _touchDisplay();
    }
    _motionLayer = layer;
    _motionTiles = {
      for (final e in tiles.entries)
        (e.key ~/ columns) * _stride + e.key % columns: e.value,
    };
    _motionTiles!.keys.forEach(_touch);
  }

  final _scaledAlpha = Uint32List(256);
  double _scaledOpacity = -1;

  Uint32List _alphaAtOpacity(double opacity) {
    if (_scaledOpacity != opacity) {
      for (var a = 1; a < 256; a++) {
        // Preserve the compositor's rounding for all source alpha values.
        _scaledAlpha[a] = ((a / 255 * opacity * 255).round() << 24);
      }
      _scaledOpacity = opacity;
    }
    return _scaledAlpha;
  }

  Uint32List? compositeTile(
    int index, {
    bool includeBackground = false,
    bool showOnions = false,
    bool showPhotoPreview = false,
    bool showAppearancePreview = false,
  }) => _compositeTile(
    index,
    includeBackground: includeBackground,
    showOnions: showOnions,
    showPhotoPreview: showPhotoPreview,
    showAppearancePreview: showAppearancePreview,
  );

  Uint32List? _compositeTile(
    int index, {
    bool includeBackground = false,
    bool showOnions = false,
    bool showPhotoPreview = false,
    bool showAppearancePreview = false,
    int? beforeLayer,
    int fromLayer = 0,
    (int, double)? opacityOverride,
  }) {
    final key = (index ~/ columns) * _stride + index % columns;
    Uint32List? result;
    bool owned = false, hasPainted = false;
    final paper = includeBackground
        ? (showAppearancePreview ? displayBackground : effectiveBackground)
        : 0;
    final paintOrder = showAppearancePreview ? (_dropPreviewOrder ?? _layers) : _layers;
    final layerPreview = showAppearancePreview ? _layerPreview : null;
    final media = includeBackground ? previewBase : null;
    final opacityLayer =
        layerPreview != null && _dropPreviewOrder == null &&
            !includeBackground &&
            _canCacheOpacity &&
            identical(_opacityPrefixLayer, layerPreview.layer) &&
            layerPreview.mode == layerPreview.layer.blendMode
        ? _layers.indexOf(layerPreview.layer)
        : -1;
    void fillBackdrop(Uint32List tile) {
      final surface = showAppearancePreview ? displaySurface : paperSurface;
      if (media == null && (paper >>> 24 == 0 || surface == PaperSurface.solid)) {
        if (paper != 0) tile.fillRange(0, tilePixels, paper);
        return;
      }
      final ox = (key % _stride) * tileSize, oy = (key ~/ _stride) * tileSize;
      for (int y = 0; y < tileSize; y++)
        for (int x = 0; x < tileSize; x++)
          tile[y * tileSize + x] = media?.call(ox + x, oy + y) ?? surface.pixel(paper, ox + x, oy + y);
    }

    var start = fromLayer;
    if (opacityLayer > 0 && _opacityPrefix.containsKey(key)) {
      start = opacityLayer;
      result = _opacityPrefix[key];
      hasPainted = result != null;
    }

    final end = beforeLayer ?? (showPhotoPreview ? _motionEnd : null) ?? _layers.length;
    final layeredMedia = includeBackground && previewMediaAbove.isNotEmpty;
    for (var index = start; index <= end; index++) {
      if (layeredMedia && index > 0) {
        final sample = previewMediaAbove[paintOrder[index - 1].id];
        if (sample != null) {
          if (!owned) {
            if (result == null) {
              result = Uint32List(tilePixels);
              fillBackdrop(result!);
            } else {
              result = Uint32List.fromList(result!);
            }
            owned = true;
          }
          final ox = (key % _stride) * tileSize, oy = (key ~/ _stride) * tileSize;
          final out = result!;
          for (int y = 0; y < tileSize; y++) {
            for (int x = 0; x < tileSize; x++) {
              final offset = y * tileSize + x;
              out[offset] = blend(out[offset], sample(ox + x, oy + y), 1);
            }
          }
          hasPainted = true;
        }
      }
      if (index == end) break;
      if (start == 0 &&
          index == opacityLayer &&
          index > 0 &&
          result != null &&
          _displayTile(_layers[index], key, showPhotoPreview) != null &&
          _opacityPrefix.length < _opacityCacheTileLimit) {
        // The lower layers have the same colors throughout this drag. Retain
        // their exact pixels, then copy before compositing the remaining layers.
        _opacityPrefix[key] = result!;
        owned = false;
      }
      final layer = paintOrder[index];
      final preview = identical(layer, layerPreview?.layer)
          ? layerPreview
          : null;
      final opacity = index == opacityOverride?.$1
          ? opacityOverride!.$2
          : preview?.opacity ?? (showAppearancePreview ? _displayOpacity(layer) : layer.strength);
      final mode = preview?.mode ?? layer.blendMode;
      if ((!mediaDrawingActive && layer.backgroundTiles == null) ||
          !(showAppearancePreview ? _displayVisible(layer) : layer.shown) ||
          opacity <= 0 ||
          layer.activePhoto?.coverageOnly == true)
        continue;
      if (showOnions &&
          _hasOnionNeighbors &&
          layer.backgroundTiles == null) {
        void ghost(int frame, int distance, int tint) {
          final id = frameId(frame);
          final src = _framePreviewTile(layer, id, key);
          if (src == null) return;
          final masks = layer.clipSourceId == null ? null : _maskTiles(layer, key, frame: id);
          if (layer.clipSourceId != null && masks == null) return;
          if (!owned) {
            result = result == null
                ? Uint32List(tilePixels)
                : Uint32List.fromList(result!);
            if (!hasPainted) fillBackdrop(result!);
            owned = true;
          }
          final out = result!, strength = _onionOpacity * opacity / distance;
          for (var i = 0; i < tilePixels; i++) {
            final a = src[i] >>> 24;
            if (a == 0) continue;
            out[i] = _composite(layer, out[i], (a << 24) | tint, i, masks,
                opacityOverride: strength, modeOverride: LayerBlendMode.normal);
          }
          hasPainted = true;
        }

        for (var d = math.min(_onionBefore, _selectedFrame); d >= 1; d--) {
          ghost(_selectedFrame - d, d, 0xef626c);
        }
        for (
          var d = math.min(_onionAfter, frameCount - 1 - _selectedFrame);
          d >= 1;
          d--
        ) {
          ghost(_selectedFrame + d, d, 0x4e95ef);
        }
      }
      final tile = _displayTile(layer, key, showPhotoPreview);
      if (tile == null) continue;
      final masks = layer.clipSourceId == null
          ? null
          : _maskTiles(layer, key, preview: showPhotoPreview);
      if (layer.clipSourceId != null && masks == null) continue;
      hasPainted = true;
      if (result == null &&
          media == null &&
          paper >>> 24 == 0 &&
          masks == null) {
        if (opacity == 1) {
          result = layer.paintTile(tile);
          continue;
        }
        if (mode == LayerBlendMode.normal) {
          final output = Uint32List(tilePixels);
          final alphaAtOpacity = _alphaAtOpacity(opacity);
          for (var i = 0; i < tilePixels; i++) {
            final src = tile[i], alpha = src >>> 24;
            if (alpha != 0) output[i] = alphaAtOpacity[alpha] | ((layer.linkedColor ?? src) & 0x00ffffff);
          }
          result = output;
          owned = true;
          continue;
        }
      }
      final reusableBackdrop = !owned &&
              index == opacityLayer &&
              layer.linkedColor == null &&
              index == end - 1 &&
              masks == null &&
              mode == LayerBlendMode.normal
          ? result
          : null;
      final cachedBlend = _lastOpacityBlend;
      if (reusableBackdrop != null &&
          cachedBlend != null &&
          identical(cachedBlend.below, reusableBackdrop) &&
          identical(cachedBlend.above, tile)) {
        return cachedBlend.pixels;
      }
      if (!owned) {
        if (result == null) {
          result = Uint32List(tilePixels);
          fillBackdrop(result!);
        } else {
          result = Uint32List.fromList(result!);
        }
        owned = true;
      }
      final output = result!;
      if (masks == null && mode == LayerBlendMode.normal) {
        // Flat brush and fill spans often repeat the same source and backdrop.
        bool repeatsAt(int i) =>
            tile[i] != 0 && tile[i] == tile[i + 1] && output[i] == output[i + 1];
        final hasSpans = repeatsAt(0) || repeatsAt(tilePixels ~/ 3) ||
            repeatsAt(2 * tilePixels ~/ 3);
        Uint32List? scaledAlpha;
        for (var i = 0; i < tilePixels; i++) {
          final raw = tile[i];
          if (raw == 0) continue;
          final src = layer.paintPixel(raw);
          final dst = output[i], alpha = src >>> 24;
          if (alpha == 255 && opacity == 1) {
            output[i] = src;
          } else if (dst >>> 24 == 0 && alpha != 0) {
            // Overlapping tiles can still have clear paper between strokes.
            scaledAlpha ??= _alphaAtOpacity(opacity);
            output[i] = scaledAlpha[alpha] | (src & 0x00ffffff);
          } else if (dst >>> 24 == 255) {
            // An opaque backdrop keeps output alpha at one. Use the same
            // floating-point channel operations as blend, without normalizing.
            final weight = alpha / 255 * opacity, keep = 1 - weight;
            final red =
                (((src >>> 16) & 255) * weight + ((dst >>> 16) & 255) * keep)
                    .round();
            final green =
                (((src >>> 8) & 255) * weight + ((dst >>> 8) & 255) * keep)
                    .round();
            final blue = ((src & 255) * weight + (dst & 255) * keep).round();
            output[i] = 0xff000000 | red << 16 | green << 8 | blue;
          } else {
            // Layer opacity is already bounded. Keep the general blend's
            // handling of invisible source RGB when coverage is exactly one.
            output[i] = alpha == 0
                ? blend(dst, src, opacity)
                : _sourceOver(dst, src, alpha / 255 * opacity);
          }
          if (hasSpans) {
            final value = output[i];
            while (i + 1 < tilePixels && tile[i + 1] == raw && output[i + 1] == dst) {
              output[++i] = value;
            }
          }
        }
        if (reusableBackdrop != null) {
          _lastOpacityBlend = (below: reusableBackdrop, above: tile, pixels: output);
        }
        continue;
      }
      for (var i = 0; i < tilePixels; i++) {
        final src = layer.paintPixel(tile[i]);
        if (src != 0) {
          output[i] = _composite(
            layer,
            output[i],
            src,
            i,
            masks,
            opacityOverride: opacity,
            modeOverride: mode,
          );
        }
      }
    }
    return result;
  }

  int read(int x, int y) => _readLayer(_paintingLayer, x, y);

  int layerPixel(int i, int x, int y) => _readLayer(_layers[i], x, y);

  int _readLayer(_Layer layer, int x, int y) {
    if ((!mediaDrawingActive && layer.backgroundTiles == null) ||
        x < 0 ||
        x >= width ||
        y < 0 ||
        y >= height)
      return 0;
    final tile = layer.existingTiles[(y ~/ tileSize) * _stride + x ~/ tileSize];
    return layer.paintPixel(tile?[(y % tileSize) * tileSize + x % tileSize] ?? 0);
  }

  _Layer? _strokeReference;
  _TileState? _referenceTransaction;
  void _write(int x, int y, int value, {bool strokeCoverage = true}) {
    final key = (y ~/ tileSize) * _stride + x ~/ tileSize;
    final offset = (y % tileSize) * tileSize + x % tileSize;
    final layer = _paintingLayer;
    var tile = layer.tiles[key];
    if (layer.locked) return;
    if (!identical(_referenceTransaction, _before)) {
      _referenceTransaction = _before;
      _strokeReference = _layers.where((l) => l.reference).firstOrNull;
    }
    final reference = _strokeReference;
    if (strokeCoverage && _inside) {
      final old = tile?[offset] ?? 0;
      final alpha = _beforePixel(x, y, old) >>> 24;
      if (alpha == 0) return;
      if (tool != DrawingTool.eraser)
        value = (alpha << 24) | (value & 0xffffff);
    } else if (strokeCoverage && reference != null && reference != layer &&
        _evenPaint?.reference == null) {
      final cover = (reference.tiles[key]?[offset] ?? 0) >>> 24;
      if (cover == 0) return;
      if (cover != 255) {
        final old = tile?[offset] ?? 0;
        final prior = _pixelAnchor == null && tool != DrawingTool.cloneStamp ? old : _beforePixel(x, y, old);
        final a = (prior >>> 24) * (255 - cover), b = (value >>> 24) * cover;
        final total = a + b;
        int channel(int shift) => total == 0
            ? 0
            : ((((prior >>> shift) & 255) * a +
                      ((value >>> shift) & 255) * b +
                      total ~/ 2) ~/
                  total);
        value =
            (((total + 127) ~/ 255) << 24) |
            (channel(16) << 16) |
            (channel(8) << 8) |
            channel(0);
      }
    }
    if (layer.alphaLocked || (strokeCoverage && layer.reference)) {
      final old = tile?[offset] ?? 0;
      if (tool == DrawingTool.eraser) return;
      value = _preserveAlpha(old, value);
    }
    if ((tile?[offset] ?? 0) == value) return;
    tile = _writableStrokeTile(layer.tiles, key, tile);
    tile[offset] = value;
    _touch(key);
  }

  static int _preserveAlpha(int original, int replacement) {
    if (original == 0 || replacement >>> 24 == 0) return original;
    return (original & 0xff000000) | (replacement & 0xffffff);
  }

  Uint32List _writableStrokeTile(
    Map<int, Uint32List> tiles,
    int key,
    Uint32List? tile,
  ) {
    final before = _before!;
    if (!before.containsKey(key)) {
      // A progressive animation frame can start a new undo transaction midstroke.
      if (_strokeBase != null && !identical(before, _strokeBase)) {
        _strokeBase!.putIfAbsent(key, () => tile);
      }
      before[key] = tile;
      return tiles[key] = tile == null
          ? Uint32List(tilePixels)
          : _EvenPaint.copyTile(tile);
    }
    return tile ?? (tiles[key] = Uint32List(tilePixels));
  }

  static int blend(int dst, int src, double coverage) {
    if (coverage == 1 && (dst == 0 || (src >>> 24) == 255)) return src;
    return _sourceOver(dst, src, (src >>> 24) / 255 * _unit(coverage));
  }

  // Match double.clamp(0.0, 1.0), including -0 and NaN, without
  // num.compareTo in each stamp's blend, texture and subpixel rim.
  @pragma('vm:prefer-inline')
  static double _unit(double v) => v <= 0 ? 0.0 : v < 1 ? v : 1.0;

  static int _sourceOver(int dst, int src, double sa) {
    if (sa <= 0) return dst;
    final da = (dst >>> 24) / 255 * (1 - sa);
    final a = sa + da;
    if (da == 0 || ((src ^ dst) & 0x00ffffff) == 0) {
      return ((a * 255).round() << 24) | (src & 0x00ffffff);
    }
    if (a == 1) {
      return 0xff000000 |
          (((src >> 16 & 255) * sa + (dst >> 16 & 255) * da).round() << 16) |
          (((src >> 8 & 255) * sa + (dst >> 8 & 255) * da).round() << 8) |
          ((src & 255) * sa + (dst & 255) * da).round();
    }
    return ((a * 255).round() << 24) |
        (_overChannel(src >> 16, dst >> 16, sa, da, a) << 16) |
        (_overChannel(src >> 8, dst >> 8, sa, da, a) << 8) |
        _overChannel(src, dst, sa, da, a);
  }

  @pragma('vm:prefer-inline')
  static int _overChannel(int src, int dst, double sa, double da, double a) =>
      (((src & 255) * sa + (dst & 255) * da) / a).round();

  DeskStroke? _desk;

  void start(
    Offset point,
    double pressure,
    double tilt,
    double direction, {
    double canvasScale = 1,
    DeskStroke? desk,
    int? colorSeed,
    bool Function()? deadline,
  }) {
    cancel();
    _contactId++;
    if (tool == DrawingTool.cloneStamp && cloneStamp.picking) {
      if ((Offset.zero & documentSize).contains(point)) cloneStamp._pick(point);
      return;
    }
    _strokeScale = canvasScale;
    _strokeDiameter = diameterAtScale(canvasScale);
    final layer = _layers[_active];
    final multiple = tool == DrawingTool.eraser && selectedLayerCount > 1;
    if (multiple) {
      if (!_beginMultiErase()) return;
    } else if (!activeLayerVisible || layer.locked) {
      return;
    } else if (layer.photo != null) {
      final photo = photoAtFrame(_active, _selectedFrame);
      if (photo == null || !_hasActiveCel) return;
      if (tool.retouches) {
        if (photo.coverageOnly || layer.strength <= 0) return;
      } else {
        if (tool != DrawingTool.eraser || layer.alphaLocked || hasReferenceLayer) return;
        _imageErase = photo;
        _photoMask = PhotoMaskCoverage(width, height);
      }
    } else if (!_ensureWritableVideoCel()) {
      return;
    }
    if (tool == DrawingTool.pen || tool == DrawingTool.pencil) _desk = desk;
    _reservoirs.clear();
    _wetPigment.clear();
    _pathStart = _pathSegment = _pathEnd = point;
    _pathLength = _pathTravel = 0;
    _previousSolidDab = null;
    _lastSpray = null;
    _colorSeed = colorSeed ?? _colorSequence++;
    if (retainLastStroke && _canCaptureStroke) {
      _pendingStroke = _Gesture(this, layer);
    }
    _captureInput(point, pressure, tilt, direction, first: true);
    _before = {};
    final brush = activeBrush;
    // The native airbrush and graphite lay down translucent coverage once
    // along a stroke. Repeated overlapping samples retain the paper grain.
    final singleCoverage = tool == DrawingTool.pen
        ? brush?.singleCoveragePaint == true
        : brush?.singleCoverageTip == true;
    _evenPaint = tool == DrawingTool.pen && brush?.evenPaint == true
        ? _EvenPaint(
            _layers.where((l) => l.reference && l != layer).firstOrNull,
            layer.alphaLocked || layer.reference,
          )
        : null;
    _emission = tool == DrawingTool.pen && brush?.emitsLinearLight == true &&
            layer.linkedColor == null
        ? {}
        : null;
    _inkCoverage = tool == DrawingTool.pen && singleCoverage ? {} : null;
    _sweptTip =
        singleCoverage && brush?.sweepsRoundTip == true && labSoftDab == null
        ? brush
        : null;
    _strokeBase = brush?.dynamics?.wetPaint == true || _emission != null || tipOpacity < 1 || singleCoverage || brush?.stampGrain != null || (brush?.dynamics?.value('dilution') ?? 0)>0
        ? _before
        : null;
    if (tool.filtersPixels || tool == DrawingTool.cloneStamp) _strokeBase = _before;
    if (tool == DrawingTool.cloneStamp) cloneStamp._begin(point);
    if (!tool.retouches && _imageErase == null) {
      beginPaintInside();
      if (aids.hasRuler) {
        _magnet = MagneticRuler(
          aids,
          documentSize,
          point,
          4 / canvasScale.clamp(.0001, double.infinity),
        );
      }
    }
    _last = point;
    _pressure = pressure;
    _tilt = tilt;
    if (activePixelTip != null) {
      _pixelAnchor = point;
      _strokeBase = _before;
      _pixelSegment(point, point);
      return;
    }
    if (tool == DrawingTool.pen && brush?.glassStroke == true) {
      if (brush!.style == TipStyle.bubble) {
        _bubbleOutline = [point];
      } else {
        _bubbleSegment(brush, point, point, pressure, pressure);
      }
      return;
    }
    // A path-relative pattern needs the first bearing before it can orient
    // the initial contact. A stationary tap is resolved at pen-up instead.
    final waitForBearing =
        brush?.texturePosition == TexturePosition.path &&
        brush?.stampGrain != null;
    if (_spacedStroke) {
      if(brush?.independentMask==true&&brush?.secondary!=null){
        // A small unmirrored document cannot evict any journal block.
        final fits = _maskFits || (_dabPixelSize == 1 &&
            _dabDocumentOrigin == Offset.zero && aids.mirrorCopies == 1 &&
            ((width + 63) ~/ 64) * ((height + 63) ~/ 64) <= _MaskPath.blockLimit);
        final store = layer.existingTiles;
        _maskPath = _MaskPath(
          brush!, _strokeDiameter, _dabPixelSize, _colorSeed, fits,
          store is _LeasedInk ? store.masks : null,
        );
      }
      _stampTravel = 0;
      _stampIndex = 0;
      _intervalIndex = 0;
      _shapeBearing = null;
      _peakPressure = 0;
      _untilStamp = _nextInterval(pressure);
      _pendingStamp =
          waitForBearing ||
          (brush?.dynamics?.pathRotation != null && brush?.dynamics?.followDirection == true) ||
          _maskPath?.tip.dynamics?.followDirection==true ||
          tool == DrawingTool.pen && brush?.style == TipStyle.fur;
      if (!_pendingStamp) _firstStamp(point, 0, deadline);
    } else if (waitForBearing) {
      _pendingContact = (direction: direction, speed: strokeSpeed);
    } else if (_sweptTip case final tip?) {
      _connectTip(tip, point, point, pressure, tilt, first: true);
    } else if (tool != DrawingTool.smudge) {
      _dab(point, point, pressure, tilt, direction);
      if (tool == DrawingTool.cloneStamp) cloneStamp.refresh();
    }
  }

  // Attach a worker-rendered move to the open gesture without rasterizing
  // it twice. Keep the same input acceptance threshold as extend().
  void recordRenderedPoint(RevealPoint sample) {
    strokeSpeed = sample.speed;
    if ((sample.point - _last!).distance * _dabPixelSize < .05) return;
    _captureInput(sample.point, sample.pressure, sample.tilt, sample.direction);
    _last = sample.point;
  }

  void extend(Offset point, double pressure, double tilt, double direction, {
    bool Function()? deadline,
  }) {
    if (hasPendingStamps) resumeStamps();
    if (cloneStamp._candidate != null) {
      if ((Offset.zero & documentSize).contains(point)) cloneStamp._pick(point);
      return;
    }
    final previous = _last;
    if (previous == null || _before == null) return;
    point = _magnet?.project(point) ?? point;
    if (activePixelTip case final tip?) {
      if (point == previous || !point.isFinite) return;
      _captureInput(point, pressure, tilt, direction);
      final line = tip == PixelTip.line;
      _pixelSegment(line ? _pixelAnchor! : previous, point, replace: line);
      _last = point;
      _pressure = pressure;
      _tilt = tilt;
      return;
    }
    final delta = point - previous;
    final distance = delta.distance;
    if (distance * _dabPixelSize < .05) return;
    _pathSegment = previous;
    _pathEnd = point;
    _pathTravel += _pathLength;
    _pathLength = distance;
    _captureInput(point, pressure, tilt, direction);
    final brush = activeBrush;
    if (tool == DrawingTool.pen && brush?.glassStroke == true) {
      _bubbleOutline?.add(point);
      _bubbleSegment(brush!, previous, point, _pressure, pressure);
      _last = point;
      _pressure = pressure;
      _tilt = tilt;
      return;
    }
    // Smudge samples its pickup in whole document pixels. Retain the previous
    // pickup point across fine input so a slow stroke eventually moves pigment.
    final maxSteps = tool == DrawingTool.smudge
        ? math.max(delta.dx.abs(), delta.dy.abs()).floor().clamp(0, 2048)
        : 2048;
    if (maxSteps == 0) return;
    if (_pendingContact != null) _paintInitialContact(previous);
    if (_sweptTip case final tip?) {
      _connectTip(tip, previous, point, pressure, tilt);
      _last = point;
      _pressure = pressure;
      _tilt = tilt;
      return;
    }
    if (_spacedStroke) {
      _stampSegment(previous, point, delta, distance, pressure, tilt, _untilStamp, deadline);
      return;
    }
    var spacing = math.max(
      .65,
      brush?.continuousSpacing(_strokeDiameter, math.min(pressure, _pressure),
          speed: tool == DrawingTool.pen ? strokeSpeed : 0) ??
          _strokeDiameter * (tool.filtersPixels ? .25 : tool == DrawingTool.smudge ? .16 : .11),
    );
    if (brush != null && brush.pencil && tool == DrawingTool.pen) {
      // The short axis limits spacing at any bearing. Use the narrower
      // endpoint so lifting the barrel back to the point never skips ink.
      final shade = brush.shadeAt(math.min(tilt, _tilt));
      final side = shade * brush.shadeSize;
      if (side > 0) {
        final width = brush.widthAt(math.min(pressure, _pressure));
        final release = math.sqrt(shade) * .95 * brush.shadeSize.clamp(0.0, 1.0);
        final contact = _strokeDiameter * .18 * brush.pointSize *
            (width + (1 - width) * release) * (1 + 5.5 * side) *
            brush.widthAtSpeed(strokeSpeed, _strokeDiameter);
        spacing = math.max(spacing, contact * .18);
      }
    }
    final steps = (distance / spacing).ceil().clamp(1, maxSteps);
    var source = previous;
    for (var i = 1; i <= steps; i++) {
      final t = i / steps;
      final next = Offset.lerp(previous, point, t)!;
      _dab(
        next,
        source,
        lerpDouble(_pressure, pressure, t)!,
        lerpDouble(_tilt, tilt, t)!,
        direction,
      );
      source = next;
    }
    _last = point;
    _pressure = pressure;
    _tilt = tilt;
  }

  void _firstStamp(Offset point, double bearing, bool Function()? deadline,
      {bool initial = true}) {
    // Preserve the exact input, RNG and pigment state until the first frame
    // is submitted. Synchronous drains and resumptions cannot defer again.
    if (initial && deadline != null &&
        (inkMode == InkMode.frame || inkMode == InkMode.viewport ||
            (_guideFrame && guideFirst))) {
      final speed = strokeSpeed;
      _stampContinuation = (limit) {
        strokeSpeed = speed;
        _firstStamp(point, bearing, limit, initial: false);
      };
      return;
    }
    _emitStamp(point, _pressure, _tilt, bearing, 0, deadline: deadline);
    if (_slice != null) {
      final speed = strokeSpeed;
      _stampContinuation = (limit) {
        strokeSpeed = speed;
        _firstStamp(point, bearing, limit, initial: false);
      };
    }
  }

  bool get awaitingBearing => _pendingStamp && !hasPendingStamps;
  void stampTap(bool Function() deadline) {
    if (!awaitingBearing || _last == null || _before == null) return;
    _pendingStamp = false;
    _firstStamp(_last!, activeBrush?.style == TipStyle.fur ? -math.pi / 2 : 0, deadline);
  }

  void _stampSegment(Offset previous, Offset point, Offset delta, double distance,
      double pressure, double tilt, double travelled, bool Function()? deadline) {
    if (_pendingStamp) {
      _emitStamp(previous, _pressure, _tilt, delta.direction, 0, deadline: deadline);
      _pendingStamp = _slice != null;
      if (_pendingStamp || (sliceLargeStamps && travelled <= distance && deadline != null && deadline())) {
        final speed = strokeSpeed;
        _stampContinuation = (limit) {
          strokeSpeed = speed;
          _stampSegment(previous, point, delta, distance, pressure, tilt, travelled, limit);
        };
        return;
      }
    }
    final minStep = distance / 8192;
    while (travelled <= distance) {
      final t = travelled / distance;
      if (_slice == null) _maskPath?.advance(previous,delta,distance,travelled,_pressure,pressure,_tilt,tilt,strokeSpeed,_stampTravel);
      _emitStamp(
        previous + delta * t,
        lerpDouble(_pressure, pressure, t)!,
        lerpDouble(_tilt, tilt, t)!,
        delta.direction,
        (_stampTravel + travelled) * _dabPixelSize,
        deadline: deadline,
      );
      if (_slice == null) travelled += math.max(minStep, _nextInterval(lerpDouble(_pressure, pressure, t)!));
      if (_slice != null || (travelled <= distance && deadline != null && deadline())) {
        _trailHead = previous + delta * t;
        final speed = strokeSpeed;
        _stampContinuation = (limit) {
          strokeSpeed = speed;
          _stampSegment(previous, point, delta, distance, pressure, tilt, travelled, limit);
        };
        return;
      }
    }
    _maskPath?.advance(previous,delta,distance,distance,_pressure,pressure,_tilt,tilt,strokeSpeed,_stampTravel);
    _maskPath?.finishSegment(distance);
    _untilStamp = travelled - distance;
    _stampTravel += distance;
    _last = point;
    _pressure = pressure;
    _tilt = tilt;
  }

  void _emitStamp(
    Offset point,
    double pressure,
    double tilt,
    double bearing,
    double travel, {
    bool Function()? deadline,
  }) {
    final brush = activeBrush!;
    if (tool == DrawingTool.pen && brush.plume != null) {
      _plumeDab(brush, point, pressure, bearing, _stampIndex++);
      return;
    }
    if(travel==0 && _slice == null)_maskPath?.begin(point,pressure,tilt,strokeSpeed,bearing);
    _peakPressure = math.max(_peakPressure, pressure);
    _dabBearing=bearing;
    _dabTravel=travel;
    final motion = brush.dynamics;
    if (motion == null) {
      _dab(point, point, pressure, tilt, bearing);
      return;
    }
    final tiltScale = 1 + brush.tiltSize * (tilt / 1.2).clamp(0, 1);
    if (_slice == null) _shapeBearing = motion.unwrap(bearing, _shapeBearing);
    final impressions = _slice?.remaining ?? motion.impressions(_stampIndex, _colorSeed);
    for (int i = 0; i < impressions; i++) {
      final reflection = motion.reflection(_stampIndex, _colorSeed);
      final dab = motion.dab(
        _stampIndex++,
        _strokeDiameter,
        travel,
        bearing,
        color,
        speed:strokeSpeed,
        strokeSeed: _colorSeed,
        continuousBearing: _shapeBearing,
        release: (_peakPressure - pressure).clamp(0.0, 1.0),
        pressure: pressure,
        tilt: tilt,
        accent: brush.studio.accent,
      );
      if (dab.opacity <= 0) continue;
      final center = point + dab.offset / _dabPixelSize;
      _dab(
        center,
        center,
        pressure,
        tilt,
        0,
        sizeScale: dab.size * tiltScale,
        stampOpacity: dab.opacity,
        stampAngle: dab.angle,
        reflection: reflection,
        strokeColor: dab.color,
        deadline: sliceLargeStamps && tool == DrawingTool.pen ? deadline : null,
      );
      if (_slice case final cursor?) {
        cursor.remaining = impressions - i;
        _stampIndex--; // Regenerate the same seeded transform on resume.
        return;
      }
    }
  }

  void _dab(
    Offset center,
    Offset previous,
    double pressure,
    double tilt,
    double direction, {
    double sizeScale = 1,
    double stampAngle = 0,
    int reflection = 0,
    double stampOpacity = 1,
    int? strokeColor,
    bool Function()? deadline,
  }) {
    if (_eraseTargets != null && _eraseTarget == null) {
      _forEraseTargets(
        () => _dab(
          center,
          previous,
          pressure,
          tilt,
          direction,
          sizeScale: sizeScale,
          stampAngle: stampAngle, reflection: reflection,
          stampOpacity: stampOpacity,
          strokeColor: strokeColor,
        ),
      );
      return;
    }
    if (tool == DrawingTool.cloneStamp) {
      _cloneDab(center);
      return;
    }
    if (tool.filtersPixels) {
      _filterDab(center, pressure);
      return;
    }
    final count = tool == DrawingTool.smudge || _imageErase != null
        ? 1
        : aids.mirrorCopies;
    for (int copy = _slice?.copy ?? 0; copy < count; copy++) {
      _drawDab(
        copy == 0 ? center : aids.copyPoint(center, copy, documentSize),
        copy == 0 ? previous : aids.copyPoint(previous, copy, documentSize),
        pressure,
        tilt,
        direction,
        copy: copy,
        sizeScale: sizeScale,
        stampAngle: stampAngle, reflection: reflection,
        stampOpacity: stampOpacity,
        strokeColor: strokeColor,
        deadline: deadline,
      );
      if (_slice != null) return;
    }
  }

  ({Offset center, double inner, int pigment, bool chisel, StampGrainTile? pattern})? _previousSolidDab;
  ({Offset center, double radius, double opacity, double hardness, int pigment})? _lastSpray;
  // A full-sheet side contact already covers every grain. Remember its
  // maximum strength within this stroke only, including its grain profile.
  ({int valley, double coverage})? _fullGraphite;
  ({int valley, double coverage, Offset center, double inner, double variance,
      double skew, double xScale})? _previousGraphite;
  Uint32List? _graphiteBlends;
  Float64List? _graphiteStrength;
  double _graphitePressure = -1;
  int _graphitePigment = -1;

  static double _roundedTipDistance(double u, double v, double rounding) {
    final x = u.abs() - (1 - rounding), y = v.abs() - (1 - rounding);
    final dx = math.max(0.0, x), dy = math.max(0.0, y);
    return 1 - rounding + math.min(math.max(x, y), 0.0) + math.sqrt(dx * dx + dy * dy);
  }

  static double _pencilGrainCoverage(int grain, double pressure) =>
      grain < 40 ? .025 : (.08 + grain / 255 * .28) * (.3 + .7 * pressure);

  // Before contact with an empty video cel, a reveal or an imported image,
  // measure the same nib without starting a document transaction.
  void previewDeskSegment(DeskStroke desk, Offset from, Offset to, {
    required double scale, required double speed, required double fromPressure,
    required double pressure, required double fromTilt, required double tilt,
    required double direction,
  }) {
    final diameter = diameterAtScale(scale);
    final pixel = activePixelTip;
    if (pixel != null) {
      if (pixel == PixelTip.line) desk.clear();
      desk.band(documentSize, from, to, diameter / 2, diameter / 2, square: true);
      return;
    }
    final brush = activeBrush;
    final step = math.max(.65, brush?.continuousSpacing(diameter,
        math.min(fromPressure, pressure), speed: speed) ?? diameter * .11);
    final steps = ((to - from).distance / step).ceil().clamp(1, 2048);
    final guide = (desk: desk, diameter: diameter, speed: speed);
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      _drawDab(Offset.lerp(from, to, t)!, from,
          lerpDouble(fromPressure, pressure, t)!, lerpDouble(fromTilt, tilt, t)!,
          direction, copy: 0, guide: guide);
    }
  }

  void _drawDab(
    Offset center,
    Offset previous,
    double pressure,
    double tilt,
    double direction, {
    required int copy,
    ({DeskStroke desk, double diameter, double speed})? guide,
    double sizeScale = 1,
    double stampAngle = 0,
    int reflection = 0,
    double stampOpacity = 1,
    int? strokeColor,
    bool Function()? deadline,
  }) {
    final resume = _slice;
    _slice = null;
    final diameter = guide?.diameter ?? _strokeDiameter;
    final brush = activeBrush;
    final pencil = tool == DrawingTool.pencil || brush?.pencil == true;
    final fixed =
        brush == null &&
        tool == DrawingTool.pen &&
        nib != InkNib.pressure &&
        nib != InkNib.tiltShading;
    final shading =
        brush == null && tool == DrawingTool.pen && nib == InkNib.tiltShading;
    final chisel =
        brush == null && tool == DrawingTool.pen && nib == InkNib.chisel;
    final shade = brush?.pencil == true ? brush!.shadeAt(tilt) : 0.0;
    final taper = brush?.widthAtSpeed(
      guide?.speed ?? strokeSpeed,
      diameter,
      erasing: tool == DrawingTool.eraser,
    ) ?? 1.0;
    final widthFactor =
        brush?.widthAt(pressure) ?? (fixed ? 1.0 : .22 + .78 * pressure);
    final libraryPencil = brush?.pencil == true;
    final pixelSize = _dabPixelSize;
    final pencilCenter = libraryPencil
        ? center * pixelSize + _dabDocumentOrigin
        : center;
    final double radius;
    if (libraryPencil) {
      // Native Graphite.contact keeps tilted contact broad even with light pressure.
      final released = math.sqrt(shade) * .95 * brush!.shadeSize.clamp(0.0, 1.0);
      final pressureSize = widthFactor + (1 - widthFactor) * released;
      final variation =
          1 +
          .006 * math.sin(pencilCenter.dx * .071 + pencilCenter.dy * .113) +
          .003 * math.sin(pencilCenter.dx * .029 - pencilCenter.dy * .053);
      radius =
          math.max(.5, diameter * sizeScale * .18 * brush.pointSize) *
          pressureSize *
          taper *
          variation /
          (2 * pixelSize);
    } else {
      final tiltScale =
          brush?.configurableInk == true ||
              (brush?.dynamics != null && !brush!.usesStamps)
          ? 1 + brush!.tiltSize * (tilt / 1.2).clamp(0, 1)
          : 1.0;
      radius =
          math.max(
            .75,
            diameter * sizeScale * tiltScale * widthFactor * taper / 2,
          ) /
          pixelSize;
    }
    // Tilt is measured from upright. Widen the short axis as well so a
    // stroke along the pen's bearing still shows the side of the tip.
    final shaderTilt = shading ? (tilt / (math.pi / 2)).clamp(0.0, 1.0) : 0.0;
    final rawMinor = radius * (libraryPencil ? 1 + 5.5 * brush!.shadeSize * shade
        : shading ? 1 + 2 * shaderTilt : brush?.aspect ?? (chisel ? .32 : 1));
    if (chisel) direction = -math.pi / 4;
    if (brush != null && !pencil) direction = brush.angle + stampAngle;
    final rawWide =
        radius *
        (brush != null
            ? (pencil
                  ? 1 + 9 * brush.shadeSize * shade
                  : 1)
            : shading
            ? 1 + 3 * shaderTilt
            : pencil
            ? 1 + 1.7 * tilt
            : 1);
    final minor = libraryPencil ? math.max(.75 / pixelSize, rawMinor) : rawMinor;
    final wide = libraryPencil ? math.max(.75 / pixelSize, rawWide) : rawWide;
    // Keep a subpixel point visible between pixel centers at its original density.
    final areaCoverage = libraryPencil ? (rawMinor * rawWide) / (minor * wide) : 1.0;
    final opacity = tipOpacity;
    final pencilDensity = libraryPencil
        ? 1 + .015 * math.sin(pencilCenter.dx * .047 + pencilCenter.dy * .031)
        : 1.0;
    final pigmentOpacity = brush == null
        ? 1.0
        : brush.opacityAt(pressure) *
              brush.flow * pencilDensity *
              (pencil ? 1 - shade * (1 - brush.shadeOpacity) : 1);
    var baseOpacity = libraryPencil
        ? (pigmentOpacity * 255).round().clamp(0, 255) / 255 * areaCoverage
        : pigmentOpacity * areaCoverage;
    direction = aids.copyAngle(direction, copy);
    final reflected = aids.mirrorCopies == 2 && copy == 1;
    final sn = math.sin(direction), cs = math.cos(direction);
    final inkRounding = brush?.inkRounding ?? 1.0;
    final square = brush?.shape == 'SQUARE' || brush?.shape == 'IMAGE' || inkRounding < 1;
    final softInk = brush?.inkTexture == 'SOFT';
    if (softInk && labSoftDab != null) {
      labSoftDab!(center, radius, baseOpacity * stampOpacity);
      return;
    }
    final oval = brush?.shape == 'OVAL';
    final extentX = square ? wide * cs.abs() + minor * sn.abs() : wide;
    final extentY = square ? wide * sn.abs() + minor * cs.abs() : wide;
    final desk = guide?.desk ?? _desk;
    if (resume == null && desk != null && (center.dx < extentX || center.dy < extentY ||
        center.dx + extentX > width || center.dy + extentY > height)) {
      final ry = oval ? minor / 2 : minor;
      if (brush != null && !square && (softInk ||
          brush.style == TipStyle.airbrush && brush.edgeHardness < 1)) {
        desk.softDab(center, wide, ry, direction,
          hardness: brush.edgeHardness, gaussian: softInk,
          amount: baseOpacity * stampOpacity,
          buildupInk: brush.singleCoveragePaint ? null : strokeColor ?? color,
        );
      } else {
        desk.dab(center, wide, ry, cs, sn, square, inkRounding);
      }
    }
    if (guide != null) return;
    var left = math.max(0, (center.dx - extentX - 1).floor());
    var top = math.max(0, (center.dy - extentY - 1).floor());
    var right = math.min(
      _photoMask?.width ?? width,
      (center.dx + extentX + 1).ceil(),
    );
    var bottom = math.min(
      _photoMask?.height ?? height,
      (center.dy + extentY + 1).ceil(),
    );
    if (right <= left || bottom <= top) return;
    if (_inkFootprint case final probe?) {
      probe.include(left, top, right, bottom);
      return;
    }
    final layer = _paintingLayer;
    final unrestricted =
        !_inside &&
        !layer.locked &&
        !layer.alphaLocked &&
        layer.photo == null &&
        !_layers.any((l) => l.reference);
    final flatPen =
        tool == DrawingTool.pen &&
        !shading &&
        (!chisel || opacity == 1) &&
        (opacity == 1 ? color >>> 24 == 255 : _strokeBase != null);
    final flatEraser =
        tool == DrawingTool.eraser && opacity == 1;
    if (radius >= 8 &&
        brush == null &&
        region == null &&
        unrestricted &&
        (flatPen || flatEraser)) {
      _solidNibDab(center, radius, sn, cs, left, top, right, bottom, opacity, chisel);
      return;
    }
    final ox = (previous.dx - center.dx).round(),
        oy = (previous.dy - center.dy).round();
    final smudge = tool == DrawingTool.smudge;
    final pickupWidth = right - left;
    final smudgeMix = smudge
        ? (smudgeStrength / .45 * .65).clamp(0, 1) * opacity
        : 0.0;
    // Snapshot the entire source footprint before changing overlapping destination pixels.
    final tiles = layer.tiles;
    final pickup = smudge
        ? _pickupPixels(tiles, left + ox, top + oy, pickupWidth, bottom - top)
        : null;
    if (pickup != null &&
        unrestricted &&
        region == null &&
        brush == null &&
        radius >= 64 &&
        minor == radius &&
        wide == radius &&
        pickupWidth * (bottom - top) <= 300000) {
      final height = bottom - top;
      final shape = (
        pickupWidth,
        height,
        center.dx - left,
        center.dy - top,
        radius,
        direction,
        smudgeMix,
      );
      if (_smudgeFootprint == shape) {
        var weights = _smudgeWeights;
        if (weights == null || weights.length < pickupWidth * height) {
          weights = _smudgeWeights = Float64List(pickupWidth * height);
        }
        if (!_smudgeWeightsReady) {
          _roundSmudgeWeights(
            weights,
            pickupWidth,
            height,
            center.dx - left,
            center.dy - top,
            radius,
            cs,
            sn,
            smudgeMix,
          );
          _smudgeWeightsReady = true;
        }
        _applySmudgeWeights(tiles, pickup, weights, left, top, right, bottom);
        return;
      }
      _smudgeFootprint = shape;
      _smudgeWeightsReady = false;
    }
    final selection = region;
    final hardness = libraryPencil && tool == DrawingTool.pen
        ? 1 - shade * math.min(.18, 5 / minor)
        : brush?.edgeHardness ?? 1.0;
    final customShape = brush?.shape == 'BRISTLES' || brush?.shape == 'IMAGE';
    final secondary=brush?.usesStamps==true?brush!.secondary:null;
    final path=_maskPath;
    final maskSize = path == null ? Size.zero : documentSize;
    final displacement = brush?.dynamics?.vectorGrain == true || secondary?.dynamics?.vectorGrain == true
        ? (center - (copy == 0 ? _pathStart : aids.copyPoint(_pathStart, copy, documentSize))) * pixelSize
        : Offset.zero;
    final dual=secondary==null||path!=null?null:_StampMask(secondary,diameter/brush!.size,pressure,tilt,strokeSpeed,_dabBearing,_dabTravel,_colorSeed,displacement: displacement);
    final treatment=brush==null?null:_GrainTreatment.forTip(brush,diameter,_dabBearing,_dabTravel,_colorSeed,_stampIndex, displacement);
    final baseGrain = treatment?.tile??brush?.stampGrain;
    final grain = pixelSize == 1
        ? baseGrain
        : baseGrain?.filteredForPreview(pixelSize);
    final frame = grain == null ? null : _textureFrame(brush!, copy);
    final stampGrain =
        grain != null && brush!.texturePosition == TexturePosition.stamp;
    final grainLeft = stampGrain
        ? (center.dx - radius) * pixelSize + _dabDocumentOrigin.dx
        : 0.0;
    final grainTop = stampGrain
        ? (center.dy - radius) * pixelSize + _dabDocumentOrigin.dy
        : 0.0;
    final inkGraphite = brush?.graphite == true;
    final graphite = pencil || shading || inkGraphite;
    final sampleStep = pixelSize.toInt();
    final sampleX = _dabDocumentOrigin.dx.toInt() + sampleStep ~/ 2;
    final sampleY = _dabDocumentOrigin.dy.toInt() + sampleStep ~/ 2;
    // A reduced eraser opacity limits the entire contact. Overlapping stamps
    // must use the pre-stroke alpha, including photo masks and library tips.
    final accumulateErase =
        opacity == 1 && grain == null && brush?.singleCoverageTip != true;
    // The point burnishes the tooth. Light side contact catches mostly
    // the peaks, and firmer pressure gradually fills the valleys.
    final graphiteValley = libraryPencil
        ? (230 - shade * brush!.pencilGrain * (130 + 68 * (1 - pressure))).round().clamp(0, 255)
        : 0;
    final erase = tool == DrawingTool.eraser;
    final directErase = erase && unrestricted && layer.linkedColor == null;
    final mask = _photoMask;
    final ink = strokeColor ?? color;
    var pigment = erase
        ? 0
        : brush == null || brush.studio.mix == 0
        ? ink
        : _tipPigment(
            brush,
            pressure,
            (_pathTravel + _pathLength - (center - _pathEnd).distance) *
                pixelSize,
            ink,
          );
    _PaintReservoir? wet;
    double wetEdge=0,burnEdge=0,gradation=0;
    if (resume != null) {
      pigment = resume.pigment;
      baseOpacity = resume.opacity;
      wet = resume.wet;
      wetEdge = resume.edge;
      burnEdge = resume.burn;
      gradation = resume.gradation;
    } else if(brush!=null&&brush.usesStamps&&brush.dynamics!=null&&tool==DrawingTool.pen){
      final d=brush.dynamics!;
      final dilution=d.value('dilution'),load=d.value('charge'),attack=d.value('attack');
      final strength=(1-dilution*.9)*(1-attack*(1-pressure));
      final retention=load==0?1.0:1/(1+_dabTravel/(diameter*(1+load*32)));
      final transfer=switch(brush.transfer){
        'Light glaze'=>.55,'Uniform glaze'=>.7+.3*pressure,'Intense glaze'=>.82,'Heavy glaze'=>1+.45*pressure,'Uniform blending'=>.8+.2*pressure,_=>1.0,
      };
      if (d.wetPaint && layer.linkedColor == null) {
        wet = _reservoirs[copy] ??= _PaintReservoir();
        pigment = wet.begin(d, pigment, pressure, diameter, _dabTravel,
            _stampIndex, _colorSeed, brush.flow);
        baseOpacity = (baseOpacity * wet.deposit * transfer).clamp(0.0, 1.0);
      } else {
        baseOpacity=(baseOpacity*strength*retention*transfer).clamp(0.0,1.0);
      }
      wetEdge=d.value('wetEdge');
      burnEdge=d.value('burnEdge');
      gradation=d.value('leanGradation')*(tilt/1.2).clamp(0.0,1.0);
      final pull=d.value('pull');
      if(wet==null&&pull>0&&(brush.recursiveTransfer||dilution>0)&&layer.linkedColor==null){
        final x=center.dx.floor(),y=center.dy.floor();
        if(x>=0&&y>=0&&x<width&&y<height&&(selection==null||selection.contains(x,y))){
          final old=read(x,y);
          // Re-emitting the illuminated result as pigment feeds an amplified
          // color back into the next impression, even on a clear layer.
          final sampled = brush.recursiveTransfer && _emission == null
              ? old : _beforePixel(x, y, old);
          final carry=_wetPigment[copy]??pigment;
          final pickup=Sketch.blend(carry,sampled,pull*(1-.5*d.value('grade')));
          final mix=pull*(1-attack*pressure)*(brush.transfer=='Uniform blending' ? 0.65 : 1.0);
          pigment=Sketch.blend(pigment,pickup,mix);
          _wetPigment[copy]=pigment;
        }
      }
    }
    // Clip after pickup. A wet dab outside the selection can still
    // change the reservoir on the way to the next painted impression.
    if (selection != null && tool == DrawingTool.pen && brush?.usesStamps == true) {
      final bounds = selection.bounds;
      left = math.max(left, bounds.left.floor());
      top = math.max(top, bounds.top.floor());
      right = math.min(right, bounds.right.ceil());
      bottom = math.min(bottom, bounds.bottom.ceil());
      if (right <= left || bottom <= top) return;
    }
    // Revealing earlier coverage may need multiple generations per pixel.
    // Only defer on the ordered worker or where a row deadline can yield.
    // Standard stays eager. Keep reflected and selected spans eager too.
    final deferSolid = path != null && brush?.combineMode == 20 &&
        (deadline != null || tiles is _LeasedInk) &&
        selection == null && aids.mirrorCopies == 1;
    final deferVisit = deferSolid && path.prepareVisit();
    final rowWork = deferSolid && deadline != null
        ? (right - left) * path.sequence.clamp(1, 32)
        : right - left;
    final cursor = resume ?? (deadline != null &&
        rowWork * (bottom - top) >= 32768 && !libraryPencil
        ? _DabSlice(copy, top, rowWork, pigment, baseOpacity, wet,
            wetEdge, burnEdge, gradation)
        : null);
    final dynamicStamp=brush?.usesStamps==true&&brush?.dynamics!=null;
    final stampMode = tool == DrawingTool.pen && brush != null &&
            brush.usesStamps && brush.studio.buildUp && layer.linkedColor == null
        ? brush.stampBlend : LayerBlendMode.normal;
    // Dry, independent rows can start at the contact even for additive paint.
    // Wet pickup sums are order-sensitive, even within one impression.
    final viewport = inkMode == InkMode.visible ? inkViewport : null;
    if (cursor != null && cursor.row == top && wet == null &&
        dynamicStamp && secondary == null && selection == null && unrestricted &&
        tool == DrawingTool.pen && brush?.shape == 'IMAGE' && !_inside &&
        layer.linkedColor == null && !graphite && !softInk && pickup == null &&
        viewport != null && viewport.isFinite && !viewport.isEmpty &&
        viewport.left < right && viewport.right > left) {
      final first = math.max(top, viewport.top.floor());
      final end = math.min(bottom, viewport.bottom.ceil());
      if (first < end) {
        final lastStart = math.max(first, end - cursor.rows);
        final focus = (center.dy.floor() - cursor.rows ~/ 2).clamp(first, lastStart);
        _visibleContact = _contactId;
        cursor.visible = _VisibleRows(top, first, focus, end);
      }
    }
    // Independent masks must still visit transparent pixels for history.
    final skipEmptyShape = dynamicStamp && secondary == null &&
        stampMode == LayerBlendMode.normal && unrestricted &&
        tool == DrawingTool.pen && !_inside;
    // The same image sampler also handles isolated linear-light contacts
    // and maximum-coverage paint. Other blends retain the general loop.
    final lit = _emission != null && _inkCoverage == null && wet == null &&
        dynamicStamp && secondary == null && unrestricted &&
        tool == DrawingTool.pen && !_inside;
    // A canvas-locked, nearest, unit-period texture uses the raw tile
    // product from the general loop. It has no grain transform or blend.
    final directGrid = treatment == null && wet != null && tiles is _LeasedInk &&
        frame == null && !stampGrain && grain?.unitGrid == true;
    if ((skipEmptyShape || lit) && brush != null && brush.shape == 'IMAGE' &&
        selection == null && layer.linkedColor == null && _evenPaint == null &&
        (treatment != null || directGrid) && hardness == 1 && inkRounding == 1 &&
        !graphite && !softInk && !reflected && pixelSize == 1 &&
        _dabDocumentOrigin == Offset.zero && burnEdge == 0 && wetEdge == 0 &&
        pigment >>> 24 == 255) {
      _imageStamp(
        tiles, brush, treatment, center, cs, sn, wide, minor, radius, reflection,
        left, top, right, bottom, baseOpacity, stampOpacity, gradation, pigment, wet, cursor, deadline,
      );
      return;
    }
    // A fully applied Multiply or Darken mask with zero coverage cannot deposit ink.
    // Always advance its journal first, even for a transparent primary texel.
    final maskFirst = path != null && (brush?.combineMode == 1 ||
            (brush?.combineMode == 19 && selection == null)) &&
        path.tip.flow == 1 && unrestricted && tool == DrawingTool.pen &&
        stampMode == LayerBlendMode.normal && layer.linkedColor == null &&
        _inkCoverage == null && !_inside;
    // A small page or an exact worker lease bounds the whole contact.
    // If it fits the mask journal cache, skipping known transparent pixels
    // cannot change FIFO eviction. Preserve all pickup and stamp state above.
    if (maskFirst && path.trackBounds) {
      left = math.max(left, path.left);
      top = math.max(top, path.top);
      right = math.min(right, path.right);
      bottom = math.min(bottom, path.bottom);
      if (left >= right || top >= bottom) return;
    }
    // Only skip a fixed primary hole if independent alpha cannot affect
    // it, even after a later stamp. Never perturb bounded FIFO eviction.
    final stencil = maskFirst && (path.trackBounds || tiles is _LeasedInk) &&
            treatment == null && frame == null && !stampGrain && pixelSize == 1 &&
            _dabDocumentOrigin == Offset.zero && grain?.unitGrid == true
        ? grain : null;
    final wetReference = wet == null || unrestricted || _inside
        ? null : _layers.where((l) => l.reference && l != layer).firstOrNull;
    final skipPainted = wet == null && burnEdge==0 &&
        stampMode == LayerBlendMode.normal &&
        brush != null &&
        tool == DrawingTool.pen &&
        unrestricted &&
        pigment >>> 24 == 255;
    if (skipPainted &&
        selection == null &&
        layer.linkedColor == null &&
        !square &&
        !oval &&
        !customShape &&
        !graphite &&
        grain == null &&
        cs == 1 &&
        sn == 0 &&
        stampOpacity == 1 &&
        minor == radius &&
        wide == radius &&
        radius >= 4 &&
        (softInk && _inkCoverage == null ||
            brush.style == TipStyle.airbrush &&
                !softInk &&
                _inkCoverage != null)) {
      _softDab(
        center,
        radius,
        baseOpacity,
        hardness,
        pigment,
        softInk,
        left,
        top,
        right,
        bottom,
      );
      return;
    }
    // A round, untextured Ink dab has constant coverage inside its rim.
    final solidLine = brush?.style == TipStyle.line;
    // A previous cleared disk can only be reused on the same erase target.
    final solidErase =
        directErase &&
        baseOpacity == 1 &&
        stampOpacity == 1 &&
        _eraseTargets == null;
    final roundInk =
        brush != null &&
        (skipPainted || solidErase) &&
        radius >= 24 &&
        selection == null &&
        (brush.configurableInk || solidLine) &&
        !graphite &&
        !softInk &&
        !square &&
        !oval &&
        !customShape &&
        grain == null &&
        hardness == 1 &&
        minor == radius &&
        wide == radius;
    // A fully opaque, binary grain fixed to the paper has an idempotent
    // interior too. The antialiased edge still uses the normal stamp math.
    final pattern =
        skipPainted && secondary==null && treatment==null && wetEdge==0 && gradation==0 &&
            selection == null &&
            !stampGrain &&
            frame == null &&
            pixelSize == 1 &&
            sampleX == 0 &&
            sampleY == 0 &&
            radius >= 6 &&
            minor == radius &&
            wide == radius &&
            !square &&
            !oval &&
            !customShape &&
            !graphite &&
            !softInk &&
            hardness == 1 &&
            baseOpacity == 1 &&
            stampOpacity == 1 &&
            grain?.binaryGrid == true
        ? grain
        : null;
    final solidInk =
        pattern != null || roundInk && baseOpacity == 1 && stampOpacity == 1;
    final partialInk = roundInk && solidLine && !solidInk && _evenPaint == null;
    final coverage = baseOpacity * stampOpacity;
    // The common case is paint over transparency or over the same color.
    // These 256 entries reproduce source-over exactly at every destination alpha.
    final alphaBlends = partialInk ? Uint32List(256) : null;
    // Each grain always has the same coverage at a given pressure. Keep
    // exact destination/result pairs, including over other pigment colors.
    final graphiteSpan = graphite && brush == null && unrestricted &&
        selection == null && opacity == 1 && (pigment >>> 24) != 0 &&
        radius >= 2 && pixelSize == 1 && sampleX == 0 && sampleY == 0 &&
        tool != DrawingTool.eraser;
    Uint32List? graphiteBlends;
    Float64List? strengths;
    if (graphiteSpan) {
      strengths = _graphiteStrength ??= Float64List(256);
      if (radius >= 12) graphiteBlends = _graphiteBlends ??= Uint32List(8192);
      if (_graphitePressure != pressure || _graphitePigment != pigment) {
        _graphiteBlends?.fillRange(4096, 8192, 0);
        final alpha = (pigment >>> 24) / 255;
        for (var i = 0; i < 256; i++) {
          strengths[i] = alpha * _pencilGrainCoverage(i, pressure);
        }
        _graphitePressure = pressure;
        _graphitePigment = pigment;
      }
    }
    // Intervening tile edits invalidate the remembered opaque disk.
    final previousSolid = solidInk && _previousSolidDab?.chisel == false &&
        _previousSolidDab?.pattern == pattern && _previousSolidDab?.pigment == pigment
        ? _previousSolidDab : null;
    final fullEdge = 1 - .5 / radius;
    final innerEdge = libraryPencil ? math.min(fullEdge, hardness) : fullEdge;
    final fullEdgeSquared = innerEdge > 0 && (hardness >= 1 || libraryPencil) && !smudge
        ? innerEdge * innerEdge - 1e-12
        : 0.0;
    // A hard Pencil interior varies only by paper tooth. Quantize once per
    // tooth, using the same operation order as the general coverage path.
    final pencilMask = libraryPencil && unrestricted && selection == null &&
            tool == DrawingTool.pen && minor >= 12 && pixelSize == 1 &&
            !square && !oval && !customShape && !softInk &&
            grain == null && layer.linkedColor == null && _strokeBase != null
        ? _inkCoverage
        : null;
    Uint8List? pencilAmounts;
    Uint32List? pencilColors;
    if (pencilMask != null) {
      final full = _fullGraphite;
      if (full != null && full.valley >= graphiteValley && full.coverage >= coverage) return;
      final farX = math.max(center.dx.abs(), (width - center.dx).abs());
      final farY = math.max(center.dy.abs(), (height - center.dy).abs());
      if (farX * farX + farY * farY < minor * minor * fullEdgeSquared) {
        _fullGraphite = (valley: graphiteValley, coverage: coverage);
      }
      pencilAmounts = Uint8List(256);
      // Each tooth caches one exact (destination, result) pair for this dab.
      pencilColors = Uint32List(512);
      for (var tooth = 0; tooth < 256; tooth++) {
        final paper = graphiteValley + ((255 - graphiteValley) * tooth + 127) ~/ 255;
        final amount = ((coverage * (paper / 255)).clamp(0, 1) * 255).round();
        pencilAmounts[tooth] = amount;
        pencilColors[tooth] = blend(0, pigment, amount / 255);
      }
    }
    // Intersect wide elliptical nibs with each scanline. Keep a one-pixel
    // margin so the existing per-pixel calculation still decides coverage.
    final clipEllipse = !square && (radius >= 24 || pencilMask != null || graphiteSpan);
    final wide2 = wide * wide, minor2 = minor * minor;
    final yVariance = wide2 * sn * sn + minor2 * cs * cs;
    final skew = clipEllipse ? sn * cs * (wide2 - minor2) / yVariance : 0.0;
    final xScale = clipEllipse ? wide * minor / math.sqrt(yVariance) : 0.0;
    final prior = _previousGraphite;
    final reuse = pencilMask != null && prior != null &&
        prior.valley >= graphiteValley && prior.coverage >= coverage;
    if (pencilMask != null) {
      _previousGraphite = (valley: graphiteValley, coverage: coverage,
          center: center, inner: fullEdgeSquared, variance: yVariance,
          skew: skew, xScale: xScale);
    }
    final outerEdge = 1 + .5 / radius;
    final visible = cursor?.visible;
    // The ordered worker owns a private brush and immutable grain for
    // this contact. Only the conservative full interior can be uniform.
    // An untextured round stamp is also uniform inside its hardness
    // radius. Keep the feather, antialiasing and any mask on their
    // normal path. The span still samples every original pixel in order.
    final plainWet = wet != null && tiles is _LeasedInk &&
        secondary == null && path == null && grain == null &&
        selection == null && brush?.shape == 'ROUND' && hardness > 0;
    // The first large Viewport contact may already be partially painted
    // at lift. Its row cursor and deferred Hard Mix journal are also safe
    // for constant interiors. Never restart the stroke or reorder pickup.
    final slicedMix = _catchingUp && deadline != null && deferVisit && wet != null &&
        inkMode == InkMode.viewport && canTraceInk && _evenPaint == null &&
        _dabDocumentOrigin == Offset.zero;
    final wetCore = (tiles is _LeasedInk || slicedMix) && wet != null &&
        clipEllipse &&
        unrestricted && !oval && !customShape && !softInk && !graphite &&
        wetEdge == 0 && burnEdge == 0 && gradation == 0 &&
        stampMode == LayerBlendMode.normal && _inkCoverage == null &&
        _emission == null && coverage > 0 && pixelSize == 1 &&
        (plainWet || deferVisit && hardness == 1 &&
            (grain == null || treatment != null && path.neutralGrain(treatment, brush!)));
    final spanEdge = plainWet ? math.min(hardness, fullEdge) : innerEdge;
    final spanEdgeSquared = wetCore && plainWet
        ? spanEdge * spanEdge - 1e-12
        : fullEdgeSquared;
    // Add, coverage, wet edges and dual masks still use the general blend
    // loop. Reuse exact one-axis grain coordinates there as well. Selection
    // retains the scalar sampler for sparse or discontinuous spans.
    final grainGrid = selection == null && treatment != null &&
            (treatment.canvas || treatment.s == 0) &&
            pixelSize == 1 && _dabDocumentOrigin == Offset.zero &&
            right - left <= _GrainGrid.limit && bottom - top >= 12
        ? (_grainGrid ??= _GrainGrid())
        : null;
    grainGrid?.prepare(treatment!, left, right, center.dx);
    for (int i = cursor?.row ?? top; i < bottom; i++) {
      if (cursor != null && _pauseRow(cursor, i, deadline)) return;
      final y = visible?.row(i) ?? i;
      final Y = y + .5 - center.dy;
      grainGrid?.row(treatment!, y, Y);
      var rowLeft = left, rowRight = right;
      if (clipEllipse) {
        final remaining = outerEdge * outerEdge - Y * Y / yVariance;
        if (remaining < -1e-12) continue;
        final half = xScale * math.sqrt(math.max(0.0, remaining));
        final middle = center.dx - .5 + skew * Y;
        rowLeft = math.max(left, (middle - half).floor() - 1);
        rowRight = math.min(right, (middle + half).ceil() + 2);
      }
      if (rowLeft >= rowRight) continue;
      var solidStart = rowRight, solidEnd = rowRight;
      if (pencilMask != null || graphiteSpan || wetCore) {
        // Leave a pixel on either side for the antialiased rim.
        final inside = spanEdgeSquared - Y * Y / yVariance;
        if (inside > 0) {
          final half = xScale * math.sqrt(inside);
          final middle = center.dx - .5 + skew * Y;
          solidStart = ((middle - half).ceil() + 1).clamp(rowLeft, rowRight);
          solidEnd = (middle + half).floor().clamp(solidStart, rowRight);
        }
      } else if (solidInk || partialInk) {
        final inner = radius - 1;
        final squared = inner * inner - Y * Y;
        if (squared > 0) {
          final half = math.sqrt(squared);
          solidStart = (center.dx - .5 - half).ceil().clamp(rowLeft, rowRight);
          solidEnd = ((center.dx - .5 + half).floor() + 1).clamp(solidStart, rowRight);
        }
      }
      final documentY = sampleY + y * sampleStep;
      final grainRow = documentY * 19349663;
      if (graphiteSpan) {
        _graphiteSpan(tiles, y, rowLeft, rowRight, solidStart, solidEnd,
            grainRow, pressure, pigment, graphiteBlends, strengths!,
            center.dx, Y, cs, sn, wide, minor, radius);
        continue;
      }
      // Android draws the permanent Pencil grain at .38 document px per texel.
      final paperRow = libraryPencil
          ? ((documentY * 50 + 25) ~/ 19 & 255) * 256
          : inkGraphite ? ((documentY * 256 + 128) ~/ 48 & 255) * 256 : 0;
      final pickupRow = (y - top) * pickupWidth - left;
      for (int span = rowLeft; span < rowRight;) {
        if (span == solidStart && span < solidEnd) {
          if (wetCore) {
            if (showInkExperiments && path != null && tiles is _LeasedInk &&
                tiles.batches != null) {
              tiles.batches = tiles.batches! +
                  path.trialRun(span, solidEnd, y, _dabDocumentOrigin);
            } else {
              path?.opaqueRun(span, solidEnd, y, _dabDocumentOrigin);
            }
            _wetCoreSpan(tiles, y, span, solidEnd, wet, pigment, coverage);
            span = solidEnd;
            continue;
          }
          if (pencilMask != null) {
            // The stroke uses maximum coverage. A stronger, fully covered
            // interior already owns the same paper grain in the overlap.
            if (reuse) {
              final dy = y + .5 - prior.center.dy;
              final inside = prior.inner - dy * dy / prior.variance;
              if (inside > 0) {
                final half = prior.xScale * math.sqrt(inside);
                final mid = prior.center.dx - .5 + prior.skew * dy;
                final a = ((mid - half).ceil() + 1).clamp(span, solidEnd);
                final b = (mid + half).floor().clamp(a, solidEnd);
                if (a > span) {
                  _pencilSpan(tiles, pencilMask, y, span, a, paperRow,
                      sampleX, pigment, skipPainted, pencilAmounts!, pencilColors!);
                }
                span = b;
              }
            }
            if (span < solidEnd) {
              _pencilSpan(tiles, pencilMask, y, span, solidEnd, paperRow,
                  sampleX, pigment, skipPainted, pencilAmounts!, pencilColors!);
            }
            span = solidEnd;
            continue;
          }
          if (alphaBlends != null) {
            _blendInkSpan(tiles, y, span, solidEnd, pigment, coverage, alphaBlends);
            span = solidEnd;
            continue;
          }
          if (mask != null) {
            mask.coverSpan(y, span, solidEnd);
            if (_imageErase == null) {
              span = solidEnd;
              continue;
            }
          }
          var skipFrom = solidEnd, skipTo = solidEnd;
          if (previousSolid != null) {
            final dy = y + .5 - previousSolid.center.dy;
            final square = previousSolid.inner * previousSolid.inner - dy * dy;
            if (square > 0) {
              final half = math.sqrt(square);
              final middle = previousSolid.center.dx - .5;
              skipFrom = (middle - half).ceil().clamp(span, solidEnd);
              skipTo = ((middle + half).floor() + 1).clamp(skipFrom, solidEnd);
            }
          }
          if (pattern != null) {
            if (span < skipFrom) _patternSpan(tiles, y, span, skipFrom, pigment, pattern);
            if (skipTo < solidEnd) _patternSpan(tiles, y, skipTo, solidEnd, pigment, pattern);
          } else {
            if (span < skipFrom) _fillStrokeSpan(tiles, y, span, skipFrom, pigment, null, 1);
            if (skipTo < solidEnd) _fillStrokeSpan(tiles, y, skipTo, solidEnd, pigment, null, 1);
          }
          span = solidEnd;
          continue;
        }
        final key = (y ~/ tileSize) * _stride + span ~/ tileSize;
        final stop = math.min(span < solidStart ? solidStart : rowRight, span + tileSize - span % tileSize);
        final row = (y % tileSize) * tileSize - (span ~/ tileSize) * tileSize;
        var tile = tiles[key];
        if (directErase && mask == null && tile == null) {
          span = stop;
          continue;
        }
        // Read the pre-stroke tile once for a whole run of soft eraser pixels.
        final original = directErase && _strokeBase != null
            ? _strokeBase![key] ?? tile : null;
        final coverageMask = _inkCoverage;
        var painted = coverageMask?[key];
        final base = _strokeBase;
        final emission = _emission;
        var light = emission?[key];
        final inkSource = (wet != null || coverageMask != null || emission != null) && base != null && base.containsKey(key)
            ? base[key] : tile;
        final wetClip = wetReference?.tiles[key];
        final stencilRow = stencil == null ? 0 : (y & (stencil.width - 1)) * stencil.width;
        final early = stencil != null && path!.trackBounds;
        var changed = false;
        for (int x = span; x < stop; x++) {
          if (selection != null && !selection.contains(x, y)) continue;
          final offset = row + x;
          if (early && stencil.samples[stencilRow + (x & (stencil.width - 1))] == 0) continue;
          if (skipPainted && tile?[offset] == pigment) continue;
          if (directErase && mask == null && tile![offset] == 0) continue;
          // A dab can skip geometry where it picks up the same pigment already
          // under the tip. Use the independent pickup for overlapping pixels.
          final picked = pickup?[pickupRow + x];
          final smudged = pickup != null && unrestricted
              ? (tile?[offset] ?? 0)
              : null;
          if (picked != null && picked == smudged) continue;
          final X = x + .5 - center.dx;
          final u = (reflected ? -1 : 1) * (X * cs + Y * sn) / wide,
              v = (Y * cs - X * sn) / minor;
          final lengthSquared = u * u + (oval ? 4 * v * v : v * v);
          // Untextured dabs have full coverage inside this ellipse. Keep the
          // original distance calculation at the rim.
          final d = inkRounding > 0 && inkRounding < 1
              ? _roundedTipDistance(u, v, inkRounding)
              : square
              ? math.max(u.abs(), v.abs())
              : lengthSquared < fullEdgeSquared
              ? 0.0
              : math.sqrt(lengthSquared);
          final edge = _unit((1 - d) * radius + .5);
          if (edge <= 0) continue;
          final old =
              smudged ?? (unrestricted ? (tile?[offset] ?? 0) : read(x, y));
          final documentX = sampleX + x * sampleStep;
          int value;
          if (picked != null) {
            // Mix premultiplied colors so wet pigment can also be lifted off paper.
            final t = smudgeMix * edge * (1 - math.min(1.0, d * d));
            value = _mixPixels(old, picked, t);
            if (layer.photo != null) value = _preserveAlpha(old, value);
          } else {
            var amount = edge * baseOpacity * stampOpacity;
            if (brush != null) {
              if (softInk) {
                const tail = .006737946999085467; // exp(-5), the native soft texture boundary
                amount *= lengthSquared < 1 ? (math.exp(-5 * lengthSquared) - tail) / (1 - tail) : 0;
              } else if (d > hardness && hardness < 1) {
                final feather = ((1 - d) / (1 - hardness)).clamp(0.0, 1.0);
                amount *= libraryPencil
                    ? feather * feather * (3 - 2 * feather)
                    : feather * feather;
              }
              // A larger worker lease can evict blocks. Visit the same
              // journal blocks in the same order even in fixed holes.
              if (!early && stencil != null &&
                  stencil.samples[stencilRow + (x & (stencil.width - 1))] == 0) {
                path!.blockAt(x, y);
                continue;
              }
              final masked = maskFirst
                  ? path.sample(x, y, copy, aids, maskSize, _dabDocumentOrigin)
                  : -1.0;
              if (masked == 0) continue;
              final shapeCoverage = customShape
                  ? brush.shapeAt(reflection.isOdd ? -u : u, reflection >= 2 ? -v : v)
                  : u.abs() > 1 || v.abs() > 1
                  ? 0.0
                  : 1.0;
              if (skipEmptyShape && shapeCoverage == 0) continue;
              var maskAlpha = grainGrid != null
                  ? shapeCoverage == 0
                      ? 0.0
                      : treatment!.combine(shapeCoverage, grainGrid.sample(
                          x - left, treatment.tile.samples, treatment.tile.smooth))
                  : treatment != null
                  ? treatment.apply(shapeCoverage, X * pixelSize, Y * pixelSize,
                      documentX.toDouble(), documentY.toDouble())
                  : grain == null
                  ? shapeCoverage
                  : shapeCoverage *
                        (frame == null
                            ? grain.sample(
                                documentX - grainLeft,
                                documentY - grainTop,
                              )
                            : frame.sample(
                                grain,
                                documentX.toDouble(),
                                documentY.toDouble(),
                              ));
              if(path!=null){
                if (!deferVisit || maskAlpha != 1 || !path.deferOpaque(x, y)) {
                  final coverage = maskFirst
                      ? masked
                      : path.sample(x, y, copy, aids, maskSize, _dabDocumentOrigin);
                  // Flow controls blend influence, including for nonlinear height modes.
                  maskAlpha+=(mixMask(maskAlpha,coverage,brush.combineMode)-maskAlpha)*path.tip.flow;
                }
              }else if(dual!=null){
                final secondaryAlpha=dual.sample((reflected?-1:1)*X*pixelSize,Y*pixelSize,documentX.toDouble(),documentY.toDouble());
                maskAlpha+=(mixMask(maskAlpha,secondaryAlpha,brush.combineMode)-maskAlpha)*dual.strength;
              }
              amount*=wet == null ? maskAlpha : wet.texture(maskAlpha);
              if(wetEdge>0||gradation>0){
                amount*=(1-wetEdge*(1-lengthSquared.clamp(0.0,1.0))*.8)*(1-gradation*(v+1).clamp(0.0,2.0)*.5);
              }
            }
            if (libraryPencil) {
              final col = (documentX * 50 + 25) ~/ 19 & 255;
              final tooth = nativeGraphiteGrain[paperRow + col];
              final coverage = graphiteValley + ((255 - graphiteValley) * tooth + 127) ~/ 255;
              amount *= coverage / 255;
            } else if (inkGraphite) {
              // Native Ink repeats its graphite texture every 48 stroke units.
              final col = (documentX * 256 + 128) ~/ 48 & 255;
              amount *= nativeGraphiteGrain[paperRow + col] / 255;
            } else if (graphite) {
              final grain = ((documentX * 73856093) ^ grainRow) & 255;
              amount *= _pencilGrainCoverage(grain, pressure);
            }
            if (wet != null && amount > 0 && !layer.locked) {
              final contact = inkSource?[offset] ?? 0;
              if (wetReference == null) {
                if (!(_inside || layer.alphaLocked || layer.reference) || contact >>> 24 != 0) {
                  wet.sample(contact, amount);
                }
              } else {
                wet.sample(contact, amount * ((wetClip?[offset] ?? 0) >>> 24) / 255);
              }
            }
            final paint=burnEdge==0?pigment:Sketch.blend(pigment,0xff000000,burnEdge*lengthSquared.clamp(0.0,1.0));
            if (erase) {
              // Pencil grain and dynamics may otherwise exceed the selected cap.
              amount = brush == null ? edge * opacity : math.min(amount, opacity);
              if (!directErase) {
                _eraseAt(x, y, amount, accumulate: accumulateErase);
                continue;
              }
              if (mask != null) {
                mask.deposit(x, y, amount, accumulate: accumulateErase);
                if (_imageErase == null) continue;
              }
              if (old == 0) continue;
              final src = accumulateErase ? old : original?[offset] ?? old;
              final alpha = math.min(old >>> 24,
                  ((src >>> 24) * (1 - amount.clamp(0, 1))).round());
              value = alpha == 0 ? 0 : (old & 0xffffff) | (alpha << 24);
            } else if (emission != null && coverageMask == null) {
              if (amount <= 0) continue;
              // On untouched pixels the layer itself holds the contact.
              // Keep a separate accumulator only over existing pigment.
              final prior = inkSource?[offset] ?? 0;
              if (prior >>> 24 == 0 && unrestricted) {
                value = compositeLinearLight(old, paint, amount, add: false);
              } else {
                light ??= emission[key] = Uint32List(tilePixels);
                final stroke = light[offset] = compositeLinearLight(
                    light[offset], paint, amount, add: false);
                value = compositeLinearLight(_inside ? prior | 0xff000000 : prior,
                    stroke, 1, add: stampMode == LayerBlendMode.add);
              }
            } else if (stampMode != LayerBlendMode.normal && coverageMask==null) {
              value = compositeStampPixel(
                _inside ? old | 0xff000000 : old, paint, amount,
                stampMode, brush!.luminanceBlend,
              );
            } else if (skipPainted && amount >= 1) {
              value = pigment;
            } else if (coverageMask != null) {
              final coverage = (amount.clamp(0, 1) * 255).round();
              if (coverage <= (painted?[offset] ?? 0)) continue;
              painted ??= coverageMask[key] = Uint8List(tilePixels);
              painted[offset] = coverage;
              final source = unrestricted && layer.linkedColor == null && base != null
                  ? (inkSource?[offset] ?? 0) : _beforePixel(x, y, old);
              value = emission != null
                  ? compositeLinearLight(_inside ? source | 0xff000000 : source,
                      paint, coverage/255, add: stampMode == LayerBlendMode.add)
                  : stampMode!=LayerBlendMode.normal
                  ? compositeStampPixel(_inside?source|0xff000000:source,paint,coverage/255,stampMode,brush!.luminanceBlend)
                  : _evenPaint?.over(key, offset, inkSource, paint, coverage, _inside)
                  ?? _inkOver(source, paint, coverage / 255);
            } else if (brush == null && opacity < 1) {
              final target = _inkOver(_beforePixel(x, y, old), color, opacity);
              value = _mixPixels(
                _inside ? old | 0xff000000 : old,
                target,
                amount,
              );
            } else {
              value = _inkOver(old, dynamicStamp ? paint : strokeColor ?? color, amount);
            }
          }
          if (!unrestricted) {
            _write(x, y, value);
          } else if (old != value) {
            if (!changed) {
              tile = _writableStrokeTile(tiles, key, tile);
              changed = true;
            }
            tile![offset] = value;
          }
        }
        if (changed) _touch(key);
        span = stop;
      }
    }
    if (solidInk) {
      _previousSolidDab = (center: center, inner: radius - 1, pigment: pigment, chisel: false, pattern: pattern);
    }
  }

  // Common textured pen path. Keep the exact per-pixel multiply order,
  // including the subpixel rim. No brush-sized bitmap or quantized transform.
  void _imageStamp(
    Map<int, Uint32List> tiles,
    LibraryBrush brush,
    _GrainTreatment? grain,
    Offset center,
    double cs,
    double sn,
    double wide,
    double minor,
    double radius,
    int reflection,
    int left,
    int top,
    int right,
    int bottom,
    double base,
    double opacity,
    double gradation,
    int pigment,
    _PaintReservoir? wet,
    _DabSlice? cursor,
    bool Function()? deadline,
  ) {
    final cx = center.dx, cy = center.dy, stride = _stride;
    final emission = _emission, coverage = _inkCoverage;
    final add = brush.stampBlend == LayerBlendMode.add;
    final baseTiles = wet != null || emission != null || coverage != null
        ? _strokeBase : null;
    final full = base * opacity;
    final image = brush.smoothShape ? brush.shapePixels : null;
    final width = brush.shapeWidth, height = brush.shapeHeight;
    final texture = grain?.tile ?? brush.stampGrain!;
    final samples = texture.samples;
    final smooth = texture.smooth;
    final mask = texture.width - 1;
    final grid = grain != null && (grain.canvas || grain.s == 0) &&
            right - left <= _GrainGrid.limit && bottom - top >= 12
        ? (_grainGrid ??= _GrainGrid())
        : null;
    grid?.prepare(grain!, left, right, cx);
    // Only whole worker impressions can amortize column setup without
    // rebuilding it at every UI deadline. Require enough magnification
    // for at least two destination rows per source row.
    final reuseRows = tiles is _LeasedInk &&
        minor >= height && right - left >= 128 && bottom - top >= 64;
    if ((inkMode == InkMode.throughput || reuseRows) &&
        wet == null && grain != null && grid != null &&
        emission == null && coverage == null &&
        sn == 0 && cs == 1 && image != null && right - left >= 32) {
      var rows = _shapeRows;
      if (rows == null || rows.capacity < right - left) {
        _shapeRows = rows = _ShapeRows(right - left);
      }
      _rowCacheContact = _contactId;
      rows.paint(this, tiles, image, width, height,
          grain, grid, cx, cy, wide, minor, radius, reflection, left, top,
          right, bottom, base, opacity, gradation, pigment, cursor, deadline);
      return;
    }

    // Intersect the rotated source box with each scanline. Keep a
    // one-pixel margin and the original exact transform at the border.
    // Near-axis dabs use the existing bounds to avoid ill-conditioned
    // intersections and unnecessary work on narrow rows.
    final clip = right - left >= 64 && cs.abs() >= .01 && sn.abs() >= .01;
    final visible = cursor?.visible;
    for (int i = cursor?.row ?? top; i < bottom; i++) {
      if (cursor != null && _pauseRow(cursor, i, deadline)) return;
      final y = visible?.row(i) ?? i;
      final dy = y + .5 - cy;
      final ys = dy * sn, yc = dy * cs;
      int begin = left, stop = right;
      if (clip) {
        final ux = cx - .5 - ys / cs, vx = cx - .5 + yc / sn;
        final halfU = wide / cs.abs(), halfV = minor / sn.abs();
        begin = math.max(left, math.max(ux - halfU, vx - halfV).floor() - 1);
        stop = math.min(right, math.min(ux + halfU, vx + halfV).ceil() + 2);
        if (begin >= stop) continue;
      }
      grid?.row(grain!, y, dy);
      final grainRow = (y & mask) * texture.width;
      final row = (y % tileSize) * tileSize;
      final line = (y ~/ tileSize) * stride;
      for (int start = begin; start < stop;) {
        final col = start ~/ tileSize;
        final key = line + col, end = math.min(stop, (col + 1) * tileSize);
        final offset = row - col * tileSize;
        var tile = tiles[key];
        final contact = baseTiles != null && baseTiles.containsKey(key) ? baseTiles[key] : tile;
        var light = emission?[key];
        var painted = coverage?[key];
        bool changed = false;
        for (int x = start; x < end; x++) {
          final j = offset + x;
          final old = tile?[j] ?? 0;
          if (wet == null && emission == null && old == pigment) continue;
          final dx = x + .5 - cx;
          final u = (dx * cs + ys) / wide;
          if (u.abs() > 1) continue;
          final v = (yc - dx * sn) / minor;
          if (v.abs() > 1) continue;
          final sx = reflection.isOdd ? -u : u;
          final sy = reflection >= 2 ? -v : v;
          final shape = image == null
              ? brush.shapeAt(sx, sy)
              : smoothImageAt(image, width, height, sx, sy);
          if (shape == 0) continue;
          final a = grain == null
              ? shape * (samples[grainRow + (x & mask)] / 255)
              : grid == null
              ? grain.apply(shape, dx, dy, x.toDouble(), y.toDouble())
              : grain.combine(shape, grid.sample(x - left, samples, smooth));
          if (a == 0) continue;
          final rim = (1 - math.max(u.abs(), v.abs())) * radius + .5;
          var amount = (rim >= 1 ? full : rim * base * opacity) * (wet == null ? a : wet.texture(a));
          if (gradation > 0) amount *= 1 - gradation * (v + 1) * .5;
          if (amount <= 0) continue;
          wet?.sample(contact?[j] ?? 0, amount);
          final int value;
          if (emission != null) {
            final prior = contact?[j] ?? 0;
            if (prior >>> 24 == 0) {
              value = compositeLinearLight(old, pigment, amount, add: false);
            } else {
              light ??= emission[key] = Uint32List(tilePixels);
              final stroke = light[j] = compositeLinearLight(
                  light[j], pigment, amount, add: false);
              value = compositeLinearLight(prior, stroke, 1, add: add);
            }
          } else if (coverage != null) {
            final level = (_unit(amount) * 255).round();
            if (level <= (painted?[j] ?? 0)) continue;
            painted ??= coverage[key] = Uint8List(tilePixels);
            painted[j] = level;
            value = _sourceOver(contact?[j] ?? 0, pigment, level / 255);
          } else {
            value = _sourceOver(old, pigment, _unit(amount));
          }
          if (old == value) continue;
          if (!changed) {
            tile = _writableStrokeTile(tiles, key, tile);
            changed = true;
          }
          tile![j] = value;
        }
        if (changed) _touch(key);
        start = end;
      }
    }
  }

  // Visit each tile row once, including both antialiased edges. Small
  // contacts use direct blends to avoid clearing a table for a few pixels.
  void _graphiteSpan(Map<int, Uint32List> tiles, int y, int x, int end,
      int startFull, int endFull, int grainRow, double pressure, int pigment,
      Uint32List? blends, Float64List strengths, double cx, double dy, double cs, double sn,
      double wide, double minor, double radius) {
    final tileRow = (y ~/ tileSize) * _stride;
    while (x < end) {
      final key = tileRow + x ~/ tileSize;
      final stop = math.min(end, x + tileSize - x % tileSize);
      var offset = (y % tileSize) * tileSize + x % tileSize;
      final tile = tiles[key];
      Uint32List? writable;
      for (; x < stop; x++, offset++) {
        final old = tile?[offset] ?? 0;
        final grain = ((x * 73856093) ^ grainRow) & 255;
        int value;
        if (x < startFull || x >= endFull) {
          final dx = x + .5 - cx;
          final u = (dx * cs + dy * sn) / wide;
          final v = (dy * cs - dx * sn) / minor;
          final edge = (1 - math.sqrt(u * u + v * v)) * radius + .5;
          if (edge <= 0) continue;
          value = blend(old, pigment,
              math.min(1.0, edge) * _pencilGrainCoverage(grain, pressure));
        } else if (blends == null) {
          value = _sourceOver(old, pigment, strengths[grain]);
        } else {
          // A collision only replaces an entry. Zero results are uncached.
          final index = grain | (((old >>> 24) ^ old) & 15) << 8;
          value = blends[index + 4096];
          if (value == 0 || blends[index] != old) {
            value = _sourceOver(old, pigment, strengths[grain]);
            blends[index] = old;
            blends[index + 4096] = value;
          }
        }
        if (old == value) continue;
        writable ??= _writableStrokeTile(tiles, key, tile);
        writable[offset] = value;
      }
      if (writable != null) _touch(key);
    }
  }

  void _patternSpan(Map<int, Uint32List> tiles, int y, int x, int end,
      int pigment, StampGrainTile pattern) {
    final wrap = pattern.width - 1;
    final row = (y & wrap) * pattern.width;
    final samples = pattern.samples;
    final tileRow = (y ~/ tileSize) * _stride;
    while (x < end) {
      final key = tileRow + x ~/ tileSize;
      final stop = math.min(end, x + tileSize - x % tileSize);
      var offset = (y % tileSize) * tileSize + x % tileSize;
      final tile = tiles[key];
      Uint32List? writable;
      for (; x < stop; x++, offset++) {
        if (samples[row + (x & wrap)] == 0 || tile?[offset] == pigment) continue;
        writable ??= _writableStrokeTile(tiles, key, tile);
        writable[offset] = pigment;
      }
      if (writable != null) _touch(key);
    }
  }

  void _pencilSpan(
    Map<int, Uint32List> tiles,
    Map<int, Uint8List> mask,
    int y, int start, int end, int paperRow, int originX,
    int pigment, bool skipPainted, Uint8List amounts, Uint32List colors,
  ) {
    final base = _strokeBase!;
    for (var x = start; x < end;) {
      final key = (y ~/ tileSize) * _stride + x ~/ tileSize;
      final stop = math.min(end, x + tileSize - x % tileSize);
      var offset = (y % tileSize) * tileSize + x % tileSize;
      var tile = tiles[key];
      // A recorded null means the tile was empty at pen-down.
      final original = base.containsKey(key) ? base[key] : tile;
      var painted = mask[key];
      var changed = false;
      for (; x < stop; x++, offset++) {
        final old = tile?[offset] ?? 0;
        if (skipPainted && old == pigment) continue;
        final col = ((originX + x) * 50 + 25) ~/ 19 & 255;
        final tooth = nativeGraphiteGrain[paperRow + col];
        final amount = amounts[tooth];
        if (amount <= (painted?[offset] ?? 0)) continue;
        painted ??= mask[key] = Uint8List(tilePixels);
        painted[offset] = amount;
        final dst = original?[offset] ?? 0;
        int value;
        if (_evenPaint case final coat?) {
          value = coat.over(key, offset, original, pigment, amount, false);
        } else {
          if (colors[256 + tooth] != dst) {
            colors[256 + tooth] = dst;
            colors[tooth] = blend(dst, pigment, amount / 255);
          }
          value = colors[tooth];
        }
        if (old == value) continue;
        if (!changed) {
          tile = _writableStrokeTile(tiles, key, tile);
          changed = true;
        }
        tile![offset] = value;
      }
      if (changed) _touch(key);
    }
  }

  // An unchanged round nib can reuse the exact falloff at each pixel. Keep
  // only one footprint per stroke and materialize it on the second matching dab.
  static void _roundSmudgeWeights(
    Float64List weights,
    int w,
    int h,
    double cx,
    double cy,
    double radius,
    double cs,
    double sn,
    double mix,
  ) {
    for (int y = 0; y < h; y++) {
      final dy = y + .5 - cy;
      for (int x = 0; x < w; x++) {
        final dx = x + .5 - cx;
        final u = (dx * cs + dy * sn) / radius,
            v = (dy * cs - dx * sn) / radius;
        final d = math.sqrt(u * u + v * v);
        final edge = ((1 - d) * radius + .5).clamp(0.0, 1.0);
        weights[y * w + x] = edge <= 0
            ? -1
            : mix * edge * (1 - math.min(1.0, d * d));
      }
    }
  }

  void _applySmudgeWeights(
    Map<int, Uint32List> tiles,
    Uint32List pickup,
    Float64List weights,
    int left,
    int top,
    int right,
    int bottom,
  ) {
    final w = right - left;
    for (int y = top; y < bottom; y++) {
      final pickupRow = (y - top) * w - left;
      for (int x = left; x < right;) {
        final key = (y ~/ tileSize) * _stride + x ~/ tileSize;
        final stop = math.min(right, x + tileSize - x % tileSize);
        var offset = (y % tileSize) * tileSize + x % tileSize;
        var tile = tiles[key];
        var changed = false;
        for (; x < stop; x++, offset++) {
          final index = pickupRow + x;
          final amount = weights[index];
          if (amount < 0) continue;
          final old = tile?[offset] ?? 0, source = pickup[index];
          if (old == source) continue;
          final value = _mixPixels(old, source, amount);
          if (old == value) continue;
          if (!changed) {
            tile = _writableStrokeTile(tiles, key, tile);
            changed = true;
          }
          tile![offset] = value;
        }
        if (changed) _touch(key);
      }
    }
  }

  Uint32List _pickupPixels(
    Map<int, Uint32List> tiles,
    int left,
    int top,
    int w,
    int h,
  ) {
    final length = w * h;
    final previous = _smudgePickup;
    final reused = previous != null && previous.length >= length;
    final pixels = reused ? previous : (_smudgePickup = Uint32List(length));
    final x0 = math.max(0, left), x1 = math.min(width, left + w);
    final y0 = math.max(0, top), y1 = math.min(height, top + h);
    // Every in-bounds paint span below is overwritten. Only clear reused
    // memory where the pickup falls outside the canvas or crosses a blank tile.
    if (reused &&
        (x0 != left || x1 != left + w || y0 != top || y1 != top + h)) {
      pixels.fillRange(0, length, 0);
    }
    for (int y = y0; y < y1; y++) {
      final row = (y - top) * w - left;
      for (int x = x0; x < x1;) {
        final n = math.min(x1 - x, tileSize - x % tileSize);
        final tile = tiles[(y ~/ tileSize) * _stride + x ~/ tileSize];
        final dst = row + x;
        if (tile != null) {
          pixels.setRange(
            dst,
            dst + n,
            tile,
            (y % tileSize) * tileSize + x % tileSize,
          );
        } else if (reused) {
          pixels.fillRange(dst, dst + n, 0);
        }
        x += n;
      }
    }
    return pixels;
  }

  // The center of a hard round or chisel dab has uniform coverage. Fill those runs in
  // the existing tiles and use the original coverage calculation at the rim.
  void _solidNibDab(
    Offset center,
    double radius,
    double sn,
    double cs,
    int left,
    int top,
    int right,
    int bottom,
    double opacity,
    bool chisel,
  ) {
    final erase = tool == DrawingTool.eraser;
    final mask = erase ? _photoMask : null;
    final maskOnly = mask != null && _imageErase == null;
    final value = erase ? 0 : blend(0, color, opacity);
    final base = opacity < 1 ? _strokeBase : null;
    final tiles = _paintingLayer.tiles;
    final inner = radius - 1, outer = radius + 1;
    // The built-in chisel is a fixed-angle ellipse. Its intersection with
    // each scanline is a shifted interval. Keep the rim calculation exact.
    final aspect = chisel ? .32 : 1.0;
    final minor = radius * aspect;
    final variance = chisel ? sn * sn + aspect * aspect * cs * cs : 1.0;
    final skew = chisel ? sn * cs * (1 - aspect * aspect) / variance : 0.0;
    final scale = aspect / math.sqrt(variance);
    final reusable = !erase && opacity == 1;
    final prior = reusable && _previousSolidDab?.pigment == value &&
            _previousSolidDab?.chisel == chisel && _previousSolidDab?.pattern == null ? _previousSolidDab : null;
    for (int y = top; y < bottom; y++) {
      final dy = y + .5 - center.dy;
      final vertical = dy * dy / variance;
      final middle = center.dx - .5 + skew * dy;
      final outerSquared = outer * outer - vertical;
      if (outerSquared <= 0) continue;
      final outerHalf = scale * math.sqrt(outerSquared);
      final from = math.max(left, (middle - outerHalf).ceil());
      final to = math.min(right, (middle + outerHalf).floor() + 1);
      if (from >= to) continue;

      final innerSquared = inner * inner - vertical;
      final innerHalf = innerSquared > 0 ? scale * math.sqrt(innerSquared) : 0.0;
      final solidFrom = (middle - innerHalf).ceil().clamp(from, to);
      final solidTo = innerSquared > 0
          ? ((middle + innerHalf).floor() + 1).clamp(solidFrom, to)
          : solidFrom;
      mask?.coverSpan(y, solidFrom, solidTo);
      if (!maskOnly) {
        // Only the two exposed intervals need filling. The previous dab
        // already made the overlap opaque, even at changing pressure.
        var skipFrom = solidTo, skipTo = solidTo;
        if (prior != null) {
          final delta = y + .5 - prior.center.dy;
          final remaining = prior.inner * prior.inner - delta * delta / variance;
          if (remaining > 0) {
            final half = scale * math.sqrt(remaining);
            final mid = prior.center.dx - .5 + skew * delta;
            skipFrom = (mid - half).ceil().clamp(solidFrom, solidTo);
            skipTo = ((mid + half).floor() + 1).clamp(skipFrom, solidTo);
          }
        }
        if (solidFrom < skipFrom) {
          _fillStrokeSpan(tiles, y, solidFrom, skipFrom, value, base, opacity);
        }
        if (skipTo < solidTo) {
          _fillStrokeSpan(tiles, y, skipTo, solidTo, value, base, opacity);
        }
      }

      void paintRim(int start, int end) {
        for (int x = start; x < end;) {
          final key = (y ~/ tileSize) * _stride + x ~/ tileSize;
          final stop = math.min(end, x + tileSize - x % tileSize);
          final row = (y % tileSize) * tileSize - (x ~/ tileSize) * tileSize;
          final tile = tiles[key];
          final original = base == null
              ? null
              : (base.containsKey(key) ? base[key] : tile);
          Uint32List? writable;
          for (; x < stop; x++) {
            final offset = row + x;
            final old = tile?[offset] ?? 0;
            if (mask == null && base == null && old == value) continue;
            final dx = x + .5 - center.dx;
            final u = (dx * cs + dy * sn) / radius,
                v = (dy * cs - dx * sn) / minor;
            final edge = ((1 - math.sqrt(u * u + v * v)) * radius + .5).clamp(
              0.0,
              1.0,
            );
            if (edge <= 0) continue;
            final int next;
            if (erase) {
              mask?.deposit(x, y, edge, accumulate: true);
              if (maskOnly) continue;
              final alpha = ((old >>> 24) * (1 - edge)).round();
              next = alpha == 0 ? 0 : (old & 0xffffff) | (alpha << 24);
            } else if (base == null) {
              next = blend(old, color, edge);
            } else {
              next = _mixPixels(
                old,
                blend(original?[offset] ?? 0, color, opacity),
                edge,
              );
            }
            if (old == next) continue;
            writable ??= _writableStrokeTile(tiles, key, tile);
            writable[offset] = next;
          }
          if (writable != null) _touch(key);
        }
      }

      paintRim(from, solidFrom);
      paintRim(solidTo, to);
    }
    if (reusable) {
      _previousSolidDab = (center: center, inner: inner, pigment: value, chisel: chisel, pattern: null);
    }
  }

  // Identical source-over math and ordered pickup. Reuse a blend only
  // for adjacent equal destinations. Pickup still reads each base pixel.
  void _wetCoreSpan(Map<int, Uint32List> tiles, int y, int x, int end,
      _PaintReservoir wet, int pigment, double amount) {
    final base = _strokeBase!;
    var previous = -1, color = 0;
    while (x < end) {
      final key = (y ~/ tileSize) * _stride + x ~/ tileSize;
      final stop = math.min(end, x + tileSize - x % tileSize);
      var tile = tiles[key];
      final source = base.containsKey(key) ? base[key] : tile;
      var i = (y % tileSize) * tileSize + x % tileSize;
      var changed = false;
      for (; x < stop; x++, i++) {
        wet.sample(source?[i] ?? 0, amount);
        final old = tile?[i] ?? 0;
        if (old != previous) {
          previous = old;
          color = blend(old, pigment, amount);
        }
        if (color == old) continue;
        if (!changed) {
          tile = _writableStrokeTile(tiles, key, tile);
          changed = true;
        }
        tile![i] = color;
      }
      if (changed) _touch(key);
    }
  }

  void _blendInkSpan(Map<int, Uint32List> tiles, int y, int x, int end,
      int pigment, double coverage, Uint32List alphaBlends) {
    final row = (y % tileSize) * tileSize, tileRow = (y ~/ tileSize) * _stride;
    while (x < end) {
      final key = tileRow + x ~/ tileSize;
      final start = row + x % tileSize;
      final count = math.min(end - x, tileSize - x % tileSize);
      x += count;
      final tile = tiles[key];
      Uint32List? writable;
      for (var i = start; i < start + count; i++) {
        final old = tile?[i] ?? 0;
        if (old == pigment) continue;
        final alpha = old >>> 24;
        int next;
        if (alpha == 0 || ((old ^ pigment) & 0xffffff) == 0) {
          next = alphaBlends[alpha];
          if (next == 0) alphaBlends[alpha] = next = blend(old, pigment, coverage);
        } else {
          next = blend(old, pigment, coverage);
        }
        if (next == old) continue;
        writable ??= _writableStrokeTile(tiles, key, tile);
        writable[i] = next;
      }
      if (writable != null) _touch(key);
    }
  }

  void _fillStrokeSpan(
    Map<int, Uint32List> tiles,
    int y,
    int x,
    int end,
    int value,
    _TileState? base,
    double opacity,
  ) {
    final tileRow = (y ~/ tileSize) * _stride;
    final rowStart = (y % tileSize) * tileSize;
    while (x < end) {
      final key = tileRow + x ~/ tileSize;
      final start = rowStart + x % tileSize;
      final length = math.min(end - x, tileSize - x % tileSize);
      x += length;
      final tile = tiles[key];
      final stop = start + length;
      final original = base == null
          ? null
          : (base.containsKey(key) ? base[key] : tile);
      if (original != null) {
        // Partial opacity is applied once to the color before the stroke.
        Uint32List? writable;
        for (var i = start; i < stop; i++) {
          final target = blend(original[i], color, opacity);
          if ((tile?[i] ?? 0) == target) continue;
          writable ??= _writableStrokeTile(tiles, key, tile);
          writable[i] = target;
        }
        if (writable != null) _touch(key);
        continue;
      }
      if (tile == null && value == 0) continue;
      var first = start;
      if (tile != null) {
        while (first < stop && tile[first] == value) {
          first++;
        }
      }
      if (first < stop) {
        _writableStrokeTile(tiles, key, tile).fillRange(first, stop, value);
        _touch(key);
      }
    }
  }

  void _eraseAt(int x, int y, double amount, {required bool accumulate}) {
    if (_photoMask case final mask?) {
      mask.deposit(x, y, amount, accumulate: accumulate);
      if (_imageErase == null) return;
    }
    final old = read(x, y);
    final original = accumulate ? old : _beforePixel(x, y, old);
    final alpha = math.min(
      old >>> 24,
      ((original >>> 24) * (1 - amount.clamp(0, 1))).round(),
    );
    _write(
      x,
      y,
      alpha == 0 ? 0 : (old & 0xffffff) | (alpha << 24),
      strokeCoverage: _imageErase == null,
    );
  }

  /// Replace the wet rendered pixels with an editable mask in the original
  /// image's coordinate system, retaining one history step for the gesture.
  Future<bool> finishPhotoEraser() async {
    if (_eraseTargets != null) return _finishMixedErase();
    final photo = _imageErase, documentMask = _photoMask, layerIndex = _active;
    if (photo == null || documentMask == null) return false;
    PhotoMaskCoverage? source;
    try {
      if (_before?.isNotEmpty != true) return false;
      source = sourceMaskFromCanvas(photo, documentMask);
      if (source.keys.isEmpty) return false;
      final next = await photo.editedMask([
        PhotoMaskStroke(const [], 1, false, coverage: source),
      ]);
      if (_photoMask != documentMask) return false;
      return await placePhoto(
        layerIndex,
        next,
        prepareCommit: () {
          if (_photoMask != documentMask) return false;
          cancel(); // Restore the original tiles before placePhoto captures undo.
          return true;
        },
      );
    } finally {
      if (_photoMask == documentMask) cancel();
      source?.dispose();
    }
  }

  void _remember(
    int weight,
    void Function() swap, {
    bool videoEdit = false,
    _RetouchStep? retouch,
    PixelSelection? selectedBefore,
    PixelSelection? selectedAfter,
  }) {
    _strokes = [];
    _artworkRevision++;
    _mediaCoverage = null;
    final edit = _Edit(
      math.max(1, weight),
      swap,
      videoEdit: videoEdit,
      retouch: retouch,
      selectedBefore: selectedBefore,
      selectedAfter: selectedAfter,
    );
    if (_live != null) {
      _live!.edits.add(edit);
      return;
    }
    if (_redo.isNotEmpty) _parkEnding();
    _undo.add(edit);
    _undoWeight += edit.weight;
    _trimHistory();
  }

  void _swapTiles(_Layer layer, _TileState state) =>
      _swapTileMap(layer.tiles, state);

  void _swapTileMap(Map<int, Uint32List> tiles, _TileState state) {
    for (final key in state.keys.toList()) {
      final previous = tiles.remove(key);
      final restore = state[key];
      if (restore != null) tiles[key] = restore;
      state[key] = previous;
      _touch(key);
    }
  }

  static int _mixPixels(int old, int target, double amount) {
    if (amount == 1 || old == target) return target;
    if ((old & target) >>> 24 == 255) {
      // For opaque pixels the alpha factors cancel. Truncating the weight
      // changes each channel by less than 255 / 65536. Use the original
      // calculation below whenever that could change the rounded result.
      const unit = 1 << 16;
      final weight = (amount * unit).toInt();
      int channel(int shift) {
        final start = (old >> shift) & 255, end = (target >> shift) & 255;
        final rounded = start * unit + (end - start) * weight + unit ~/ 2;
        final fraction = rounded & (unit - 1);
        if (fraction < 256 || fraction >= unit - 256) return -1;
        return rounded >> 16;
      }
      final red = channel(16), green = channel(8), blue = channel(0);
      if (red >= 0 && green >= 0 && blue >= 0) {
        return 0xff000000 | (red << 16) | (green << 8) | blue;
      }
    }
    final a = (old >>> 24) * (1 - amount), b = (target >>> 24) * amount;
    final alpha = a + b;
    if (alpha < .5) return 0;
    if (a == 0 || ((old ^ target) & 0x00ffffff) == 0) {
      return (alpha.round() << 24) | (target & 0x00ffffff);
    }
    if (b == 0) return (alpha.round() << 24) | (old & 0x00ffffff);
    final red = (((old >> 16 & 255) * a + (target >> 16 & 255) * b) / alpha)
        .round();
    final green = (((old >> 8 & 255) * a + (target >> 8 & 255) * b) / alpha)
        .round();
    final blue = (((old & 255) * a + (target & 255) * b) / alpha).round();
    return (alpha.round() << 24) | (red << 16) | (green << 8) | blue;
  }

  int _beforePixel(int x, int y, int current) {
    final key = (y ~/ tileSize) * _stride + x ~/ tileSize;
    final before = _strokeBase;
    if (before == null || !before.containsKey(key)) return current;
    return before[key]?[(y % tileSize) * tileSize + x % tileSize] ?? 0;
  }

  void _paintInitialContact(Offset point) {
    final contact = _pendingContact!;
    _pendingContact = null;
    final speed = strokeSpeed;
    strokeSpeed = contact.speed;
    try {
      if (_sweptTip case final tip?) {
        _connectTip(tip, point, point, _pressure, _tilt, first: true);
      } else {
        _dab(point, point, _pressure, _tilt, contact.direction);
      }
    } finally {
      strokeSpeed = speed;
    }
  }

  void _finishPendingMark() {
    if (_last != null && _before != null) {
      if (_pendingContact != null) _paintInitialContact(_last!);
      if (_pendingStamp) {
        final fur = activeBrush?.style == TipStyle.fur;
        _emitStamp(_last!, _pressure, _tilt, fur ? -math.pi / 2 : 0, 0);
      }
    }
    _pendingStamp = false;
    _pendingContact = null;
  }

  bool finish({PixelSelection? selectedBefore, PixelSelection? selectedAfter}) {
    if (hasPendingStamps) resumeStamps();
    cloneStamp._end(commit: true);
    _finishPendingMark();
    _maskPath=null;
    if (_before != null) _evenPaint?.commit(_before!, _paintingLayer.tiles);
    _desk = null;
    if (_capture == null) _closeBubble();
    _glassDepth = null;
    _bubbleOutline = null;
    _filterSums = null;
    _filteredPatches.clear();
    _filterSettings = null;
    _smudgePickup = null;
    _smudgeWeights = null;
    _smudgeFootprint = null;
    _smudgeWeightsReady = false;
    _inkCoverage = null;
    _emission = null;
    _evenPaint = null;
    _graphiteBlends = null;
    _graphiteStrength = null;
    _graphitePressure = -1;
    _fullGraphite = null;
    _previousGraphite = null;
    if (erasingPhoto) {
      cancel();
      return false;
    }
    if (_eraseTargets != null) return _commitMultiErase(const {});
    final retouching = _pushPoint != null || tool.retouches;
    _pushPoint = null;
    _pushBuffer = null;
    _pixelAnchor = null;
    _magnet = null;
    _inside = false;
    _strokeBase = null;
    _referenceTransaction = null;
    _strokeReference = null;
    final capture = _capture;
    if (capture != null && capture.points.isNotEmpty && _last != null) {
      _capture = null;
      cancel();
      return recordStrokeReveal(
        capture.points,
        capture.start,
        capture.end,
        capture.timing,
        diameter: capture.diameters[0],
        diameters: capture.diameters,
      );
    }
    _last = null;
    final before = _before;
    _before = null;
    final gesture = _pendingStroke;
    final previous = _strokes;
    _pendingStroke = null;
    _previewOwner = null;
    if (before == null || before.isEmpty) return false;
    final layer = _layers[_active];
    for (final key in before.keys) {
      final tile = layer.tiles[key];
      if (tile != null && !tile.any((v) => v != 0)) layer.tiles.remove(key);
    }
    if (retouching && layer.activePhoto != null) {
      return _commitRetouch(layer, before);
    }
    _rememberTileChanges(
      layer, before, before.length,
      selectedBefore: selectedBefore,
      selectedAfter: selectedAfter,
    );
    if (gesture != null && before.length <= historyTileBudget) {
      final last = previous.lastOrNull;
      if (last != null && last.revision == artworkRevision - 1) {
        _strokes = previous;
      }
      _strokes.add(gesture..commit(this, before));
      _trimStrokes();
    }
    return true;
  }

  // Keep the live stroke on the ordinary canvas tiles. Only its changed
  // colors are projected into source space, where they follow later poses.
  bool _commitRetouch(_Layer layer, _TileState before) {
    final original = layer.activePhoto!;
    const side = PhotoLayer.patchSize;
    final changes = <int, Uint8List>{};
    final touched = <Rect>[];
    for (final key in before.keys) {
      final tile = layer.tiles[key], old = before[key];
      if (tile == null) continue;
      int left = tileSize, top = tileSize, right = 0, bottom = 0;
      for (int i = 0; i < tilePixels; i++) {
        if (tile[i] == (old?[i] ?? 0)) continue;
        final x = i % tileSize, y = i ~/ tileSize;
        left = math.min(left, x);
        right = math.max(right, x + 1);
        top = math.min(top, y);
        bottom = math.max(bottom, y + 1);
      }
      if (right <= left) continue;
      final x = key % _stride * tileSize, y = key ~/ _stride * tileSize;
      touched.add(Rect.fromLTRB((x + left).toDouble(), (y + top).toDouble(),
          (x + right).toDouble(), (y + bottom).toDouble()));
    }
    visitPhotoPixels(original, touched, (x, y, dx, dy) {
      final key = dy ~/ tileSize * _stride + dx ~/ tileSize;
      final offset = dy % tileSize * tileSize + dx % tileSize;
      final color = layer.tiles[key]![offset];
      if (color == before[key]?[offset] || color >>> 24 == 0) return;
      final index = y ~/ side * original.patchColumns + x ~/ side;
      final bytes = changes.putIfAbsent(index, () {
        final old = original.retouch[index];
        return old == null ? Uint8List(side * side * 4) : Uint8List.fromList(old);
      });
      final i = 4 * (y % side * side + x % side);
      bytes[i] = color >>> 16;
      bytes[i + 1] = color >>> 8;
      bytes[i + 2] = color;
      bytes[i + 3] = 255;
    });
    if (changes.isEmpty) {
      _swapTiles(layer, before);
      return false;
    }
    final next = original.withRetouch(Map.unmodifiable({...original.retouch, ...changes}));
    _rememberRetouch(layer, next, before, changes.length, step: (
      source: original, result: next, pixels: before, geometry: generation,
    ));
    return true;
  }

  void _rememberRetouch(_Layer layer, PhotoLayer next, _TileState before,
      int patches, {_RetouchStep? step}) {
    final id = layer.frameId;
    PhotoLayer? other = layer.photo, pose = layer.photoPoses[id];
    layer.photo = next;
    if (layer.backgroundTiles == null) layer.photoPoses[id] = next;
    _remember(before.length + (patches + 3) ~/ 4, () {
      final frame = _frames.indexWhere((f) => f.id == id);
      if (frame >= 0) selectFrame(frame);
      _swapTiles(layer, before);
      final previous = layer.photo;
      layer.photo = other;
      other = previous;
      if (layer.backgroundTiles == null) {
        final previousPose = layer.photoPoses.remove(id);
        if (pose != null) layer.photoPoses[id] = pose!;
        pose = previousPose;
      }
    }, retouch: step);
  }

  Future<bool> resetPhotoRetouch(int index) async {
    if (!_validLayer(index) || _before != null) return false;
    final layer = _layers[index];
    final photo = photoAtFrame(index, _selectedFrame);
    if (photo == null || photo.retouch.isEmpty || layer.locked ||
        (!mediaDrawingActive && layer.backgroundTiles == null)) return false;

    // Follow this exact photo's stroke chain. Older entries overwrite newer
    // ones for overlapping tiles. Do not rewind unrelated edits or frames.
    final restore = <int, Uint32List?>{};
    var source = photo;
    for (final edit in _undo.reversed) {
      final step = edit.retouch;
      if (step == null || !identical(step.result, source)) continue;
      if (step.geometry != generation) break;
      restore.addAll(step.pixels);
      source = step.source;
      if (source.retouch.isEmpty) break;
    }
    final clean = photo.withRetouch(const {});
    if (source.retouch.isNotEmpty) {
      // History may have expired, or the document was reopened or transformed.
      final indices = photo.retouchTileIndices(width, height, tileSize);
      if (indices == null) {
        final revision = artworkRevision;
        return placePhoto(index, clean, prepareCommit: () =>
            revision == artworkRevision && _before == null && identical(layer.activePhoto, photo));
      }
      final geometry = generation, frame = layer.frameId, revision = artworkRevision;
      final rendered = await clean.render(width, height, tileSize, onlyTiles: indices);
      if (geometry != generation || revision != artworkRevision ||
          _before != null || !_validLayer(index) || !identical(layer, _layers[index]) ||
          layer.frameId != frame || layer.locked || !identical(layer.activePhoto, photo) ||
          (!mediaDrawingActive && layer.backgroundTiles == null)) return false;
      for (final i in indices) {
        restore[i ~/ columns * _stride + i % columns] = rendered[i];
      }
    }
    _swapTiles(layer, restore);
    _rememberRetouch(layer, clean, restore, photo.retouch.length);
    return true;
  }

  void _rememberTileChanges(_Layer layer, _TileState before, int weight, {
    PixelSelection? selectedBefore,
    PixelSelection? selectedAfter,
  }) {
    final id = layer.frameId;
    _remember(
      weight,
      () {
        final frame = _frames.indexWhere((f) => f.id == id);
        if (frame >= 0) selectFrame(frame);
        _swapTiles(layer, before);
      },
      selectedBefore: selectedBefore,
      selectedAfter: selectedAfter,
    );
  }

  void cancel() {
    _slice = null;
    _stampContinuation = null;
    _trailHead = null;
    _maskPath=null;
    cloneStamp._end(commit: false);
    _pendingContact = null;
    _pendingStamp = false;
    _desk = null;
    _pendingStroke = null;
    _previewOwner = null;
    _glassDepth = null;
    _bubbleOutline = null;
    _filterSums = null;
    _filteredPatches.clear();
    _filterSettings = null;
    _smudgePickup = null;
    _smudgeWeights = null;
    _smudgeFootprint = null;
    _smudgeWeightsReady = false;
    _inkCoverage = null;
    _emission = null;
    _evenPaint = null;
    _graphiteBlends = null;
    _graphiteStrength = null;
    _graphitePressure = -1;
    _fullGraphite = null;
    _previousGraphite = null;
    _cancelSelectionPreview();
    _cancelMultiErase();
    if (_imageErase != null) {
      _photoMask?.dispose();
      _photoMask = null;
      _imageErase = null;
    }
    _pushPoint = null;
    _pushBuffer = null;
    _pixelAnchor = null;
    _magnet = null;
    _inside = false;
    _strokeBase = null;
    _referenceTransaction = null;
    _strokeReference = null;
    final before = _before;
    if (before != null) _swapTiles(_layers[_active], before);
    _before = null;
    _last = null;
  }

  void undo() {
    if (hasFloatingMove) {
      cancelFloatingMove();
      return;
    }
    cancel();
    if (canUndo && _redo.isEmpty) _endingPreview = _sampleEnding();
    _undoStep();
  }

  void _undoStep() {
    if (canUndo) {
      final edit = _undo.removeLast();
      _undoWeight -= edit.weight;
      edit.swap();
      _syncVideoCel();
      _mediaCoverage = null;
      _redo.add(edit);
      _strokes = [];
      _artworkRevision++;
      region = edit.selectedBefore;
    }
  }

  void redo() {
    if (hasFloatingMove) {
      cancelFloatingMove();
      return;
    }
    cancel();
    if (canRedo) {
      final edit = _redo.removeLast();
      if (_redo.isEmpty) _endingPreview = null;
      edit.swap();
      _syncVideoCel();
      _mediaCoverage = null;
      _undo.add(edit);
      _undoWeight += edit.weight;
      _strokes = [];
      _artworkRevision++;
      region = edit.selectedAfter;
    }
  }

  List<_Layer> get _selectedLayers => [
    for (final layer in _layers)
      if (identical(layer, _layers[_active]) ||
          _additionalLayers.contains(layer))
        layer,
  ];
  int get selectedLayerCount => _selectedLayers.length;
  bool isLayerSelected(int i) =>
      i == _active || _additionalLayers.contains(_layers[i]);

  bool toggleLayerSelection(int index) {
    if (!_validLayer(index)) return false;
    final target = _layers[index];
    if (index == _active && selectedLayerCount == 1) return false;
    cancel();
    if (index == _active) {
      final next = _layers.firstWhere((l) => _additionalLayers.contains(l));
      _additionalLayers.remove(next);
      _active = _layers.indexOf(next);
    } else if (!_additionalLayers.remove(target)) {
      _additionalLayers.add(target);
    }
    return true;
  }

  bool selectLayer(int index) {
    if (!_validLayer(index) || index == _active && _additionalLayers.isEmpty)
      return false;
    cancel();
    selection = null;
    _additionalLayers.clear();
    _active = index;
    return true;
  }

  bool toggleLayerGroupSelection(int index) {
    if (!_validLayer(index)) return false;
    final group = _layers[index].group;
    if (group == null) return false;
    final members = _layers.where((layer) => layer.group == group);
    final selected = _selectedLayers.toSet();
    if (selected.containsAll(members)) {
      selected.removeAll(members);
      if (selected.isEmpty) return false;
    } else {
      selected.addAll(members);
    }
    cancel();
    if (!selected.contains(_layers[_active])) {
      _active = _layers.indexOf(selected.first);
    }
    selected.remove(_layers[_active]);
    _additionalLayers
      ..clear()
      ..addAll(selected);
    return true;
  }

  bool selectLayerGroup(int index) {
    if (!_validLayer(index)) return false;
    final group = _layers[index].groupId;
    if (group == null) return false;
    final members = _layers.where((layer) => layer.groupId == group).toList();
    final primary = members.contains(_layers[_active])
        ? _layers[_active]
        : members.last;
    if (identical(primary, _layers[_active]) &&
        _additionalLayers.length == members.length - 1 &&
        _additionalLayers.every(members.contains)) {
      return false;
    }
    cancel();
    _active = _layers.indexOf(primary);
    _additionalLayers
      ..clear()
      ..addAll(members.where((layer) => !identical(layer, primary)));
    return true;
  }

  bool addLayer() {
    if (layerCount >= maxLayers) return false;
    return _insertLayer(_newPaintLayer());
  }

  _Layer _newPaintLayer() {
    var number = layerCount + 1;
    while (_layers.any((layer) => layer.name == 'Layer $number')) {
      number++;
    }
    return _Layer(name: 'Layer $number');
  }

  bool _insertLayer(
    _Layer layer, {
    void Function(bool added)? onToggle,
    int extraHistoryTiles = 0,
  }) {
    layer.group = _layers[_active].group;
    return _insertLayers(
      [layer],
      _active + 1,
      0,
      onToggle: onToggle,
      extraHistoryTiles: extraHistoryTiles,
    );
  }

  bool _insertLayers(
    List<_Layer> added,
    int index,
    int primary, {
    void Function(bool added)? onToggle,
    int extraHistoryTiles = 0,
  }) {
    if (added.isEmpty || layerCount + added.length > maxLayers) return false;
    cancel();
    selection = null;
    final prior = _layers[_active], previousSelection = _selectedLayers;
    final allocated = List.of(_layers);
    for (final layer in added) {
      if (layer.id.isEmpty) layer.id = _unusedLayerId(allocated);
      allocated.add(layer);
    }
    void toggle() {
      _additionalLayers.clear();
      if (_layers.contains(added.first)) {
        _layers.removeWhere(added.contains);
        _active = _layers.indexOf(prior);
        _additionalLayers.addAll(previousSelection.where((l) => l != prior));
      } else {
        for (final layer in added) layer.frameId = frameId(_selectedFrame);
        _layers.insertAll(index, added);
        _active = index + primary;
        _additionalLayers.addAll(added.where((l) => l != added[primary]));
      }
      onToggle?.call(_layers.contains(added.first));
      added.forEach(_touchLayerAppearance);
    }

    toggle();
    _remember(
      added.fold<int>(extraHistoryTiles, (sum, l) => sum + l.tiles.length),
      toggle,
    );
    return true;
  }

  bool duplicateLayer(int index) {
    if (!_validLayer(index)) return false;
    final originals = isLayerSelected(index)
        ? _selectedLayers
        : [_layers[index]];
    if (layerCount + originals.length > maxLayers) return false;
    cancel();
    final allocated = List.of(_layers),
        copies = <_Layer>[],
        ids = <String, String>{};
    for (final source in originals) {
      final copy = _copyLayer(source)..id = _unusedLayerId(allocated);
      allocated.add(copy);
      copies.add(copy);
      ids[source.id] = copy.id;
    }
    final groupIds = <String, _LayerGroup>{},
        occupied = _layers.map((l) => l.groupId).toSet();
    for (final copy in copies) {
      copy.clipSourceId = ids[copy.clipSourceId] ?? copy.clipSourceId;
      copy.filterSourceId = ids[copy.filterSourceId] ?? copy.filterSourceId;
      if (copy.colorize case final mask?) {
        copy.colorize = ColorizeInputs.fromMetadata({
          ...mask.metadata,
          'lineArtId': ids[mask.lineArtId] ?? mask.lineArtId,
          'hintsId': ids[mask.hintsId] ?? mask.hintsId,
        });
      }
      final group = copy.groupId;
      if (copies.length == 1) copy.group = originals.single.group;
      if (group != null && copies.length > 1) {
        if (originals.where((l) => l.groupId == group).length < 2) {
          copy.group = null;
        } else {
          copy.group = groupIds.putIfAbsent(group, () {
            var n = 1;
            while (!occupied.add('group-$n')) n++;
            return _LayerGroup('group-$n', visible: copy.group!.visible, opacity: copy.group!.opacity);
          });
        }
      }
    }
    var insert = _layers.indexOf(originals.last) + 1;
    if (copies.length > 1 && originals.last.groupId != null) {
      while (insert < layerCount &&
          _layers[insert].groupId == originals.last.groupId)
        insert++;
    }
    return _insertLayers(
      copies,
      insert,
      originals.indexOf(_layers[_active]).clamp(0, originals.length - 1),
    );
  }

  _Layer _copyLayer(_Layer source) {
    final copy = _Layer()
      ..restoreMetadata(source.metadata(), photoBytes: source.photo?.original);
    copy.part = null;
    copy.locked = false;
    copy.reference = false;
    copy.name = '${source.name} copy';
    copy.frameId = source.frameId;
    for (final cel in source.cels.entries) {
      if (source.backgroundTiles != null || cel.key != source.frameId)
        copy.cels[cel.key] = CelTiles.snapshotOf(cel.value);
    }
    // The painting engine replaces a committed tile before mutating it.
    // Copy buffers here as independent imported/duplicate layers can outlive history.
    final active = source.existingTiles;
    if (active is CelTiles && source.backgroundTiles == null) {
      copy.cels[source.frameId] = active.snapshot(copyEditedPixels: true);
    } else {
      for (final entry in active.entries) {
        copy.tiles[entry.key] = Uint32List.fromList(entry.value);
      }
    }
    return copy;
  }

  bool canDeleteLayer(int index) =>
      layerCount > 1 && _validLayer(index) &&
      (isLayerSelected(index)
          ? _selectedLayers.every((layer) => !layer.userLocked)
          : !_layers[index].userLocked);

  bool deleteLayer(int index) {
    if (!canDeleteLayer(index)) return false;
    cancel();
    final before = region;
    final original = List.of(_layers);
    final prior = _layers[_active], previousSelection = _selectedLayers;
    final deleted = isLayerSelected(index) ? previousSelection : [_layers[index]];
    final ids = deleted.map((l) => l.id).toSet();
    final remaining = original.where((l) => !ids.contains(l.id)).toList();
    // A selected folder may cover the entire drawing. Leave a fresh paint
    // layer so the document stays drawable and undo owns all originals.
    if (remaining.isEmpty) {
      remaining.add(_Layer(name: 'Layer 1')..id = _unusedLayerId(original));
    }
    final next = remaining.contains(prior)
        ? prior
        : remaining[original.take(_active).where(remaining.contains).length
            .clamp(0, remaining.length - 1)];
    final clips = <_Layer, String>{}, filters = <_Layer, String>{};
    final masks = <_Layer, ColorizeInputs>{};
    final singletons = <_Layer, (_LayerGroup, bool, double)>{};
    for (final layer in remaining) {
      if (ids.contains(layer.clipSourceId)) clips[layer] = layer.clipSourceId!;
      if (ids.contains(layer.filterSourceId)) filters[layer] = layer.filterSourceId!;
      final mask = layer.colorize;
      if (mask != null && (ids.contains(mask.lineArtId) || ids.contains(mask.hintsId))) {
        masks[layer] = mask;
      }
      final group = layer.group;
      if (group != null && deleted.any((l) => l.group == group) &&
          !remaining.any((l) => l != layer && l.group == group)) {
        singletons[layer] = (group, layer.visible, layer.opacity);
      }
    }

    var undo = false;
    void toggle() {
      _touchDisplay();
      _layers
        ..clear()
        ..addAll(undo ? original : remaining);
      for (final layer in _layers) {
        layer.frameId = frameId(_selectedFrame);
      }
      clips.forEach((l, id) => l.clipSourceId = undo ? id : null);
      filters.forEach((l, id) => l.filterSourceId = undo ? id : null);
      masks.forEach((l, mask) => l.colorize = undo ? mask : null);
      singletons.forEach((layer, state) {
        final (group, visible, opacity) = state;
        layer.group = undo ? group : null;
        layer.visible = visible && (undo || group.visible);
        layer.opacity = undo ? opacity : opacity * group.opacity;
      });
      final active = undo ? prior : next;
      _active = _layers.indexOf(active);
      _additionalLayers
        ..clear()
        ..addAll(previousSelection.where((l) => l != active && _layers.contains(l)));
      undo = !undo;
      _touchDisplay();
    }

    // Shared cel buffers and photo sources are only charged once.
    final buffers = Set<TypedData>.identity();
    for (final layer in deleted) {
      for (final cel in layer.paintStores) {
        buffers.addAll(cel is CelTiles ? cel.retainedData : cel.values);
      }
      if (layer.photo case final photo?) buffers.add(photo.original);
      for (final pose in layer.photoPoses.values) { buffers.add(pose.original); }
    }
    final bytes = buffers.fold<int>(0, (sum, buffer) => sum + buffer.lengthInBytes);
    const tileBytes = tilePixels * 4;
    selection = null;
    toggle();
    _remember((bytes + tileBytes - 1) ~/ tileBytes, toggle, selectedBefore: before);
    return true;
  }

  bool canMergeLayerDown(int index) =>
      index > 0 &&
      _validLayer(index) &&
      !hasAnimationTimeline &&
      _layers[index].vectorSource == null &&
      !_layers[index - 1].locked;

  /// Flatten the two layers into the lower layer's slot on a still drawing.
  bool mergeLayerDown(int index) {
    if (!canMergeLayerDown(index)) return false;
    return _mergeLayers([_layers[index - 1], _layers[index]]);
  }

  bool get canMergeSelectedLayers =>
      _additionalLayers.isNotEmpty &&
      _selectedLayers.every((layer) => !layer.locked);

  bool mergeSelectedLayers() {
    if (!canMergeSelectedLayers) return false;
    return _mergeLayers(_selectedLayers);
  }

  bool _mergeLayers(List<_Layer> sources) {
    cancel();
    final plan = _planMerge(sources, compact: false);
    final flattened = plan.flattened;
    for (final entry in plan.keysByFrame.entries) {
      for (final key in entry.value) {
        final output = _mergedTile(plan, entry.key, key);
        if (output == null) continue;
        final dest = flattened.backgroundTiles ??
            flattened.cels.putIfAbsent(entry.key, () => {});
        dest[key] = output;
      }
    }
    return _installMerge(plan, plan.weight);
  }

  // Build both variants in paint order and use the same clipping, group
  // opacity, hidden paint and per-frame rules for every output tile.
  _MergePlan _planMerge(List<_Layer> sources, {required bool compact}) {
    final lower = sources.first;
    final original = List.of(_layers);
    final remaining = original.where((l) => !sources.contains(l)).toList();
    final group = lower.group;
    final local = group != null && sources.every((l) => l.group == group) &&
        remaining.any((l) => l.group == group);
    final flattened = _Layer(name: lower.name)
      ..id = lower.id
      ..frameId = lower.frameId
      ..group = local ? group : null
      ..visible = sources.any((l) => local ? l.visible : l.shown)
      ..alphaLocked = lower.alphaLocked
      ..reference = sources.any((l) => l.reference);
    final removed = sources.skip(1).map((l) => l.id).toSet();
    if (_videoEdit?.clips.any((clip) => removed.contains(clip.abovePaintLayer)) == true) {
      throw const FormatException('Move video overlays off the selected layers before merging.');
    }

    // A shared background clipped to an animated cel also varies by frame.
    bool constantAcrossFrames(_Layer layer) {
      while (layer.backgroundTiles != null) {
        final source = layer.clipSourceId;
        if (source == null) return true;
        layer = _layers.firstWhere((l) => l.id == source);
      }
      return false;
    }
    final shared = sources.every(constantAcrossFrames);
    if (shared) flattened.backgroundTiles = {};
    final frames = shared ? [lower.frameId] : _frames.map((f) => f.id);
    final budget = compact ? null : undoBudgetTiles;
    const bytes = tilePixels * 4;
    final images = Set<Uint8List>.identity();
    var weight = 0;
    for (final layer in sources) {
      for (final tiles in layer.paintStores) {
        weight += tiles.length;
      }
      if (layer.photo case final photo?) images.add(photo.original);
      for (final pose in layer.photoPoses.values) {
        images.add(pose.original);
      }
    }
    for (final image in images) {
      weight += (image.length + bytes - 1) ~/ bytes;
    }
    // Check the whole animation before allocating any output tiles.
    final keysByFrame = <String, Set<int>>{};
    for (final frame in frames) {
      final keys = <int>{
        for (final layer in sources)
          ...?(layer.backgroundTiles ?? layer.cels[frame])?.keys,
      };
      weight += keys.length;
      if (budget != null && weight > budget) {
        throw const MergeNeedsStorage();
      }
      if (keys.isNotEmpty) keysByFrame[frame] = keys;
    }
    return (sources: sources, original: original, remaining: remaining,
      flattened: flattened, local: local, removed: removed,
      keysByFrame: keysByFrame, weight: weight);
  }

  Uint32List? _mergedTile(_MergePlan plan, String frame, int key, [Uint32List? workspace]) {
    final local = plan.local, flattened = plan.flattened;
    final sources = plan.sources;
    final output = workspace ?? Uint32List(tilePixels);
    workspace?.fillRange(0, tilePixels, 0);
    for (final layer in sources) {
      final opacity = local ? layer.opacity : layer.strength;
      // An entirely hidden selection stays hidden, with recoverable paint.
      final visible = local ? layer.visible : layer.shown;
      final photo = layer.backgroundTiles != null
          ? layer.photo : layer.photoPoses[frame] ?? layer.photo;
      if ((!visible && flattened.visible) || opacity <= 0 ||
          photo?.coverageOnly == true) {
        continue;
      }
      final tile = _framePreviewTile(layer, frame, key);
      if (tile == null) continue;
      final masks = layer.clipSourceId == null
          ? null : _maskTiles(layer, key, frame: frame);
      if (layer.clipSourceId != null && masks == null) continue;
      for (var pixel = 0; pixel < tilePixels; pixel++) {
        final source = layer.paintPixel(tile[pixel]);
        if (source >>> 24 != 0) {
          output[pixel] = _composite(
            layer, output[pixel], source, pixel, masks,
            opacityOverride: opacity,
          );
        }
      }
    }
    return output.any((pixel) => pixel >>> 24 != 0) ? output : null;
  }

  bool _installMerge(_MergePlan plan, int weight, {_MergeStorage? compact}) {
    final sources = plan.sources, original = plan.original;
    final lower = sources.first, group = lower.group;
    final local = plan.local, remaining = plan.remaining;
    final flattened = plan.flattened, removed = plan.removed;
    var at = original.indexOf(lower);
    // Keep an unrelated result outside a partially selected folder.
    if (!local && group != null && at < remaining.length && remaining[at].group == group) {
      while (at > 0 && remaining[at - 1].group == group) {
        at--;
      }
    }
    final merged = List.of(remaining)..insert(at, flattened);
    final prior = _layers[_active], previousSelection = _selectedLayers;
    final before = region;
    final clips = {for (final l in remaining) if (removed.contains(l.clipSourceId)) l: l.clipSourceId};
    final filters = {for (final l in remaining) if (removed.contains(l.filterSourceId)) l: l.filterSourceId};
    final masks = <_Layer, ColorizeInputs>{};
    final singletons = <_Layer, (_LayerGroup, bool, double)>{};
    for (final layer in remaining) {
      final mask = layer.colorize;
      if (mask != null && (removed.contains(mask.lineArtId) || removed.contains(mask.hintsId))) {
        masks[layer] = mask;
      }
      final folder = layer.group;
      if (folder != null && sources.any((l) => l.group == folder) &&
          !merged.any((l) => l != layer && l.group == folder)) {
        singletons[layer] = (folder, layer.visible, layer.opacity);
      }
    }
    void toggle() {
      _touchDisplay();
      final undo = _layers.contains(flattened);
      compact?.switchTo(undo);
      _layers
        ..clear()
        ..addAll(undo ? original : merged);
      for (final layer in _layers) {
        layer.frameId = frameId(_selectedFrame);
      }
      clips.forEach((l, id) => l.clipSourceId = undo ? id : flattened.id);
      filters.forEach((l, id) => l.filterSourceId = undo ? id : flattened.id);
      masks.forEach((l, mask) {
        final line = removed.contains(mask.lineArtId) ? flattened.id : mask.lineArtId;
        final hints = removed.contains(mask.hintsId) ? flattened.id : mask.hintsId;
        l.colorize = undo ? mask : line == hints ? null : ColorizeInputs.fromMetadata({
          ...mask.metadata, 'lineArtId': line, 'hintsId': hints,
        });
      });
      singletons.forEach((l, state) {
        final (folder, visible, opacity) = state;
        l.group = undo ? folder : null;
        l.visible = visible && (undo || folder.visible);
        l.opacity = undo ? opacity : opacity * folder.opacity;
      });
      _additionalLayers.clear();
      if (undo) {
        _active = _layers.indexOf(prior);
        _additionalLayers.addAll(previousSelection.where((l) => l != prior));
      } else {
        _active = at;
      }
      _touchDisplay();
    }

    selection = null;
    toggle();
    _remember(weight, toggle, selectedBefore: before);
    return true;
  }

  bool moveLayer(int from, int to) {
    if (!_validLayer(from) || !_validLayer(to) || from == to) return false;
    final order = List.of(_layers);
    final layer = order.removeAt(from);
    order.insert(to, layer);
    final groups = {for (final l in _layers) l: l.groupId};
    final below = to > 0 ? order[to - 1].groupId : null;
    final above = to + 1 < order.length ? order[to + 1].groupId : null;
    if (layer.groupId != null &&
        (layer.groupId == below || layer.groupId == above)) {
      // Remain in the group when reordered among its members.
    } else {
      groups[layer] = below == above ? below : null;
    }
    for (final l in order) {
      final group = groups[l];
      if (group != null &&
          !order.any((other) => other != l && groups[other] == group))
        groups[l] = null;
    }
    return _reorder(order, groups);
  }

  List<_Layer>? _dropPreviewOrder;
  _Layer? _dropPreviewSource;
  var _dropAppearance = <_Layer, ({bool visible, double opacity})>{};

  bool _previewBlock = false;

  /// A selected row lifts the entire selection. A heading only does so
  /// when every member is selected, otherwise it lifts just that folder.
  ({Set<String> ids, Set<String> folders}) layerDragSet(
    int from, {bool wholeGroup = false}
  ) {
    final source = _layers[from];
    final selected = _selectedLayers;
    final folder = wholeGroup && source.group != null
        ? _layers.where((l) => l.group == source.group).toList()
        : [source];
    final moving = folder.every(selected.contains) ? selected : folder;
    final ids = moving.map((l) => l.id).toSet();
    final folders = moving.map((l) => l.groupId).whereType<String>().toSet();
    for (final layer in _layers) {
      if (!ids.contains(layer.id)) folders.remove(layer.groupId);
    }
    return (ids: ids, folders: folders);
  }

  bool previewLayerDrop(
    int from,
    int to, {
    required bool above,
    required bool group,
    bool wholeGroup = false,
    bool inside = false,
  }) {
    final plan = _planLayerDrop(
      from,
      to,
      above: above,
      group: group,
      wholeGroup: wholeGroup,
      inside: inside,
    );
    if (plan == null) return clearLayerDropPreview();
    final order = plan.$1;
    // Joining a group can change appearance even without a change of order.
    // Leaving a pair can also dissolve the remaining member's group.
    final appearance = <_Layer, ({bool visible, double opacity})>{};
    for (final layer in order) {
      final id = plan.$2[layer];
      if (id == layer.groupId) continue;
      final destination = id == null ? null : _layers[to].group;
      final visible = layer.visible && (destination?.visible ?? true);
      final opacity = layer.opacity * (destination?.opacity ?? 1);
      if (visible != layer.shown || opacity != layer.strength) {
        appearance[layer] = (visible: visible, opacity: opacity);
      }
    }
    if (listEquals(_dropPreviewOrder ?? _layers, order) &&
        mapEquals(_dropAppearance, appearance))
      return false;
    _previewBlock = wholeGroup || (isLayerSelected(from) && selectedLayerCount > 1);
    _dropPreviewSource = _layers[from];
    _dropPreviewOrder = order;
    _invalidateLayerDrop(appearance);
    return true;
  }

  void _invalidateLayerDrop(
    Map<_Layer, ({bool visible, double opacity})> next,
  ) {
    final changed = _dropAppearance.isNotEmpty || next.isNotEmpty;
    _dropAppearance = next;
    // A media overlay can extend beyond the paint of the row it follows.
    if (_previewBlock || changed || previewMediaAbove.isNotEmpty) {
      _touchDisplay();
    } else {
      _touchLayerAppearance(_dropPreviewSource!, preview: true);
    }
  }

  bool clearLayerDropPreview() {
    if (_dropPreviewOrder == null) return false;
    _dropPreviewOrder = null;
    _invalidateLayerDrop({});
    _dropPreviewSource = null;
    return true;
  }

  bool dropLayer(
    int from,
    int to, {
    required bool above,
    required bool group,
    bool wholeGroup = false,
    bool inside = false,
  }) {
    clearLayerDropPreview();
    final plan = _planLayerDrop(
      from,
      to,
      above: above,
      group: group,
      wholeGroup: wholeGroup,
      inside: inside,
    );
    return plan != null && _reorder(plan.$1, plan.$2);
  }

  (List<_Layer>, Map<_Layer, String?>)? _planLayerDrop(
    int from,
    int to, {
    required bool above,
    required bool group,
    bool wholeGroup = false,
    bool inside = false,
  }) {
    if (!_validLayer(from) ||
        !_validLayer(to) ||
        (from == to && _layers[from].groupId == null))
      return null;
    final source = _layers[from], target = _layers[to];
    if (wholeGroup && source.group == null) return null;
    final drag = layerDragSet(from, wholeGroup: wholeGroup);
    final moving = _layers.where((l) => drag.ids.contains(l.id)).toList();
    // Groups cannot nest. A block containing a complete folder may
    // reorder past other folders but must keep each folder intact.
    if (drag.folders.isNotEmpty && (group || inside)) return null;
    if (drag.ids.contains(target.id) && (group || moving.length > 1)) return null;
    final groups = {for (final layer in _layers) layer: layer.groupId};
    final targetGroup = target.groupId;
    if (group && targetGroup != null && moving.every((l) => l.groupId == targetGroup)) {
      return null;
    }
    final order = List.of(_layers);
    // Resolve the slot before removal so a member can exit its own folder
    // without changing its visual position.
    var anchor = to;
    if (!inside && targetGroup != null) {
      anchor = above || group
          ? order.lastIndexWhere((layer) => layer.groupId == targetGroup)
          : order.indexWhere((layer) => layer.groupId == targetGroup);
    }
    var slot = anchor + (above || group ? 1 : 0);
    final destination = group ? targetGroup ?? _unusedGroupId()
        : inside ? targetGroup : null;
    if (group) groups[target] = destination;
    for (final layer in moving) {
      if (!drag.folders.contains(layer.groupId)) groups[layer] = destination;
    }
    slot -= order.take(slot).where(moving.contains).length;
    order.removeWhere(moving.contains);
    order.insertAll(slot, moving);
    final counts = <String, int>{};
    for (final id in groups.values.whereType<String>()) {
      counts.update(id, (count) => count + 1, ifAbsent: () => 1);
    }
    groups.updateAll((_, id) => counts[id] == 1 ? null : id);
    if (listEquals(order, _layers) && order.every((l) => groups[l] == l.groupId)) {
      return null;
    }
    return (order, groups);
  }

  /// Reorder whole groups while keeping their members contiguous.
  bool arrangeLayers(List<int> indices) {
    if (indices.length != layerCount || indices.toSet().length != layerCount ||
        !indices.every(_validLayer)) return false;
    final order = indices.map((i) => _layers[i]).toList();
    if (listEquals(order, _layers)) return false;
    final seen = <String>{};
    String? previous;
    for (final layer in order) {
      final id = layer.groupId;
      if (id != null && id != previous && !seen.add(id)) return false;
      previous = id;
    }
    return _reorder(order, {for (final l in _layers) l: l.groupId});
  }

  bool moveGroup(int index, int direction) {
    if (!_validLayer(index) || (direction != 1 && direction != -1))
      return false;
    final id = _layers[index].groupId;
    if (id == null) return false;
    final first = _layers.indexWhere((l) => l.groupId == id);
    final end = _layers.lastIndexWhere((l) => l.groupId == id) + 1;
    if ((direction < 0 && first == 0) || (direction > 0 && end == layerCount))
      return false;
    final adjacent = _layers[direction > 0 ? end : first - 1].groupId;
    final order = List.of(_layers);
    final moving = order.sublist(first, end);
    order.removeRange(first, end);
    int at = direction > 0 ? first + 1 : first - 1;
    if (adjacent != null) {
      at = direction > 0
          ? order.lastIndexWhere((l) => l.groupId == adjacent) + 1
          : order.indexWhere((l) => l.groupId == adjacent);
    }
    order.insertAll(at, moving);
    return _reorder(order, {for (final l in _layers) l: l.groupId});
  }

  // Resolve IDs once so undo restores the original group and its controls.
  void Function() _groupSwap(Map<_Layer, String?> ids) {
    final groups = {for (final l in _layers) if (l.group != null) l.groupId!: l.group!};
    final changes = <_Layer, _LayerGroup?>{};
    ids.forEach((layer, id) {
      if (id != layer.groupId) {
        changes[layer] = id == null ? null : groups.putIfAbsent(id, () => _LayerGroup(id));
      }
    });
    return () {
      for (final layer in changes.keys) {
        final previous = layer.group;
        layer.group = changes[layer];
        changes[layer] = previous;
      }
    };
  }

  bool _reorder(List<_Layer> order, Map<_Layer, String?> groups) {
    final swapGroups = _groupSwap(groups);
    cancel();
    selection = null;
    void swap() {
      final selected = _layers[_active], oldOrder = List.of(_layers);
      _layers
        ..clear()
        ..addAll(order);
      order = oldOrder;
      swapGroups();
      _touchDisplay();
      _active = _layers.indexOf(selected);
    }

    swap();
    _remember(1, swap);
    return true;
  }

  static String _unusedLayerId(List<_Layer> layers) {
    var n = layers.length + 1;
    while (layers.any((l) => l.id == n.toString())) {
      n++;
    }
    return n.toString();
  }

  static void _prepareLayerLinks(List<_Layer> layers) {
    final groups = <String, _LayerGroup>{};
    for (final layer in layers) {
      final group = layer.group;
      if (group != null) layer.group = groups.putIfAbsent(group.id, () => group);
      if (layer.id.isEmpty) layer.id = _unusedLayerId(layers);
    }
    final byId = {for (final layer in layers) layer.id: layer};
    if (byId.length != layers.length)
      throw const FormatException('Duplicate layer ID');
    for (final layer in layers) {
      final seen = {layer.id};
      var source = layer.clipSourceId;
      while (source != null) {
        if (!seen.add(source) || !byId.containsKey(source))
          throw const FormatException('Invalid layer clip');
        source = byId[source]!.clipSourceId;
      }
    }
  }

  int? layerClip(int i) {
    final id = _layers[i].clipSourceId;
    return id == null ? null : _layers.indexWhere((l) => l.id == id);
  }

  bool canClipLayer(int i, int source) {
    if (!_validLayer(i) || !_validLayer(source)) return false;
    final seen = {i};
    int? at = source;
    while (at != null) {
      if (at < 0 || !seen.add(at)) return false;
      at = layerClip(at);
    }
    return true;
  }

  bool setLayerClip(int i, int? source) {
    if (!_validLayer(i) || (source != null && !canClipLayer(i, source)))
      return false;
    final next = source == null ? null : _layers[source].id;
    return _changeLayer<String?>(
      i,
      next,
      (l) => l.clipSourceId,
      (l, v) => l.clipSourceId = v,
      redraw: true,
    );
  }

  String? layerGroup(int i) => _layers[i].groupId;
  String _unusedGroupId() {
    var n = 1;
    while (_layers.any((l) => l.groupId == 'group-$n')) {
      n++;
    }
    return 'group-$n';
  }

  bool setLayerGroup(int i, String? id) =>
      _validLayer(i) && layerGroup(i) != id && _swapGroups({_layers[i]: id});

  bool get canGroupSelection {
    if (_additionalLayers.isEmpty) return false;
    final selected = _selectedLayers;
    if (selected.length < 2) return false;
    final group = selected.first.group;
    return group == null || selected.any((l) => l.group != group) ||
        _layers.any((l) => l.group == group && !selected.contains(l));
  }

  bool groupSelectedLayers() {
    if (!canGroupSelection) return false;
    final selected = _selectedLayers;
    final rest = _layers.where((l) => !selected.contains(l)).toList();
    // Gather at the top selected row without splitting a remaining group.
    var at = _layers.indexOf(selected.last) + 1 - selected.length;
    final anchor = selected.last.group;
    while (anchor != null && at < rest.length && rest[at].group == anchor) {
      at++;
    }
    final id = _unusedGroupId();
    final groups = {for (final l in rest) l: l.groupId};
    for (final l in rest) {
      if (l.group != null && !rest.any((other) => other != l && other.group == l.group)) {
        groups[l] = null;
      }
    }
    for (final l in selected) {
      groups[l] = id;
    }
    return _reorder(rest..insertAll(at, selected), groups);
  }

  bool isGroupVisible(int index) => _layers[index].group?.visible ?? true;
  double groupOpacity(int index) => _layers[index].group?.opacity ?? 1;
  double effectiveLayerOpacity(int index) => _layers[index].strength;

  bool setGroupAppearance(int index, {bool? visible, double? opacity}) {
    if (!_validLayer(index) || opacity?.isFinite == false) return false;
    final group = _layers[index].group;
    if (group == null) return false;
    var next = (visible ?? group.visible, opacity?.clamp(0.0, 1.0) ?? group.opacity);
    if (next == (group.visible, group.opacity)) return false;
    cancel();
    void swap() {
      final previous = (group.visible, group.opacity);
      group.visible = next.$1;
      group.opacity = next.$2;
      next = previous;
      _touchDisplay();
    }
    swap();
    _remember(1, swap);
    return true;
  }

  bool groupWithBelow(int i) {
    if (i <= 0 || !_validLayer(i)) return false;
    final below = _layers[i - 1], target = _layers[i];
    if (target.groupId != null && below.groupId == target.groupId) return false;
    final identifier = below.groupId ?? _unusedGroupId();
    final group = target.groupId;
    final changes = <_Layer, String?>{
      below: identifier,
      target: identifier,
      if (group != null)
        for (final l in _layers.where((l) => l.groupId == group)) l: identifier,
    };
    return _swapGroups(changes);
  }

  bool ungroup(int i) {
    if (!_validLayer(i) || _layers[i].groupId == null) return false;
    return _swapGroups({
      for (final l in _layers.where((l) => l.groupId == _layers[i].groupId))
        l: null,
    });
  }

  bool _swapGroups(Map<_Layer, String?> changes) {
    cancel();
    final swapGroups = _groupSwap(changes);
    void swap() {
      swapGroups();
      _touchDisplay();
    }

    swap();
    _remember(1, swap);
    return true;
  }

  bool _validLayer(int i) => i >= 0 && i < layerCount;
  String layerName(int i) => _layers[i].name;
  double layerOpacity(int i) => _layers[i].opacity;
  LayerBlendMode layerBlendMode(int i) => _layers[i].blendMode;
  bool isLayerLocked(int i) => _layers[i].locked;
  bool isUserLocked(int i) => _layers[i].userLocked;
  bool get hasReferenceLayer => _layers.any((layer) => layer.reference);
  bool isReferenceLayer(int i) => _layers[i].reference;
  bool setLayerLocked(int i, bool value) =>
      _changeLayer(i, value, (l) => l.userLocked, (l, v) => l.userLocked = v);
  bool setReferenceLayer(int i, bool value) {
    if (!_validLayer(i) || _layers[i].reference == value) return false;
    cancel();
    final before = {for (final l in _layers) l: l.reference};
    for (final l in _layers) {
      l.reference = identical(l, _layers[i]) && value;
    }
    _remember(1, () {
      for (final l in before.keys) {
        final old = l.reference;
        l.reference = before[l]!;
        before[l] = old;
      }
    });
    return true;
  }

  bool isAlphaLocked(int i) => _layers[i].alphaLocked;

  bool _changeLayer<T>(
    int i,
    T next,
    T Function(_Layer) get,
    void Function(_Layer, T) set, {
    bool redraw = false,
  }) {
    if (!_validLayer(i)) return false;
    final layer = _layers[i];
    if (get(layer) == next) return false;
    cancel();
    var other = next;
    void toggle() {
      final previous = get(layer);
      set(layer, other);
      other = previous;
      if (redraw) {
        for (final l in _layers) {
          l.tiles.keys.forEach(_touch);
        }
      }
    }

    toggle();
    _remember(1, toggle);
    return true;
  }

  bool renameLayer(int i, String name) =>
      name.trim().isNotEmpty &&
      _changeLayer(i, name.trim(), (l) => l.name, (l, v) => l.name = v);
  bool setLayerOpacity(int i, double value) =>
      _validLayer(i) && setLayerAppearance(i, value, _layers[i].blendMode);

  bool setLayerBlendMode(int i, LayerBlendMode mode) =>
      _validLayer(i) && setLayerAppearance(i, _layers[i].opacity, mode);

  bool setLayerAppearance(int i, double opacity, LayerBlendMode mode) {
    if (!_validLayer(i) || !opacity.isFinite) return false;
    final layer = _layers[i];
    var next = (opacity.clamp(0.0, 1.0), mode);
    if (next == (layer.opacity, layer.blendMode)) return false;
    cancel();
    void swap() {
      final usedBackdrop = needsBackgroundInTiles;
      final previous = (layer.opacity, layer.blendMode);
      layer.opacity = next.$1;
      layer.blendMode = next.$2;
      next = previous;
      if (usedBackdrop != needsBackgroundInTiles) {
        _touchDisplay();
      } else {
        // Changing the selected layer's appearance leaves the lower stack intact.
        _touchLayerAppearance(
          layer,
          preview: _layers.length == 1 || identical(_opacityPrefixLayer, layer),
        );
      }
    }

    swap();
    _remember(1, swap);
    return true;
  }

  bool setAlphaLocked(int i, bool locked) =>
      _validLayer(i) && _layers[i].vectorSource == null && _changeLayer(
    i,
    locked,
    (l) => l.alphaLocked,
    (l, v) => l.alphaLocked = v,
  );

  /// Transfers a batch of decoded straight ARGB tiles to one imported layer.
  /// Indices are row-major, relative to the current canvas width.
  PhotoLayer? layerPhoto(int index) {
    final l = _layers[index];
    return l.activePhoto;
  }

  bool canConvertPhotoToPaint(int index) {
    if (!_validLayer(index)) return false;
    final layer = _layers[index];
    // Coverage-only images are hidden masks, not drawable artwork.
    return !layer.locked &&
        layer.photo?.coverageOnly == false &&
        !layer.photoPoses.values.any((pose) => pose.coverageOnly);
  }

  bool convertPhotoToPaint(int index) {
    if (!canConvertPhotoToPaint(index)) return false;
    cancel();
    final layer = _layers[index];
    final source = layer.photo!;
    final poses = Map.of(layer.photoPoses);
    // Each cel already holds the transformed, masked pixels at canvas size.
    // Only the source and pose metadata need to move into undo history.
    void toggle() {
      if (layer.photo == null) {
        layer.photo = source;
        layer.photoPoses.addAll(poses);
      } else {
        layer.photo = null;
        layer.photoPoses.clear();
      }
      _touchLayerAppearance(layer);
    }

    final originals = Set<Uint8List>.identity()..add(source.original);
    for (final pose in poses.values) {
      originals.add(pose.original);
    }
    final bytes = originals.fold<int>(0, (sum, data) => sum + data.length);
    toggle();
    _remember(
      (bytes / (tilePixels * 4)).ceil(),
      toggle,
      selectedBefore: region,
      selectedAfter: region,
    );
    return true;
  }

  void clearImportedPhotoCel(int i) {
    _mediaCoverage = null;
    final l = _layers[i];
    l.tiles.keys.forEach(_touch);
    l.cels.remove(l.frameId);
    l.photoPoses.remove(l.frameId);
  }

  PhotoLayer? photoAtFrame(int layer, int frame) {
    final l = _layers[layer];
    if (l.backgroundTiles != null) return l.photo;
    return l.photoPoses[frameId(frame)] ??
        ((l.cels[frameId(frame)]?.isNotEmpty ?? false) ? l.photo : null);
  }

  Future<bool> insertPhotoLayer(String name, PhotoLayer photo) async {
    if (layerCount >= maxLayers || !mediaDrawingActive) return false;
    final geometry = generation, frame = frameId(_selectedFrame);
    final anchor = _layers[_active];
    final rendered = await photo.render(width, height, tileSize);
    if (generation != geometry ||
        frameId(_selectedFrame) != frame ||
        !identical(anchor, _layers[_active]) ||
        !mediaDrawingActive ||
        layerCount >= maxLayers) {
      return false;
    }
    bool writable(_Layer layer) =>
        layer.photo == null &&
        layer.shown &&
        layer.strength > 0 &&
        !layer.locked &&
        !layer.alphaLocked &&
        !layer.reference &&
        layer.clipSourceId == null &&
        layer.filter == null &&
        layer.colorize == null;
    // Keep existing paint in front of the imported image. A selected photo or
    // effect keeps its stack position below the new photo and paint target.
    final insertion = writable(anchor) ? _active : _active + 1;
    final existing = _layers.skip(insertion).where(writable).firstOrNull;
    if (existing == null && layerCount + 2 > maxLayers) {
      throw const FormatException(
        'Select a visible, unlocked paint layer or free a second layer slot '
        'to draw above this photo.',
      );
    }
    final paint = existing ?? (_newPaintLayer()..group = anchor.group);
    final layer = _Layer(name: name)
      ..frameId = frame
      ..group = anchor.group
      ..photo = photo
      ..photoPoses[frame] = photo;
    for (final entry in rendered.entries) {
      final index = entry.key;
      layer.tiles[(index ~/ columns) * _stride + index % columns] = entry.value;
    }
    return _insertLayers(
      [layer, if (existing == null) paint],
      insertion,
      0,
      extraHistoryTiles: (photo.original.length / (tilePixels * 4)).ceil(),
      onToggle: (adding) {
        if (adding) selectLayer(_layers.indexOf(paint));
      },
    );
  }

  Future<bool> placePhoto(
    int index,
    PhotoLayer next, {
    bool importing = false,
    AnimationCelBudget? importBudget,
    bool backgroundCel = false,
    double? opacity,
    bool Function()? prepareCommit,
  }) async {
    final layer = _layers[index], prior = layer.photo;
    if (opacity != null && (!opacity.isFinite || importing)) return false;
    final sharedBackground = layer.backgroundTiles != null;
    bool canEdit() => importing ||
        (!layer.locked && (mediaDrawingActive || sharedBackground));
    if (!canEdit()) return false;
    final frame = layer.frameId;
    final w = width, h = height;
    Map<int, Uint32List>? previousTiles;
    if (importing && _selectedFrame > 0) {
      final previous = frameId(_selectedFrame - 1);
      final previousPose = layer.photoPoses[previous];
      if (previousPose != null && next.rendersSamePose(previousPose)) {
        previousTiles = layer.cels[previous];
      }
    }
    var painted = previousTiles == null
        ? _layerTileKeys(await next.render(w, h, tileSize))
        : CelTiles.snapshotOf(previousTiles);
    if (previousTiles == null && importBudget != null) painted = await importBudget.retain(painted);
    if (!_layers.contains(layer) ||
        !identical(layer.photo, prior) ||
        (layer.backgroundTiles != null) != sharedBackground ||
        !canEdit() ||
        layer.frameId != frame ||
        width != w ||
        height != h ||
        (prepareCommit != null && !prepareCommit()))
      return false;
    if (backgroundCel && (!importing || !sharedBackground)) {
      throw StateError('Expected an imported background cel');
    }
    if (importing && (backgroundCel || !sharedBackground)) {
      if (!backgroundCel) {
        layer.existingTiles.keys.forEach(_touch);
        painted.keys.forEach(_touch);
        layer.photo = next;
      }
      layer.cels[frame] = painted;
      layer.photoPoses[frame] = next;
      _mediaCoverage = null;
      return true;
    }
    final undoTiles = math.max(layer.tiles.length, painted.length);
    final placement = _swapPhotoPlacement(layer, frame, next, painted);
    var alternateOpacity = opacity?.clamp(0.0, 1.0);
    void swap() {
      placement();
      if (alternateOpacity case final value?) {
        alternateOpacity = layer.opacity;
        layer.opacity = value;
      }
    }
    swap();
    _mediaCoverage = null;
    if (!importing) _remember(undoTiles, swap);
    return true;
  }

  Map<int, Uint32List> _layerTileKeys(Map<int, Uint32List> rendered) => {
    for (final entry in rendered.entries)
      (entry.key ~/ columns) * _stride + entry.key % columns: entry.value,
  };

  void Function() _swapPhotoPlacement(
    _Layer layer,
    String frame,
    PhotoLayer next,
    Map<int, Uint32List> painted,
  ) {
    var alternate = painted;
    PhotoLayer? other = next, otherPose = next;
    return () {
      if (frameId(_selectedFrame) != frame) {
        final fi = _frames.indexWhere((f) => f.id == frame);
        if (fi >= 0) selectFrame(fi);
      }
      if (layer.backgroundTiles == null) {
        final previousPose = layer.photoPoses.remove(frame);
        if (otherPose != null) layer.photoPoses[frame] = otherPose!;
        otherPose = previousPose;
      }
      final previous = Map<int, Uint32List>.of(layer.tiles);
      for (final key in {...layer.tiles.keys, ...alternate.keys}) {
        _touch(key);
      }
      layer.tiles
        ..clear()
        ..addAll(alternate);
      alternate = previous;
      final old = layer.photo;
      layer.photo = other;
      other = old;
    };
  }

  void restoreImportedLayerIdentity(
    int index,
    String id,
    Object? filter,
    Object? sourceId, [
    Object? linkedColor,
    Object? lettering,
    Object? vectorSource,
  ]) {
    if ((filter != null && filter is! Map<String, dynamic>) ||
        (sourceId != null && sourceId is! String)) {
      throw const FormatException('Invalid native filter settings.');
    }
    final layer = _layers[index];
    layer.id = id;
    layer.linkedColor = _readLinkedColor(linkedColor);
    layer.lettering = Lettering.read(lettering);
    if (vectorSource != null) {
      final paths = VectorSource.read(vectorSource)!;
      if (paths.size != documentSize || filter != null || sourceId != null ||
          lettering != null || linkedColor != null) {
        throw const FormatException('Conflicting SVG layer sources.');
      }
      layer.vectorSource = paths;
      layer.backgroundTiles = {};
    }
    layer.filter = filter == null
        ? null
        : readFilter(filter as Map<String, dynamic>);
    layer.filterSourceId = sourceId as String?;
  }

  Future<void> finishImportedRasterCel(int index, AnimationCelBudget budget) async {
    final layer = _layers[index], id = layer.frameId;
    final cel = layer.cels[id];
    if (cel != null) layer.cels[id] = await budget.retain(cel);
  }

  void addImportedTiles(
    int i,
    Map<int, Uint32List> tilesByIndex, {
    bool backgroundCel = false,
  }) {
    if (!_validLayer(i)) throw RangeError.index(i, _layers);
    for (final entry in tilesByIndex.entries) {
      if (entry.key < 0 ||
          entry.key >= tileCount ||
          entry.value.length != tilePixels) {
        throw const FormatException('Invalid imported paint tile');
      }
    }
    _mediaCoverage = null;
    if (tilesByIndex.isNotEmpty) _artworkRevision++;
    for (final entry in tilesByIndex.entries) {
      if (!entry.value.any((value) => value != 0)) continue;
      final key = (entry.key ~/ columns) * _stride + entry.key % columns;
      final layer = _layers[i];
      final target = backgroundCel
          ? layer.cels.putIfAbsent(layer.frameId, () => {})
          : layer.tiles;
      target[key] = entry.value;
      _touch(key);
    }
  }

  void resetHistory() {
    cancel();
    _clearHistory();
  }

  bool isLayerVisible(int index) => _layers[index].visible;
  bool isLayerShown(int index) => _layers[index].shown;

  bool setLayerVisible(int index, bool visible) {
    if (index < 0 || index >= layerCount || _layers[index].visible == visible)
      return false;
    cancel();
    selection = null;
    final layer = _layers[index];
    void toggle() {
      layer.visible = !layer.visible;
      for (final l in _layers) {
        l.tiles.keys.forEach(_touch);
      }
    }

    toggle();
    _remember(1, toggle);
    return true;
  }

  /// Resize every raster cel and translate each photo pose by the same pixel offset.
  bool resizeCanvas(int w, int h, {int offsetX = 0, int offsetY = 0}) =>
      _resizeCanvas(w, h, offsetX, offsetY, {});

  /// Re-render editable photos when newly exposed paper can reveal off-canvas source pixels.
  Future<bool> resizeArtwork(
    int w,
    int h, {
    int offsetX = 0,
    int offsetY = 0,
  }) async {
    if (!_validSize(w, h) ||
        w < 16 ||
        h < 16 ||
        (w == width && h == height && offsetX == 0 && offsetY == 0))
      return false;
    final photoTiles = <Map<int, Uint32List>, Map<int, Uint32List>>{};
    final initialGeneration = generation, revision = artworkRevision;
    final sources = <_Layer, VectorSource>{};
    for (final layer in List.of(_layers)) {
      if (layer.vectorSource case final source?) {
        final shifted = source.transformed(
          (p) => p + Offset(offsetX.toDouble(), offsetY.toDouble()), 1,
          Size(w.toDouble(), h.toDouble()),
        );
        sources[layer] = shifted;
        photoTiles[layer.backgroundTiles!] = await _vectorProjection(shifted);
        if (revision != artworkRevision || initialGeneration != generation) return false;
      }
    }
    if (offsetX > 0 ||
        offsetY > 0 ||
        w - offsetX > width ||
        h - offsetY > height) {
      final columns = (w + tileSize - 1) ~/ tileSize;
      for (final layer in _layers) {
        final photo = layer.photo;
        if (photo == null) continue;
        final cache = <PhotoLayer, Map<int, Uint32List>>{};
        Future<Map<int, Uint32List>> render(PhotoLayer source) async {
          if (cache[source] case final saved?) return saved;
          final positioned = source.positioned(
            source.x + offsetX,
            source.y + offsetY,
            source.scale,
            source.angle,
          );
          final image = await positioned.render(w, h, tileSize);
          final sparse = {
            for (final e in image.entries)
              (e.key ~/ columns) * _stride + e.key % columns: e.value,
          };
          cache[source] = sparse;
          return sparse;
        }

        if (layer.backgroundTiles case final bg?)
          photoTiles[bg] = await render(photo);
        for (final cel in layer.cels.entries) {
          final pose =
              layer.photoPoses[cel.key] ?? (cel.value.isEmpty ? null : photo);
          if (pose != null) photoTiles[cel.value] = await render(pose);
        }
      }
    }
    if (initialGeneration != generation || revision != artworkRevision) return false;
    return _resizeCanvas(w, h, offsetX, offsetY, photoTiles, sources);
  }

  bool _resizeCanvas(
    int w,
    int h,
    int dx,
    int dy,
    Map<Map<int, Uint32List>, Map<int, Uint32List>> photoTiles, [
    Map<_Layer, VectorSource>? paths,
  ]) {
    // The synchronous pixel-only API cannot reveal off-page geometry.
    // Use resizeArtwork to rebuild source-backed layers before the swap.
    if (paths == null && _layers.any((l) => l.vectorSource != null)) return false;
    if (!_validSize(w, h) ||
        w < 16 ||
        h < 16 ||
        (width == w && height == h && dx == 0 && dy == 0))
      return false;
    cancel();
    selection = null;
    final changes = <Map<int, Uint32List>, _TileState>{};
    final poses = <_Layer, (PhotoLayer, Map<String, PhotoLayer>)>{};
    final titles = <_Layer, Lettering>{};
    PhotoLayer moved(PhotoLayer p) =>
        p.positioned(p.x + dx, p.y + dy, p.scale, p.angle);
    for (final layer in _layers) {
      if ((dx != 0 || dy != 0) && layer.lettering != null) {
        titles[layer] = layer.lettering!.shifted(Offset(dx.toDouble(), dy.toDouble()));
      }
      if ((dx != 0 || dy != 0) && layer.photo != null) {
        final p = layer.photo!;
        poses[layer] = (
          moved(p),
          {for (final e in layer.photoPoses.entries) e.key: moved(e.value)},
        );
      }
      for (final store in layer.paintStores) {
        if (changes.containsKey(store)) continue;
        final next =
            photoTiles[store] ??
            shiftTiles(store, w, h, dx, dy, tileSize, _stride);
        final delta = {
          for (final k in {...store.keys, ...next.keys})
            if (!identical(store[k], next[k])) k: next[k],
        };
        if (delta.isNotEmpty) changes[store] = delta;
      }
    }
    var nextWidth = w, nextHeight = h;
    void resize() {
      paths?.updateAll((layer, next) {
        final old = layer.vectorSource!;
        layer.vectorSource = next;
        return old;
      });
      for (final layer in titles.keys.toList()) {
        final previous = layer.lettering!;
        layer.lettering = titles[layer];
        titles[layer] = previous;
      }
      for (final layer in poses.keys.toList()) {
        final previous = (layer.photo!, Map.of(layer.photoPoses)),
            next = poses[layer]!;
        layer.photo = next.$1;
        layer.photoPoses
          ..clear()
          ..addAll(next.$2);
        poses[layer] = previous;
      }
      final beforeWidth = width, beforeHeight = height;
      changes.forEach(_swapTileMap);
      _setGeometry(nextWidth, nextHeight);
      nextWidth = beforeWidth;
      nextHeight = beforeHeight;
    }

    resize();
    _remember(
      changes.values.fold(0, (n, s) => n + s.length) + poses.length + titles.length +
          (paths?.values.fold<int>(0, (n, svg) => n + _sourceWeight(svg)) ?? 0),
      resize,
    );
    return true;
  }

  Rect? clippedSelection(Offset a, Offset b) {
    final r = Rect.fromPoints(
      a,
      b,
    ).intersect(Rect.fromLTWH(0, 0, width * 1.0, height * 1.0));
    if (r.width < 1 || r.height < 1) return null;
    return Rect.fromLTRB(
      r.left.floorToDouble(),
      r.top.floorToDouble(),
      r.right.ceilToDouble(),
      r.bottom.ceilToDouble(),
    );
  }

  bool moveSelection(int dx, int dy) {
    final source = transformRegion();
    final r = source?.bounds;
    if (!_hasActiveCel ||
        !activeLayerVisible ||
        _layers[_active].locked ||
        _layers[_active].photo != null ||
        _layers[_active].alphaLocked ||
        r == null ||
        (dx == 0 && dy == 0))
      return false;
    final w = r.width.toInt(),
        h = r.height.toInt(),
        l = r.left.toInt(),
        t = r.top.toInt();
    dx = dx.clamp(-l, width - l - w);
    dy = dy.clamp(-t, height - t - h);
    if (dx == 0 && dy == 0) return false;
    previewSelection(
      PixelTransform(
        center: r.center,
        offset: Offset(dx.toDouble(), dy.toDouble()),
      ),
      source: source,
    );
    return commitSelectionPreview();
  }

  bool clear() {
    if (!_hasActiveCel ||
        !activeLayerVisible ||
        _layers[_active].locked ||
        _layers[_active].photo != null ||
        _layers[_active].alphaLocked ||
        _layers[_active].tiles.isEmpty)
      return false;
    final layer = _layers[_active];
    _before = Map.of(layer.tiles);
    layer.tiles.keys.forEach(_touch);
    layer.tiles.clear();
    selection = null;
    return finish();
  }

  static const _magic = [84, 83, 76, 65, 66];

  Uint8List encode() {
    final metadata = [
      for (final layer in _layers)
        utf8.encode(
          jsonEncode({
            ...layer.metadata(),
            if (identical(layer, _layers.first) && paperSurface != PaperSurface.solid)
              'paperSurface': paperSurface.name,
            if (PaintCoverage.serialized(layer.existingTiles) case final saved?)
              'paintCoverage': saved,
            if (layer.photo != null)
              'photoSource': base64Encode(layer.photo!.original),
          }),
        ),
    ];
    final headerSize = metadata.fold(36, (n, bytes) => n + 8 + bytes.length);
    final data = Uint8List(
      headerSize + (4 + tilePixels * 4) * allocatedTileCount,
    );
    data.setAll(0, _magic);
    data[5] = 3;
    data[6] = 1; // document background present
    data[7] = galleryRotationQuarterTurns % 4;
    final words = ByteData.sublistView(data);
    int offset = 8;
    void put(int n) {
      words.setUint32(offset, n, Endian.little);
      offset += 4;
    }

    put(width);
    put(height);
    put(layerCount);
    put(_active);
    put(backgroundColor);
    words.setFloat64(offset, backgroundOpacity, Endian.little);
    offset += 8;
    for (var i = 0; i < layerCount; i++) {
      final layer = _layers[i], header = metadata[i];
      put(header.length);
      final tiles = layer.existingTiles;
      put(tiles.length);
      data.setRange(offset, offset + header.length, header);
      offset += header.length;
      // Stable ordering makes round trips and undo byte-comparable.
      for (final key in tiles.keys.toList()..sort()) {
        put(key);
        final pixels = tiles[key]!;
        data.setRange(
          offset,
          offset + tilePixels * 4,
          Uint8List.sublistView(pixels),
        );
        offset += tilePixels * 4;
      }
    }
    return data;
  }

  void load(Uint8List bytes) {
    if (bytes.length < 8 ||
        !List.generate(
          _magic.length,
          (i) => bytes[i] == _magic[i],
        ).every((v) => v)) {
      throw const FormatException('Unrecognized lab canvas');
    }
    var w = 768, h = 1024, active = 0, paper = 0xffffffff;
    var paperOpacity = 1.0;
    var surface = PaperSurface.solid;
    final layers = <_Layer>[];
    final words = ByteData.sublistView(bytes);
    int offset = 8;
    int takeWord() {
      if (offset + 4 > bytes.length)
        throw const FormatException('Truncated lab header');
      final value = words.getUint32(offset, Endian.little);
      offset += 4;
      return value;
    }

    Uint32List takeTile() {
      if (offset + tilePixels * 4 > bytes.length)
        throw const FormatException('Truncated lab pixels');
      final result = Uint32List(tilePixels);
      Uint8List.sublistView(result).setRange(0, tilePixels * 4, bytes, offset);
      offset += tilePixels * 4;
      return result;
    }

    if (bytes[5] == 1) {
      // The first lab stored 48 tiles, including empty ones, in a fixed grid.
      if (bytes.length != 8 + 48 * tilePixels * 4)
        throw const FormatException('Invalid original lab sketch');
      final layer = _Layer(name: 'Layer 1');
      for (var i = 0; i < 48; i++) {
        final tile = takeTile();
        if (tile.any((v) => v != 0))
          layer.tiles[i ~/ 6 * _stride + i % 6] = tile;
      }
      layers.add(layer);
    } else if (bytes[5] == 2 || bytes[5] == 3) {
      w = takeWord();
      h = takeWord();
      final count = takeWord();
      active = takeWord();
      if (bytes[5] == 3 && bytes[6] == 1) {
        paper = takeWord();
        if (offset + 8 > bytes.length)
          throw const FormatException('Truncated background');
        paperOpacity = words.getFloat64(offset, Endian.little);
        offset += 8;
        if (!paperOpacity.isFinite || paperOpacity < 0 || paperOpacity > 1)
          throw const FormatException('Invalid background');
      }
      if (!_validSize(w, h) ||
          count < 1 ||
          count > maxLayers ||
          active >= count)
        throw const FormatException('Invalid canvas dimensions or layers');
      final cols = (w + tileSize - 1) ~/ tileSize,
          rows = (h + tileSize - 1) ~/ tileSize;
      for (var i = 0; i < count; i++) {
        final layer = _Layer(name: 'Layer ${i + 1}');
        final header = takeWord(), occupied = takeWord();
        Object? paint;
        if (occupied > cols * rows)
          throw const FormatException('Invalid layer tile count');
        if (bytes[5] == 2) {
          if (header > 1)
            throw const FormatException('Invalid layer visibility');
          layer.visible = header != 0;
        } else {
          if (header > bytes.length - offset)
            throw const FormatException('Truncated layer metadata');
          final details = jsonDecode(
            utf8.decode(Uint8List.sublistView(bytes, offset, offset + header)),
          );
          if (details is! Map<String, dynamic>)
            throw const FormatException('Invalid layer metadata');
          if (i == 0) surface = PaperSurface.parse(details['paperSurface']);
          layer.restoreMetadata(details);
          paint = details['paintCoverage'];
          offset += header;
        }
        for (var t = 0; t < occupied; t++) {
          final key = takeWord();
          if (key % _stride >= cols ||
              key ~/ _stride >= rows ||
              layer.tiles.containsKey(key))
            throw const FormatException('Invalid layer tile');
          layer.tiles[key] = takeTile();
        }
        PaintCoverage.parse(paint, layer.tiles).forEach(
          (k, coverage) => coverage.attach(layer.tiles[k]!),
        );
        layers.add(layer);
      }
    } else {
      throw const FormatException('Unknown lab format version');
    }
    if (offset != bytes.length)
      throw const FormatException('Unexpected lab data');
    _prepareLayerLinks(layers);
    cancel();
    galleryRotationQuarterTurns = bytes[5] == 3 ? bytes[7] % 4 : 0;
    _backgroundColor = paper;
    _backgroundOpacity = paperOpacity;
    _surface = surface;
    _layers
      ..clear()
      ..addAll(layers);
    _active = active;
    _clearHistory();
    _last = null;
    _before = null;
    _selectionEdit = null;
    selection = null;
    _restoreTimeline(null);
    _setGeometry(w, h);
  }
}
