import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'fine_slider.dart';
import 'photo_layer.dart';
import 'sketch.dart';

/// Scrubs a draft of the current image cel. Only the released scale is saved.
class PhotoScaleSlider extends StatefulWidget {
  const PhotoScaleSlider({
    super.key,
    required this.doc,
    required this.index,
    required this.onChanged,
    this.onPreview,
    this.visibleDocumentRect,
  });
  final Sketch doc;
  final int index;
  final VoidCallback onChanged;
  final VoidCallback? onPreview;
  final Rect Function()? visibleDocumentRect;

  @override
  State<PhotoScaleSlider> createState() => _PhotoScaleSliderState();
}

class _PhotoScaleSliderState extends State<PhotoScaleSlider> {
  late final doc = widget.doc;
  late final id = doc.layerId(widget.index);
  late double maximum = math.max(4, photo.scale * 2);
  PhotoLayer get photo => doc.layerPhoto(widget.index)!;
  double? draft;
  int revision = 0;
  ui.Picture? retainedArtwork;
  void endGesture() {
    revision++;
    // A render in flight releases its picture after its last tile finishes.
    if (!rendering) retainedArtwork?.dispose();
    retainedArtwork = null;
  }

  bool rendering = false, previewVisible = false, saving = false;
  String? error;

  void clearPreview() {
    if (!previewVisible) return;
    previewVisible = false;
    doc.clearPhotoPreview(id);
  }

  void cancel() {
    endGesture();
    clearPreview();
    setState(() => draft = null);
    widget.onPreview?.call();
  }

  @override
  void dispose() {
    endGesture();
    if (previewVisible) {
      clearPreview();
      final repaint = widget.onPreview;
      WidgetsBinding.instance.addPostFrameCallback((_) => repaint?.call());
    }
    super.dispose();
  }

  PhotoLayer scaled(PhotoLayer p, double value) =>
      p.positioned(p.x, p.y, value, p.angle);

  Future<void> preview() async {
    if (rendering) return;
    rendering = true;
    final source = photo;
    final session = revision;
    bool active() =>
        mounted &&
        session == revision &&
        draft != null &&
        !saving &&
        doc.activeLayer == widget.index &&
        identical(source, photo);
    ui.Picture? artwork;
    try {
      artwork = retainedArtwork ?? await source.recordArtwork();
      if (active()) retainedArtwork = artwork;
      while (active()) {
        final value = draft!;
        final tiles = await scaled(source, value).render(
          doc.width,
          doc.height,
          Sketch.tileSize,
          artwork: artwork,
          clip: widget.visibleDocumentRect?.call(),
        );
        if (!active()) break;
        doc.previewPhotoTiles(widget.index, tiles);
        previewVisible = true;
        widget.onPreview?.call();
        if (value == draft) break;
      }
    } catch (_) {
      if (active()) setState(() => error = 'Could not preview the image.');
    } finally {
      if (!identical(artwork, retainedArtwork)) artwork?.dispose();
      rendering = false;
      if (mounted && session != revision && draft != null && !saving) preview();
    }
  }

  Future<void> commit(double value) async {
    if (draft == null || saving) return;
    final index = widget.index, source = photo;
    final changed = widget.onChanged;
    endGesture();
    setState(() => saving = true);
    try {
      if (source.scale != value &&
          await doc.placePhoto(
            index,
            scaled(source, value),
            prepareCommit: () =>
                index < doc.layerCount &&
                doc.layerId(index) == id &&
                !doc.isLayerLocked(index) &&
                identical(doc.layerPhoto(index), source),
          )) {
        changed();
      }
      if (value >= maximum * .95 && (maximum * 2).isFinite) maximum *= 2;
    } catch (_) {
      if (mounted) error = 'Could not resize the image.';
    } finally {
      clearPreview();
      if (mounted) {
        setState(() {
          saving = false;
          draft = null;
        });
        widget.onPreview?.call();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = draft ?? photo.scale;
    maximum = math.max(maximum, value);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text(
              'Image scale ${(value * 100).round()}%',
              style: const TextStyle(fontSize: 12),
            ),
            Expanded(
              child: Listener(
                onPointerCancel: (_) {
                  if (!saving && draft != null) cancel();
                },
                child: FineSlider(
                  min: .0001,
                  max: maximum,
                  value: value.clamp(.0001, maximum),
                  onChanged: saving || doc.isLayerLocked(widget.index)
                      ? null
                      : (v) {
                          setState(() {
                            draft = v;
                            error = null;
                          });
                          preview();
                        },
                  onChangeEnd: commit,
                ),
              ),
            ),
          ],
        ),
        if (error != null) Text(error!),
      ],
    );
  }
}
