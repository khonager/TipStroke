part of 'sketch.dart';

class _EraseTarget {
  _EraseTarget(this.layer, this.photo, this.mask);

  final _Layer layer;
  final PhotoLayer? photo;
  final PhotoMaskCoverage? mask;
  final _TileState before = {};
}

extension _MultiLayerErase on Sketch {
  bool _beginMultiErase() {
    final reference = _layers.any((layer) => layer.reference);
    final targets = <_EraseTarget>[];
    for (final layer in _selectedLayers) {
      if ((!mediaDrawingActive && layer.backgroundTiles == null) ||
          !layer.visible ||
          layer.opacity <= 0 ||
          layer.locked ||
          layer.alphaLocked ||
          layer.reference) {
        continue;
      }
      final photo = layer.activePhoto;
      if (layer.photo != null && (photo == null || reference)) continue;
      targets.add(
        _EraseTarget(
          layer,
          photo,
          photo == null ? null : PhotoMaskCoverage(width, height),
        ),
      );
    }
    if (targets.isEmpty) return false;
    _eraseTargets = targets;
    return true;
  }

  void _forEraseTargets(void Function() paint) {
    final rootBefore = _before, rootBase = _strokeBase;
    final paintInside = _inside;
    try {
      for (final target in _eraseTargets!) {
        _eraseTarget = target;
        _before = target.before;
        _strokeBase = rootBase == null ? null : target.before;
        _imageErase = target.photo;
        _photoMask = target.mask;
        _inside = target.photo == null && paintInside;
        paint();
      }
    } finally {
      _eraseTarget = null;
      _before = rootBefore;
      _strokeBase = rootBase;
      _imageErase = null;
      _photoMask = null;
      _inside = paintInside;
    }
  }

  void _cancelMultiErase() {
    final targets = _eraseTargets;
    _eraseTargets = null;
    if (targets == null) return;
    for (final target in targets) {
      _swapTiles(target.layer, target.before);
      target.mask?.dispose();
    }
  }

  bool _commitMultiErase(Map<_Layer, _PhotoPlacement> photos) {
    final targets = _eraseTargets!;
    _eraseTargets = null;
    _before = null;
    _strokeBase = null;
    _last = null;
    _inside = false;
    _pixelAnchor = null;
    _magnet = null;
    _referenceTransaction = null;
    _strokeReference = null;
    final cel = frameId(selectedFrame);
    final changes = <void Function()>[];
    var weight = 0;
    for (final target in targets) {
      target.mask?.dispose();
      final layer = target.layer;
      final before = target.before;
      if (target.photo != null) {
        _swapTiles(layer, before);
        final replacement = photos[layer];
        if (replacement == null) continue;
        final swap = _swapPhotoPlacement(
          layer,
          layer.frameId,
          replacement.photo,
          replacement.tiles,
        );
        weight += math.max(layer.tiles.length, replacement.tiles.length);
        swap();
        changes.add(swap);
      } else if (before.isNotEmpty) {
        for (final key in before.keys) {
          final tile = layer.tiles[key];
          if (tile != null && !tile.any((pixel) => pixel != 0)) {
            layer.tiles.remove(key);
          }
        }
        weight += before.length;
        changes.add(() => _swapTiles(layer, before));
      }
    }
    if (changes.isEmpty) return false;
    _remember(weight, () {
      final frame = _frames.indexWhere((f) => f.id == cel);
      if (frame >= 0) selectFrame(frame);
      for (final change in changes) {
        change();
      }
    });
    return true;
  }

  Future<bool> _finishMixedErase() async {
    final targets = _eraseTargets!;
    final w = width, h = height;
    final frame = frameId(selectedFrame);
    final photos = <_Layer, _PhotoPlacement>{};
    try {
      for (final target in targets) {
        final photo = target.photo;
        if (photo == null || target.before.isEmpty) continue;
        final source = sourceMaskFromCanvas(photo, target.mask!);
        try {
          if (source.keys.isEmpty) continue;
          final next = await photo.editedMask([
            PhotoMaskStroke(const [], 1, false, coverage: source),
          ]);
          if (_eraseTargets != targets) return false;
          final tiles = await next.render(w, h, Sketch.tileSize);
          if (_eraseTargets != targets) return false;
          photos[target.layer] = (photo: next, tiles: _layerTileKeys(tiles));
        } finally {
          source.dispose();
        }
      }
      if (width != w || height != h || frameId(selectedFrame) != frame) {
        return false;
      }
      return _commitMultiErase(photos);
    } finally {
      if (_eraseTargets == targets) cancel();
    }
  }
}

typedef _PhotoPlacement = ({PhotoLayer photo, Map<int, Uint32List> tiles});
