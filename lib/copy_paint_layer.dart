import 'sketch.dart';

/// Find an editable paint layer when importing an image or starting to draw
/// on an image layer in a saved Flutter project.
({bool available, String? notice}) prepareImageCopyForPainting(
  Sketch doc, {
  bool newCopy = false,
}) {
  // Older Flutter saves have no provenance marker. Only repair an initial
  // image selection there; an explicitly constrained paint layer stays active.
  if (!newCopy && doc.layerPhoto(doc.activeLayer) == null) {
    return (available: true, notice: null);
  }
  final layers = List<int>.generate(doc.layerCount, (i) => i);
  final photos = layers.where((i) => doc.layerPhoto(i) != null);
  if (photos.isEmpty) return (available: true, notice: null);

  // Reference strokes is an editing mode which clips every paint layer.
  // An intentional reference on a Flutter paint layer survives reopening.
  final reference = layers.where(doc.isReferenceLayer).firstOrNull;
  final releaseReference =
      reference != null && (newCopy || photos.contains(reference));
  bool writable(int i) =>
      doc.layerPhoto(i) == null &&
      doc.isLayerShown(i) &&
      doc.effectiveLayerOpacity(i) > 0 &&
      !doc.isLayerLocked(i) &&
      !doc.isAlphaLocked(i) &&
      (!doc.isReferenceLayer(i) || releaseReference) &&
      doc.layerClip(i) == null &&
      doc.layerFilter(i) == null &&
      doc.colorizeInputs(i) == null;

  String? notice;
  if (!writable(doc.activeLayer)) {
    // Preserve a selected writable layer at any stack position. When creating a
    // target, paint should be visible over the image as well as over bare paper.
    final topImage = photos.lastWhere(
      (i) =>
          doc.isLayerShown(i) &&
          doc.effectiveLayerOpacity(i) > 0 &&
          doc.photoAtFrame(i, doc.selectedFrame) != null,
      orElse: () => -1,
    );
    var target = layers.lastWhere(
      (i) => i > topImage && writable(i),
      orElse: () => -1,
    );
    if (target < 0 && doc.layerCount == Sketch.maxLayers) {
      // A full stack can still have an editable layer below an image.
      target = layers.lastWhere(writable, orElse: () => -1);
      if (target < 0) {
        return (
          available: false,
          notice:
              'All ${Sketch.maxLayers} layers are in use. In Layers, make a paint layer visible and unlocked, or free a layer to draw.',
        );
      }
    }
    if (target >= 0) {
      doc.selectLayer(target);
      notice = 'Drawing on ${doc.layerName(target)}.';
    } else {
      doc.selectLayer(doc.layerCount - 1);
      doc.addLayer();
      notice =
          'Added ${doc.layerName(doc.activeLayer)} for drawing above the image.';
    }
  }
  if (releaseReference) {
    doc.setReferenceLayer(reference, false);
    notice = [
      if (notice != null) notice,
      'Reference strokes are off for freehand drawing.',
    ].join(' ');
  }
  return (available: true, notice: notice);
}
