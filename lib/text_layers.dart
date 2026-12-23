part of 'sketch.dart';

extension TextLayers on Sketch {
  Lettering? lettering(int i) => _layers[i].lettering;

  bool convertTextToPaint(int i) =>
      _validLayer(i) &&
      !isUserLocked(i) &&
      _changeLayer<Lettering?>(
        i,
        null,
        (l) => l.lettering,
        (l, v) => l.lettering = v,
      );

  /// Keep an editable recipe and a sparse raster proof. No source font needs
  /// to travel with the drawing for the recipient to see the artwork.
  bool commitText(
    Lettering value,
    Map<int, Uint32List> pixels, {
    int? replace,
  }) {
    if (pixels.isEmpty ||
        pixels.length > undoBudgetTiles ||
        value.text.trim().isEmpty)
      return false;
    final tiles = <int, Uint32List>{};
    for (final e in pixels.entries) {
      if (e.key < 0 ||
          e.key >= tileCount ||
          e.value.length != Sketch.tilePixels)
        return false;
      tiles[e.key ~/ columns * Sketch._stride + e.key % columns] = e.value;
    }
    if (replace == null) {
      return _insertLayer(
        _Layer(name: 'Text')
          ..lettering = value
          ..backgroundTiles = tiles,
      );
    }
    if (!_validLayer(replace)) return false;
    final layer = _layers[replace];
    if (layer.lettering == null || layer.userLocked) return false;
    cancel();
    var other = tiles;
    var recipe = value;
    void swap() {
      _touchLayerAppearance(layer);
      final previous = layer.lettering!, old = layer.tiles;
      if (layer.backgroundTiles != null) {
        layer.backgroundTiles = other;
      } else {
        layer.cels[layer.frameId] = other;
      }
      layer.lettering = recipe;
      other = old;
      recipe = previous;
      _touchLayerAppearance(layer);
    }

    swap();
    _remember(math.max(other.length, tiles.length), swap);
    return true;
  }
}
