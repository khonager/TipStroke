import 'quick_fit_pinch.dart';
import 'clip_strip.dart';
import 'arrange.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'fine_slider.dart';
import 'tip_icon.dart';
import 'undo_button.dart';
import 'package:flutter/scheduler.dart';
import 'editor_panel.dart';
import 'studio_icon.dart';
import 'media_import.dart';
import 'gallery_resample.dart' show decodePreviewPixels;
import 'motion_export.dart'
    show
        renderClipSnapshot,
        renderLayeredClipSnapshot,
        encodeFramePng,
        RasterFrame;
import 'package:flutter/foundation.dart' show compute;
import 'dart:typed_data';
import 'sketch.dart';
import 'video_renderer.dart';
import 'video_playback.dart';

Future<void> showVideoPanel(
  BuildContext context,
  Sketch doc,
  Directory project,
  VoidCallback changed,
  ValueChanged<bool> preview,
  ClipPlayback playback, {
  BuildContext? anchor,
  bool importOnOpen = false,
  String? clipId,
}) => showEditorPanel<void>(
  context,
  anchor: anchor,
  size: const Size(680, 720),
  builder: (_) => _VideoPanel(
    doc,
    project,
    changed,
    preview,
    playback,
    importOnOpen,
    clipId,
  ),
);

typedef ClipCanvasViewport = ({
  Offset origin,
  Size paper,
  double rotation,
  void Function(Offset from, Offset to, double scale, double angle) navigate,
  VoidCallback finishNavigation,
  VoidCallback fit,
  VoidCallback interrupt,
});
typedef ClipCanvasEditor =
    Widget Function(ClipCanvasViewport viewport, ValueChanged<ClipKey?> finish);

Future<ClipKey?> showClipPlacement(
  BuildContext context,
  Sketch doc,
  Directory project,
  VideoEdit edit,
  int index,
  int local, {
  bool expanded = false,
  Future<ClipKey?> Function(ClipCanvasEditor)? onCanvas,
}) {
  final clip = edit.clips[index];
  final position = edit.startUs(index) + local;
  final paint = doc.snapshotForMediaPreview(position);
  final frames = ClipPlacementFrames();
  final samples = edit.samples(position);
  final crossfading =
      !edit.isOverlay(index) &&
      samples
              .where(
                (sample) => !edit.overlayStarts.containsKey(sample.clip.id),
              )
              .length >
          1;
  Future<RasterFrame> renderedPose(ClipKey key, int edge) async {
    final ratio = math.min(1.0, edge / math.max(doc.width, doc.height));
    final w = math.max(1, (doc.width * ratio).round());
    final h = math.max(1, (doc.height * ratio).round());
    if (edit.hasPaintLayerPlacement) {
      final pixels = await renderLayeredClipSnapshot(
        doc,
        project,
        position,
        paint,
        w,
        h,
        editOverride: edit.replace(index, clip.withKey(key)),
        placementFrames: frames,
      );
      return (w: w, h: h, rgba: pixels);
    }
    final video = await videoFrameRgba(
      doc,
      project,
      position,
      w,
      h,
      editOverride: edit.replace(index, clip.withKey(key)),
      placementFrames: frames,
    );
    final rgba = await renderClipSnapshot(paint, w, h, video: video);
    return (w: w, h: h, rgba: rgba);
  }

  Future<ui.Image?> contextFrame(bool foreground) async {
    final clips = foreground
        ? edit.clips.skip(index + 1)
        : edit.clips.take(index);
    final ids = clips.map((c) => c.id).toSet();
    final active = edit.samples(position).where((s) => ids.contains(s.clip.id));
    final scale = math.min(1.0, 640 / math.max(doc.width, doc.height));
    final w = math.max(1, (doc.width * scale).round());
    final h = math.max(1, (doc.height * scale).round());
    // Normal paint can be flattened once above the moving actor. Other
    // blend modes depend on its position and use the exact composed preview.
    if (edit.hasPaintLayerPlacement) {
      final depth =
          paint.layers.indexWhere(
            (layer) => layer.metadata['id'] == clip.abovePaintLayer,
          ) +
          1;
      final pixels = await renderLayeredClipSnapshot(
        doc,
        project,
        position,
        paint,
        w,
        h,
        firstDepth: foreground ? depth : 0,
        lastDepth: foreground ? null : depth,
        boundaryDepth: depth,
        clipsAtBoundary: ids,
        includePaper: !foreground,
      );
      return decodePreviewPixels(pixels, w, h);
    }
    final media = await videoFrameImage(
      doc,
      project,
      position,
      w,
      h,
      editOverride: edit,
      includedClips: active.map((s) => s.clip.id).toSet(),
    );
    if (!foreground ||
        doc.needsBackgroundInTiles ||
        !paint.layers.any((layer) => layer.tiles.isNotEmpty))
      return media;
    try {
      final bytes = await media?.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      final pixels = await renderClipSnapshot(
        paint,
        w,
        h,
        video: bytes?.buffer.asUint8List(
          bytes.offsetInBytes,
          bytes.lengthInBytes,
        ),
        includePaper: false,
      );
      return await decodePreviewPixels(pixels, w, h);
    } finally {
      media?.dispose();
    }
  }

  Widget editor(
    ClipCanvasViewport? viewport,
    ValueChanged<ClipKey?> finish,
  ) => _PoseDialog(
    local,
    clip,
    doc.width / doc.height,
    doc.galleryRotationQuarterTurns,
    () => clipSourceFrame(
      doc,
      project,
      clip,
      edit.assets[clip.assetId]!,
      local,
      640,
    ),
    (key) async => compute(encodeFramePng, await renderedPose(key, 640)),
    doc.needsBackgroundInTiles || crossfading
        ? (key) async {
            final result = await renderedPose(key, 320);
            return decodePreviewPixels(result.rgba, result.w, result.h);
          }
        : null,
    contextFrame,
    samples.where((sample) => sample.clip.id == clip.id).firstOrNull?.opacity ??
        1.0,
    // The lower plane already includes paper when media sits between paint layers.
    edit.hasPaintLayerPlacement
        ? Colors.transparent
        : Color(doc.effectiveBackground),
    expanded,
    viewport,
    finish,
  );
  if (onCanvas != null) return onCanvas(editor).whenComplete(frames.dispose);
  return showDialog<ClipKey>(
    context: context,
    builder: (dialog) => editor(null, (key) => Navigator.pop(dialog, key)),
  ).whenComplete(frames.dispose);
}

String _seconds(int us) => (us / 1000000).toStringAsFixed(2);

class _VideoPanel extends StatefulWidget {
  const _VideoPanel(
    this.doc,
    this.project,
    this.changed,
    this.preview,
    this.playback,
    this.importOnOpen,
    this.clipId,
  );
  final Sketch doc;
  final Directory project;
  final VoidCallback changed;
  final ValueChanged<bool> preview;
  final ClipPlayback playback;
  final bool importOnOpen;
  final String? clipId;
  @override
  State<_VideoPanel> createState() => _VideoPanelState();
}

class _VideoPanelState extends State<_VideoPanel> with SingleTickerProviderStateMixin {
  Sketch get doc => widget.doc;
  late final Ticker _ticker = createTicker(_advance);
  int _playFromUs = 0, _lastTick = 0;
  String? error;
  String? previewError;
  bool busy = false, seekDirty = false;
  int selected = 0;
  ui.Image? image;
  final _sourceFrames = ClipPlacementFrames(onlyStills: true);
  VideoEdit? presentedEdit;
  int presentedTimeUs = 0;
  bool decoding = false;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    selected = doc.videoEdit?.indexAt(doc.videoPositionUs) ?? 0;
    final edit = doc.videoEdit;
    if (edit != null && widget.clipId != null) {
      final i = edit.clips.indexWhere((c) => c.id == widget.clipId);
      if (i >= 0) {
        selected = i;
        final start = edit.startUs(i);
        if (doc.videoPositionUs < start ||
            doc.videoPositionUs >= start + edit.clips[i].durationUs) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _seek(start);
          });
        }
      }
    }
    widget.playback.addListener(_playbackChanged);
    _preview();
    if (widget.importOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_add());
      });
    }
  }

  void _playbackChanged() {
    if (!mounted) return;
    setState(() {});
    _preview();
  }

  void _preview() {
    revision++;
    if (widget.playback.active != null) return;
    if (!decoding) unawaited(_decode());
  }

  Future<void> _decode() async {
    decoding = true;
    while (mounted && widget.playback.active == null) {
      final edit = doc.previewEdit, timeUs = doc.previewTimeUs;
      if (image != null && edit != null && identical(edit, presentedEdit) &&
          !edit.hasPaintLayerPlacement && edit.sameStillFrame(presentedTimeUs, timeUs)) {
        break;
      }
      final version = revision,
          scale = math.min(1.0, 360 / math.max(doc.width, doc.height));
      try {
        final w = math.max(1, (doc.width * scale).round()),
            h = math.max(1, (doc.height * scale).round());
        final next = edit?.hasPaintLayerPlacement == true
            ? await decodePreviewPixels(
                await renderLayeredClipSnapshot(
                  doc,
                  widget.project,
                  timeUs,
                  doc.snapshotForMediaPreview(timeUs),
                  w,
                  h,
                  editOverride: edit, placementFrames: _sourceFrames,
                ),
                w,
                h,
              )
            : await videoFrameImage(
                doc,
                widget.project,
                timeUs,
                w,
                h,
                editOverride: edit, placementFrames: _sourceFrames,
              );
        if (!mounted || widget.playback.active != null) {
          next?.dispose();
          break;
        }
        if (version != revision && !_ticker.isActive) {
          next?.dispose();
          continue;
        }
        setState(() {
          image?.dispose();
          image = next;
          previewError = null;
          presentedEdit = edit;
          presentedTimeUs = timeUs;
        });
      } catch (e) {
        if (mounted && version == revision && widget.playback.active == null) {
          setState(() {
            image?.dispose();
            image = null;
            previewError = 'Could not read video frame: $e';
          });
        }
      }
      if (version == revision) break;
    }
    decoding = false;
  }

  void _seek(int us, {bool trackSelection = false}) {
    doc.seekVideo(us);
    seekDirty = true;
    final drawing = doc.drawingFrameAtUs(doc.videoPositionUs);
    if (drawing >= 0 && drawing != doc.selectedFrame) doc.selectFrame(drawing);
    if (trackSelection && !doc.videoEdit!.isOverlay(selected))
      selected = doc.videoEdit!.indexAt(doc.videoPositionUs);
    widget.playback.sync(doc, playing: _ticker.isActive);
    widget.preview(_ticker.isActive);
    setState(() {});
    _preview();
  }

  void _stop() {
    final wasPlaying = _ticker.isActive;
    _ticker.stop();
    if (wasPlaying) {
      widget.playback.sync(doc, playing: false);
      widget.preview(false);
      _preview();
    }
    if (seekDirty) {
      widget.changed();
      seekDirty = false;
    }
  }

  void _play() {
    if (_ticker.isActive) {
      _stop();
      setState(() {});
      return;
    }
    final last = doc.videoEdit!.durationUs - 1;
    _playFromUs = doc.videoPositionUs == last ? 0 : doc.videoPositionUs;
    _lastTick = 0;
    _ticker.start();
    _seek(_playFromUs, trackSelection: true);
  }

  void _advance(Duration elapsed) {
    final duration = doc.videoEdit!.durationUs;
    final time = _playFromUs + elapsed.inMicroseconds;
    final mode = doc.playbackMode;
    final finished = mode == PlaybackMode.once && time >= duration - 1;
    final tick = elapsed.inMicroseconds * math.max(30, doc.fps) ~/ 1000000;
    if (tick == _lastTick && !finished) return;
    _lastTick = tick;
    _seek(mode.position(time, duration), trackSelection: true);
    if (finished) {
      _stop();
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.playback.removeListener(_playbackChanged);
    if (_ticker.isActive) {
      final update = widget.preview;
      WidgetsBinding.instance.addPostFrameCallback((_) => update(false));
    }
    _sourceFrames.dispose();
    _ticker.dispose();
    image?.dispose();
    if (seekDirty) widget.changed();
    super.dispose();
  }

  void _commit(
    VideoEdit? edit, {
    int? select,
    bool seekToSelection = true,
    int? positionUs,
  }) {
    _stop();
    selected = edit == null
        ? 0
        : (select ?? selected).clamp(0, edit.clips.length - 1);
    if (edit != null && select != null && seekToSelection) {
      positionUs = edit.startUs(selected);
    }
    doc.setVideoEdit(edit, positionUs: positionUs);
    widget.changed();
    setState(() {});
    _preview();
  }

  final _arrange = GlobalKey<ArrangeHostState>();

  Future<void> _arrangeTrack(VideoEdit edit) async {
    _stop();
    final overlay = edit.isOverlay(selected);
    final track = [
      for (final (i, clip) in edit.clips.indexed)
        if (edit.isOverlay(i) == overlay) clip,
    ];
    final current = edit.clips[selected];
    final order = await _arrange.currentState!.start<VideoClip>(
      title: overlay ? 'Arrange overlays' : 'Arrange clips',
      items: track,
      label: (clip) => Text('${edit.clips.indexOf(clip) + 1}. ${clip.name}'),
      leading: (clip) => TipIcon(overlay ? Icons.layers_outlined : Icons.movie_outlined),
    );
    if (!mounted || doc.videoEdit != edit || order == null ||
        order.indexed.every((pair) => track[pair.$1] == pair.$2)) return;
    final next = List.of(edit.clips);
    var index = 0;
    for (var i = 0; i < next.length; i++) {
      if (edit.isOverlay(i) == overlay) next[i] = order[index++];
    }
    _commit(edit.normalized(next), select: next.indexOf(current),
        seekToSelection: !overlay);
  }

  void _split(VideoEdit edit, int local) {
    try {
      _commit(edit.split(selected, local, mediaId()), select: selected + 1);
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  void _history({required bool redo}) {
    _stop();
    final selectedId = doc.videoEdit?.clips[selected].id;
    if (redo) {
      doc.redo();
    } else {
      doc.undo();
    }
    final edit = doc.videoEdit;
    final retained = edit?.clips.indexWhere((c) => c.id == selectedId) ?? -1;
    selected = retained >= 0
        ? retained
        : edit?.indexAt(doc.videoPositionUs) ?? 0;
    widget.changed();
    setState(() {});
    _preview();
  }

  void _duplicate(VideoEdit edit) {
    try {
      final next = edit.duplicate(selected, mediaId());
      _commit(
        next,
        select: selected + 1,
        seekToSelection: !edit.isOverlay(selected),
      );
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  Future<void> _goToTime(VideoEdit edit, int local) async {
    _stop();
    final index = selected;
    final duration = edit.clips[index].durationUs;
    final time = await _clipTimeDialog(
      context,
      initial: local.clamp(0, duration - 1),
      maximum: duration - 1,
      title: 'Go to clip time',
      label: 'Seconds within selected clip',
      action: 'Seek',
    );
    if (time != null && mounted) _seek(edit.startUs(index) + time);
  }

  Future<void> _add({bool overlay = false}) async {
    _stop();
    setState(() {
      busy = true;
      error = null;
    });
    File? staged;
    bool installed = false;
    try {
      final picked = await chooseClip();
      if (picked == null || !mounted) return;
      final path = picked.path;
      if (path == null) throw const FormatException('Could not read the file.');
      final incoming = await ImportedClip.read(File(path), picked.name);
      final edit = incoming.insertInto(doc, overlay: overlay);
      if (!mounted) return;
      staged = await incoming.copyInto(widget.project);
      if (!mounted) return;
      doc.videoDirectory = widget.project;
      _commit(
        edit,
        select: edit.clips.indexWhere((c) => c.id == incoming.clip.id),
      );
      installed = true;
    } catch (e) {
      if (mounted) setState(() => error = 'Could not add clip: $e');
    } finally {
      if (!installed && staged != null && await staged.exists())
        await staged.delete();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _imageDuration(VideoEdit edit) async {
    _stop();
    final index = selected;
    final result = await showDialog<VideoEdit>(
      context: context,
      builder: (_) => _ImageDurationDialog(edit, index),
    );
    if (result == null || !mounted) return;
    final original = edit.clips[index];
    final local = doc.videoPositionUs - edit.startUs(index);
    int? position;
    if (edit.isOverlay(index) && local >= 0 && local < original.durationUs) {
      final trimmed = result.clips[index];
      final sourceTime = original.sourceInUs + local;
      position =
          result.startUs(index) +
          (sourceTime - trimmed.sourceInUs).clamp(0, trimmed.durationUs - 1);
    }
    _commit(result, positionUs: position);
  }

  Future<void> _key(VideoEdit edit, VideoClip clip, int local) async {
    _stop();
    final index = selected;
    final result = await showClipPlacement(
      context,
      doc,
      widget.project,
      edit,
      index,
      local,
    );
    if (result == null || !mounted) return;
    try {
      _commit(edit.replace(index, clip.withKey(result)));
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) =>
      ArrangeHost(key: _arrange, child: _controls(context));

  Widget _controls(BuildContext context) {
    final edit = doc.videoEdit;
    final clip = edit == null
        ? null
        : edit.clips[selected.clamp(0, edit.clips.length - 1)];
    final local = clip == null
        ? 0
        : doc.videoPositionUs - edit!.startUs(selected);
    final insideClip = clip != null && local >= 0 && local < clip.durationUs;
    final firstKey = clip?.firstKeyAtOrAfter(0) ?? 0;
    final endKey = clip?.firstKeyAtOrAfter(clip.durationUs) ?? 0;
    final cursorKey = clip?.firstKeyAtOrAfter(local) ?? 0;
    final texturePose = widget.playback.activePose;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Video clips',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (edit != null)
              IconButton(
                tooltip: 'Add overlay at playhead',
                onPressed: busy ? null : () => _add(overlay: true),
                icon: const TipIcon(Icons.layers_outlined),
              ),
            TextButton.icon(
              onPressed: busy ? null : _add,
              icon: const TipIcon(Icons.add),
              label: const Text('Add media'),
            ),
            IconButton(
              tooltip: 'Close video clips',
              onPressed: () => Navigator.pop(context),
              icon: const TipIcon(Icons.close),
            ),
          ],
        ),
        if (doc.canUndoVideoEdit || doc.canRedoVideoEdit)
          Row(
            children: [
              UndoButton(
                tooltip: 'Undo clip edit',
                icon: const TipIcon(Icons.undo),
                onPressed: !busy && doc.canUndoVideoEdit
                    ? () => _history(redo: false)
                    : null,
              ),
              IconButton(
                tooltip: 'Redo clip edit',
                icon: const TipIcon(Icons.redo),
                onPressed: !busy && doc.canRedoVideoEdit
                    ? () => _history(redo: true)
                    : null,
              ),
            ],
          ),
        if (error != null) Text(error!),
        if (busy) const LinearProgressIndicator(),
        if (clip != null && edit != null) ...[
          if (texturePose == null && previewError != null) Text(previewError!),
          SizedBox(
            height: 150,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: !_ticker.isActive ? null : _play,
              child: ColoredBox(
                color: Colors.black,
                child: RotatedBox(
                  quarterTurns: doc.galleryRotationQuarterTurns,
                  child: texturePose != null
                    ? Center(
                        child: AspectRatio(
                          aspectRatio: doc.width / doc.height,
                          child: ClipTexture(
                            player: widget.playback.active!,
                            pose: texturePose,
                          ),
                        ),
                      )
                    : RawImage(image: image, fit: BoxFit.contain),
                ),
              ),
            ),
          ),
          Row(
            children: [
              IconButton(
                onPressed: _play,
                tooltip: !_ticker.isActive ? 'Play video' : 'Pause video',
                icon: TipIcon(!_ticker.isActive ? Icons.play_arrow : Icons.pause),
              ),
              Expanded(
                child: FineSlider(
                  value: doc.videoPositionUs.toDouble(),
                  min: 0,
                  max: math.max(1, edit.durationUs - 1).toDouble(),
                  onChangeStart: (_) {
                    if (_ticker.isActive) _stop();
                  },
                  onChanged: (v) => _seek(v.round(), trackSelection: true),
                  onChangeEnd: (_) {
                    widget.changed();
                    seekDirty = false;
                  },
                ),
              ),
              Text(
                '${_seconds(doc.videoPositionUs)} / ${_seconds(edit.durationUs)} s',
              ),
            ],
          ),
          SizedBox(
            height: math.max(
              48.0,
              MediaQuery.textScalerOf(context).scale(16) + 32,
            ),
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: edit.clips.length,
              itemBuilder: (_, i) => Padding(
                key: ValueKey(edit.clips[i].id),
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  avatar: edit.isOverlay(i)
                      ? const TipIcon(Icons.layers_outlined, size: 16)
                      : null,
                  label: Text('${i + 1}. ${edit.clips[i].name}'),
                  selected: i == selected,
                  onSelected: (_) {
                    _stop();
                    selected = i;
                    final start = edit.startUs(i);
                    final position = doc.videoPositionUs;
                    final visible =
                        position >= start &&
                        position < start + edit.clips[i].durationUs;
                    _seek(edit.isOverlay(i) && visible ? position : start);
                  },
                ),
              ),
            ),
          ),
          ClipStrip(
            doc: doc, index: selected, enabled: !busy && !_ticker.isActive,
            preview: () {
              widget.preview(false);
              _preview();
            },
            commit: (next, at) => _commit(next, positionUs: at),
          ),
          Wrap(
            spacing: 8,
            children: [
              if (edit.assets[clip.assetId]!.kind == 'image')
                TextButton(
                  onPressed: () => _imageDuration(edit),
                  child: const Text('Image duration'),
                ),
              TextButton(
                onPressed: insideClip && local > 0
                    ? () => _split(edit, local)
                    : null,
                child: const Text('Split here'),
              ),
              if (edit.clips.indexed.where((pair) =>
                  edit.isOverlay(pair.$1) == edit.isOverlay(selected)).length > 1)
                IconButton(
                  tooltip: edit.isOverlay(selected) ? 'Arrange overlays' : 'Arrange clips',
                  onPressed: () => _arrangeTrack(edit),
                  icon: const TipIcon(Icons.reorder),
                ),
              if (edit.isOverlay(selected))
                PopupMenuButton<int>(
                  tooltip: 'Place overlay in layer stack',
                  icon: const TipIcon(Icons.layers_outlined),
                  initialValue: [
                    for (var i = 0; i < doc.layerCount; i++) doc.layerId(i),
                  ].indexWhere((id) => id == clip.abovePaintLayer),
                  itemBuilder: (_) => [
                    for (int i = doc.layerCount - 1; i >= 0; i--)
                      PopupMenuItem(
                        value: i,
                        child: Text('Above ${doc.layerName(i)}'),
                      ),
                    const PopupMenuItem(
                      value: -1,
                      child: Text('Below all paint'),
                    ),
                  ],
                  onSelected: (i) {
                    final anchor = i < 0 ? null : doc.layerId(i);
                    if (anchor != clip.abovePaintLayer)
                      _commit(edit.replace(selected, clip.placedAbove(anchor)));
                  },
                ),
              IconButton(
                tooltip: 'Duplicate clip',
                icon: const StudioIcon(StudioGlyph.duplicate),
                onPressed: edit.clips.length < 1000
                    ? () => _duplicate(edit)
                    : null,
              ),
              IconButton(
                tooltip: 'Go to clip time',
                icon: const TipIcon(Icons.schedule),
                onPressed: () => _goToTime(edit, local),
              ),
              TextButton(
                onPressed: () => _commit(edit.remove(selected)),
                child: const Text('Remove clip'),
              ),
            ],
          ),
          if (selected > 0 && !edit.isOverlay(selected))
            _FadeSlider(
              key: ValueKey(clip.id),
              duration: clip.transitionUs,
              maximum:
                  math.min(
                    clip.durationUs,
                    edit.clips[selected - 1].durationUs,
                  ) ~/
                  2,
              change: (v) =>
                  _commit(edit.replace(selected, clip.transition(v))),
            ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: insideClip ? () => _key(edit, clip, local) : null,
                child: const Text('Set transform key'),
              ),
              TextButton(
                onPressed: insideClip && cursorKey < endKey && clip.keys[cursorKey].timeUs == local
                    ? () => _commit(
                        edit.replace(selected, clip.withoutKey(local)),
                      )
                    : null,
                child: const Text('Remove key'),
              ),
              TextButton(
                onPressed: () =>
                    _seek(edit.startUs(selected) + (insideClip ? local : 0)),
                child: Text(
                  insideClip ? 'Clip time ${_seconds(local)} s' : 'Go to clip',
                ),
              ),
            ],
          ),
          if (firstKey < endKey)
            SizedBox(
              height: math.max(48.0, MediaQuery.textScalerOf(context).scale(16) + 32),
              child: ListView.separated(
                key: ValueKey('transform-keys-${clip.id}'),
                scrollDirection: Axis.horizontal,
                itemCount: endKey - firstKey,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (_, i) {
                  final key = clip.keys[firstKey + i];
                  return ActionChip(
                    label: Text('Key ${_seconds(key.timeUs)} s'),
                    onPressed: () {
                      _stop();
                      _seek(edit.startUs(selected) + key.timeUs);
                      _key(edit, clip, key.timeUs);
                    },
                  );
                },
              ),
            ),
        ],
      ],
    );
  }
}

Future<int?> _clipTimeDialog(
  BuildContext context, {
  required int initial,
  required int maximum,
  required String title,
  required String label,
  required String action,
}) {
  var value = (initial / 1e6).toString();
  return showDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final seconds = double.tryParse(value);
        final us =
            seconds != null &&
                seconds.isFinite &&
                seconds >= 0 &&
                seconds <= maximum / 1e6
            ? (seconds * 1e6).round()
            : null;
        final valid = us != null && us <= maximum;
        return AlertDialog(
          title: Text(title),
          content: TextFormField(
            initialValue: value,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: label),
            onChanged: (v) => update(() => value = v),
            onFieldSubmitted: (_) {
              if (valid) Navigator.pop(context, us);
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            IconButton(
              tooltip: action,
              icon: const TipIcon(Icons.check),
              onPressed: valid ? () => Navigator.pop(context, us) : null,
            ),
          ],
        );
      },
    ),
  );
}

class _FadeSlider extends StatefulWidget {
  const _FadeSlider({
    super.key,
    required this.duration,
    required this.maximum,
    required this.change,
  });
  final int duration, maximum;
  final ValueChanged<int> change;
  @override
  State<_FadeSlider> createState() => _FadeState();
}

class _FadeState extends State<_FadeSlider> {
  double? draft;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextButton.icon(
        icon: const TipIcon(Icons.edit_outlined, size: 16),
        label: Text(
          'Crossfade ${_seconds(draft?.round() ?? widget.duration)} s',
        ),
        onPressed: () async {
          final value = await _clipTimeDialog(
            context,
            initial: widget.duration,
            maximum: widget.maximum,
            title: 'Crossfade into clip',
            label: 'Crossfade seconds (up to ${widget.maximum / 1e6})',
            action: 'Apply transition',
          );
          if (mounted && value != null && value != widget.duration)
            widget.change(value);
        },
      ),
      FineSlider(
        value: (draft ?? widget.duration.toDouble()).clamp(
          0.0,
          widget.maximum.toDouble(),
        ),
        max: math.max(1, widget.maximum).toDouble(),
        onChanged: widget.maximum > 0 ? (v) => setState(() => draft = v) : null,
        onChangeEnd: (v) {
          widget.change(v.round());
          setState(() => draft = null);
        },
      ),
    ],
  );
}

class _ImageDurationDialog extends StatefulWidget {
  const _ImageDurationDialog(this.edit, this.index);
  final VideoEdit edit;
  final int index;
  VideoClip get clip => edit.clips[index];
  VideoAsset get asset => edit.assets[clip.assetId]!;
  @override
  State<_ImageDurationDialog> createState() => _ImageDurationState();
}

class _ImageDurationState extends State<_ImageDurationDialog> {
  late final b = TextEditingController(text: (widget.clip.durationUs / 1e6).toString());
  late final timelineStart = TextEditingController(
    text: (widget.edit.startUs(widget.index) / 1e6).toString(),
  );
  String? error;
  @override
  void dispose() {
    timelineStart.dispose();
    b.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => AlertDialog(
    scrollable: true,
    title: const Text('Image duration'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.edit.isOverlay(widget.index))
          TextField(
            controller: timelineStart,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Visible from (timeline seconds)',
            ),
          ),
        TextField(
          controller: b,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Visible for (seconds)',
          ),
        ),
        if (error != null) Text(error!),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(c),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final value = double.tryParse(b.text);
          const limit = maxVideoUs;
          if (value == null || !value.isFinite || value <= 0 || value > limit / 1e6) {
            setState(() => error = 'Enter a time within the allowed range.');
            return;
          }
          final from = widget.clip.sourceInUs;
          final end = (value * 1e6).round() + from;
          if (end <= from || end > limit) {
            setState(() => error = 'Enter a valid visible interval.');
            return;
          }
          try {
            int? overlayStart;
            if (widget.edit.isOverlay(widget.index)) {
              final seconds = double.tryParse(timelineStart.text);
              if (seconds == null ||
                  !seconds.isFinite ||
                  seconds < 0 ||
                  seconds > maxVideoUs / 1e6) {
                throw const FormatException(
                  'Enter a valid start on the timeline.',
                );
              }
              overlayStart = (seconds * 1e6).round();
            }
            if (from == widget.clip.sourceInUs &&
                end - from == widget.clip.durationUs &&
                (overlayStart == null ||
                    overlayStart == widget.edit.startUs(widget.index))) {
              Navigator.pop(c);
              return;
            }
            Navigator.pop(
              c,
              widget.edit.replace(
                widget.index,
                widget.clip.trim(from, end),
                overlayStartUs: overlayStart,
              ),
            );
          } on FormatException catch (e) {
            setState(() => error = e.message);
          }
        },
        child: const Text('Apply'),
      ),
    ],
  );
}

class _PoseDialog extends StatefulWidget {
  const _PoseDialog(
    this.local,
    this.clip,
    this.aspect,
    this.turns,
    this.load,
    this.previewFrame,
    this.blendedFrame,
    this.contextFrame,
    this.transitionWeight,
    this.paper,
    this.expanded,
    this.viewport,
    this.finish,
  );
  final Future<ui.Image?> Function(bool foreground) contextFrame;
  final Future<ui.Image> Function(ClipKey)? blendedFrame;
  final double transitionWeight;
  final Color paper;
  final bool expanded;
  final ClipCanvasViewport? viewport;
  final ValueChanged<ClipKey?> finish;
  final Future<Uint8List> Function(ClipKey) previewFrame;
  final double aspect;
  final int turns;
  final Future<ui.Image> Function() load;
  final int local;
  final VideoClip clip;
  @override
  State<_PoseDialog> createState() => _PoseState();
}

class _PoseState extends State<_PoseDialog> {
  late final pose = widget.clip.poseAt(widget.local);
  late double x = pose.x,
      y = pose.y,
      s = pose.scale,
      r = pose.rotation,
      o = pose.opacity;
  late ClipEasing ease =
      widget.clip.keys
          .where((k) => k.timeUs == widget.local)
          .firstOrNull
          ?.easing ??
      ClipEasing.linear;
  ui.Image? image, behind, inFront, blended;
  bool rendering = false, poseChanged = false;
  bool failed = false;
  late bool expanded = widget.expanded;
  bool navigating = false;
  Offset lastFocus = Offset.zero;
  double lastScale = 1, lastAngle = 0;
  ClipKey get draft => ClipKey(
    widget.local,
    ClipPose(x: x, y: y, scale: s, rotation: r, opacity: o),
    ease,
  );

  Future<void> previewComposition() async {
    final preview = widget.previewFrame(draft);
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        child: SafeArea(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: 'Back to placement',
                  icon: const TipIcon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              Expanded(
                child: Center(
                  child: FutureBuilder<Uint8List>(
                    future: preview,
                    builder: (_, result) {
                      if (result.hasError)
                        return const Text('Could not preview this frame.');
                      if (!result.hasData)
                        return const CircularProgressIndicator();
                      return RotatedBox(
                        quarterTurns: widget.turns,
                        child: Image.memory(
                          result.data!,
                          fit: BoxFit.contain,
                          width: double.infinity,
                          height: double.infinity,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  late Offset startFocus, startCenter;
  late double startScale, startRotation;

  @override
  void initState() {
    super.initState();
    if (widget.blendedFrame != null) {
      _renderBlend();
    } else {
      _loadFrame();
      _loadContext(false);
      _loadContext(true);
    }
  }

  Future<void> _renderBlend() async {
    final render = widget.blendedFrame;
    if (render == null) return;
    poseChanged = true;
    if (rendering) return;
    rendering = true;
    try {
      while (mounted && poseChanged) {
        poseChanged = false;
        try {
          final result = await render(draft);
          if (!mounted) {
            result.dispose();
            return;
          }
          blended?.dispose();
          setState(() {
            blended = result;
            failed = false;
          });
        } catch (error) {
          debugPrint('Could not preview blended clip: $error');
          if (mounted) setState(() => failed = true);
        }
      }
    } finally {
      rendering = false;
    }
  }

  void updatePose(VoidCallback change) {
    setState(change);
    _renderBlend();
  }

  Future<void> _loadContext(bool foreground) async {
    try {
      final result = await widget.contextFrame(foreground);
      if (result == null) return;
      if (!mounted) {
        result.dispose();
        return;
      }
      setState(() {
        if (foreground) {
          inFront = result;
        } else {
          behind = result;
        }
      });
    } catch (error) {
      debugPrint('Could not preview surrounding media: $error');
    }
  }

  Future<void> _loadFrame() async {
    try {
      final result = await widget.load();
      if (mounted) {
        setState(() => image = result);
      } else {
        result.dispose();
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    blended?.dispose();
    behind?.dispose();
    inFront?.dispose();
    image?.dispose();
    super.dispose();
  }

  Widget get placementPad => SizedBox(
    height: expanded ? double.infinity : 160,
    child: RotatedBox(
      quarterTurns: widget.viewport == null ? widget.turns : 0,
      child: _placementSurface,
    ),
  );

  Widget get _placementSurface => Center(
      child: AspectRatio(
        aspectRatio: widget.aspect,
        child: LayoutBuilder(
          builder: (_, bounds) {
            final size = bounds.biggest;
            final center = Offset(
              size.width * (.5 + x),
              size.height * (.5 + y),
            );
            return GestureDetector(
              key: const ValueKey('clip-placement-pad'),
              behavior: HitTestBehavior.opaque,
              onScaleStart: (d) {
                startFocus = d.localFocalPoint;
                startCenter = center;
                startScale = s;
                startRotation = r;
              },
              onScaleUpdate: (d) {
                final scale = (startScale * d.scale).clamp(.05, 20.0);
                final angle = (startRotation + d.rotation * 180 / math.pi)
                    .clamp(-3600.0, 3600.0);
                final delta = (angle - startRotation) * math.pi / 180;
                final arm = (startCenter - startFocus) * (scale / startScale);
                final position =
                    d.localFocalPoint +
                    Offset(
                      arm.dx * math.cos(delta) - arm.dy * math.sin(delta),
                      arm.dx * math.sin(delta) + arm.dy * math.cos(delta),
                    );
                updatePose(() {
                  x = (position.dx / size.width - .5).clamp(-4.0, 4.0);
                  y = (position.dy / size.height - .5).clamp(-4.0, 4.0);
                  s = scale;
                  r = angle;
                });
              },
              child: ClipRect(
                child: widget.blendedFrame != null
                    ? failed
                          ? const Center(child: Text('Preview unavailable'))
                          : blended == null
                          ? const Center(child: CircularProgressIndicator())
                          : RawImage(
                              key: const ValueKey('placement-composed'),
                              image: blended,
                              fit: BoxFit.fill,
                            )
                    : ColoredBox(
                        color: widget.paper,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (behind != null)
                              RawImage(
                                key: const ValueKey("placement-behind"),
                                image: behind,
                                fit: BoxFit.fill,
                              ),
                            image == null
                                ? Center(
                                    child: failed
                                        ? const Text('Preview unavailable')
                                        : const CircularProgressIndicator(),
                                  )
                                : Transform.translate(
                                    offset: center - size.center(Offset.zero),
                                    child: Transform.rotate(
                                      angle: r * math.pi / 180,
                                      child: Transform.scale(
                                        scale: s,
                                        child: Opacity(
                                          opacity: o * widget.transitionWeight,
                                          child: RawImage(
                                            image: image,
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                            if (inFront != null)
                              RawImage(
                                key: const ValueKey("placement-in-front"),
                                image: inFront,
                                fit: BoxFit.fill,
                              ),
                          ],
                        ),
                      ),
              ),
            );
          },
        ),
      ),
    );

  Widget slider(
    String name,
    double v,
    double lo,
    double hi,
    ValueChanged<double> change,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('$name  ${v.toStringAsFixed(2)}'),
      FineSlider(
        value: v,
        min: lo,
        max: hi,
        onChanged: (v) => updatePose(() => change(v)),
      ),
    ],
  );
  @override
  Widget build(BuildContext c) {
    if (expanded) {
      final controls = Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (widget.viewport != null)
            IconButton(
              tooltip: navigating ? 'Move clip' : 'Pan and zoom canvas',
              isSelected: navigating,
              icon: TipIcon(
                navigating ? Icons.open_with : Icons.pan_tool_outlined,
              ),
              onPressed: () => setState(() => navigating = !navigating),
            ),
          IconButton(
            tooltip: 'Transform settings',
            icon: const TipIcon(Icons.tune),
            onPressed: () => setState(() => expanded = false),
          ),
          IconButton(
            tooltip: 'Preview composed frame',
            icon: const TipIcon(Icons.visibility_outlined),
            onPressed: previewComposition,
          ),
          TextButton(
            onPressed: () => widget.finish(null),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => widget.finish(draft),
            child: const Text('Set key'),
          ),
        ],
      );
      if (widget.viewport case final viewport?) {
        return Stack(
          key: const ValueKey('canvas-clip-placement'),
          children: [
            Positioned(
              left: viewport.origin.dx,
              top: viewport.origin.dy,
              width: viewport.paper.width,
              height: viewport.paper.height,
              child: Transform.rotate(
                alignment: Alignment.topLeft,
                angle: viewport.rotation,
                child: placementPad,
              ),
            ),
            if (navigating)
              Positioned.fill(
                child: QuickFitSurface(
                  fit: viewport.fit,
                  interrupt: viewport.interrupt,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onScaleStart: (d) {
                      lastFocus = d.localFocalPoint;
                      lastScale = 1;
                      lastAngle = 0;
                    },
                    onScaleUpdate: (d) {
                      if (d.scale <= 0) return;
                      viewport.navigate(
                        lastFocus,
                        d.localFocalPoint,
                        d.scale / lastScale,
                        d.rotation - lastAngle,
                      );
                      lastFocus = d.localFocalPoint;
                      lastScale = d.scale;
                      lastAngle = d.rotation;
                    },
                    onScaleEnd: (_) => viewport.finishNavigation(),
                  ),
                ),
              ),
            Align(
              alignment: Alignment.topRight,
              child: Material(
                borderRadius: BorderRadius.circular(14),
                child: controls,
              ),
            ),
          ],
        );
      }
      return Dialog.fullscreen(
        child: SafeArea(
          child: Column(
            children: [
              controls,
              Expanded(child: placementPad),
            ],
          ),
        ),
      );
    }
    return AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('Clip transform')),
          IconButton(
            tooltip: 'Expand placement canvas',
            icon: const TipIcon(Icons.open_in_full),
            onPressed: () => setState(() => expanded = true),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            placementPad,
            slider('Horizontal offset', x, -4, 4, (v) => x = v),
            slider('Vertical offset', y, -4, 4, (v) => y = v),
            slider('Scale', s, .05, 20, (v) => s = v),
            slider('Rotation', r, -3600, 3600, (v) => r = v),
            slider('Opacity', o, 0, 1, (v) => o = v),
            DropdownButton<ClipEasing>(
              value: ease,
              isExpanded: true,
              items: [
                for (final e in ClipEasing.values)
                  DropdownMenuItem(value: e, child: Text(e.name)),
              ],
              onChanged: (e) {
                if (e != null) setState(() => ease = e);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => widget.finish(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => widget.finish(draft),
          child: const Text('Set key'),
        ),
      ],
    );
  }
}
