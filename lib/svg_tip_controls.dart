part of 'main.dart';

// These tools produce native SVG marks. The raster library stays intact,
// including its active brush, groups, adjustments and eraser presets.
const _pathPens = {
  PathBrushKind.pen: ('Round pen', Icons.edit_outlined),
  PathBrushKind.line: ('Line', Icons.horizontal_rule),
  PathBrushKind.rectangle: ('Rectangle', Icons.crop_square),
  PathBrushKind.ellipse: ('Ellipse', Icons.circle_outlined),
};

extension _PathTipControls on _DrawingPageState {
  String get _pathLabel => 'SVG · ${_pathPens[_pathPen]!.$1}';

  Future<void> _selectPathPen(PathBrushKind kind) async {
    if (!doc.onPathLayer ||
        !await _select(lastDrawingTip) ||
        !mounted ||
        !doc.onPathLayer)
      return;
    _setLayerState(() {
      _pathPen = kind;
      _tipName.value = _pathLabel;
    });
  }

  Future<void> _paintTipsForSvg() async {
    if (_awaitingInk && !await _afterInk()) return;
    if (_photoSession != null && !await _finishPhotoTransform()) return;
    if (!mounted || !doc.onPathLayer || committingLayer || exiting) return;
    if (animationPlaying || doc.liveRecording || doc.hasFloatingMove) {
      _layerNotice('Finish placement or playback first.');
      return;
    }
    if (doc.layerCount >= Sketch.maxLayers) {
      _layerNotice('Select a paint layer in Layers to use paint tips.');
      return;
    }
    final target = doc, layer = doc.layerId(doc.activeLayer);
    surface.currentState?.abort();
    final add = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paint tips need a paint layer'),
        content: const Text(
          'Use watercolor, textured brushes and imported tips on a new layer above this SVG. The original paths stay visible and editable.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Add paint layer'),
          ),
        ],
      ),
    );
    if (!mounted ||
        add != true ||
        !identical(doc, target) ||
        layer != doc.layerId(doc.activeLayer) ||
        !doc.onPathLayer ||
        committingLayer ||
        exiting ||
        animationPlaying ||
        doc.liveRecording ||
        doc.hasFloatingMove)
      return;
    if (!doc.addLayer()) {
      _layerNotice('Could not add a paint layer.');
      return;
    }
    _changed();
    if (!await _select(lastDrawingTip) || !mounted || doc.onPathLayer) return;
    if (brushPrefs != null) {
      _clearTipName();
      _setLayerState(() {
        _openGroup = 'current';
        _expandedTips = true;
        _tipNavigation++;
      });
    }
  }

  List<Widget> _pathButtons({required bool tablet}) {
    Widget control(PathBrushKind kind) {
      final (name, icon) = _pathPens[kind]!;
      final label = 'SVG · $name';
      bool active() =>
          doc.onPathLayer && _drawingTipSelected && _pathPen == kind;
      final selected = active();
      return Tooltip(
        message: label,
        excludeFromSemantics: true,
        triggerMode: TooltipTriggerMode.manual,
        child: Semantics(
          button: true,
          selected: selected,
          identifier: selected ? 'editor-current-tip' : null,
          label: label,
          hint: 'Tap to select. Tap again or hold for size and opacity.',
          child: GestureDetector(
            key: ValueKey('svg-pen-${kind.name}'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (!selected) {
                _selectPathPen(kind);
              } else if (_adjustingTip != null) {
                _closeTipControls();
              } else {
                _setLayerState(() => _tipControlsOpen = true);
              }
            },
            onLongPressStart: (_) => _holdTip(
              kind,
              isSelected: active,
              select: () => _selectPathPen(kind),
            ),
            onLongPressMoveUpdate: (e) =>
                _moveTipAdjustment(kind, e.globalPosition),
            onLongPressEnd: (_) => _tipDrag.finish(),
            onLongPressCancel: _tipDrag.finish,
            child: Container(
              margin: const EdgeInsets.all(2),
              padding: const EdgeInsets.all(3),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: selected
                    ? Border.all(color: canvasAccent, width: 2)
                    : null,
              ),
              child: ExcludeSemantics(
                child: UprightControl(
                  rotateLayout: tablet,
                  child: TipDockReadout(
                    value: _tipValue,
                    selected: selected,
                    child: TipIcon(icon, size: 21),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return [
      control(PathBrushKind.pen),
      IconButton(
        key: const ValueKey('svg-paint-tips'),
        onPressed: _paintTipsForSvg,
        tooltip: 'Paint tips · Add paint layer',
        icon: const UprightControl(
          child: TipIcon(Icons.brush_outlined, size: 21),
        ),
      ),
      for (final kind in _pathPens.keys.skip(1)) control(kind),
    ];
  }
}
