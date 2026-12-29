enum LayerPreviewBackground {
  canvas('Canvas color'),
  none('None'),
  checkerboard('Checkerboard'),
  black('Black'),
  white('White');

  const LayerPreviewBackground(this.label);
  final String label;
}

typedef LayerPreviewOptions = ({
  LayerPreviewBackground background,
  bool artworkOnly,
});

const defaultLayerPreviews = (
  background: LayerPreviewBackground.canvas,
  artworkOnly: false,
);
