import 'dart:typed_data';

/// The cel owns coverage. The layer supplies the same RGB to every cel.
int linkedPaintPixel(int pixel, int? color) => color == null || pixel == 0
    ? pixel
    : (pixel & 0xff000000) | (color & 0xffffff);

Uint32List? linkedPaintTile(Uint32List? tile, int? color) {
  if (tile == null || color == null) return tile;
  Uint32List? painted;
  for (var i = 0; i < tile.length; i++) {
    final pixel = tile[i];
    final next = linkedPaintPixel(pixel, color);
    if (next != pixel) (painted ??= Uint32List.fromList(tile))[i] = next;
  }
  return painted ?? tile;
}
