part of 'main.dart';

extension _VectorLayerActions on _DrawingPageState {
  Future<void> _writePaths(Future<bool> Function() action) async {
    if (!mounted || committingLayer || exiting) return;
    if (_awaitingInk && !await _afterInk()) return;
    if (!mounted) return;
    if (animationPlaying || doc.liveRecording || doc.hasFloatingMove) {
      _layerNotice('Finish placement or playback first.');
      return;
    }
    final target = doc;
    surface.currentState?.abort();
    _setLayerState(() => _committingPaths = true);
    try {
      final changed = await action();
      if (!mounted || !identical(doc, target)) return;
      if (changed) {
        _changed();
      } else {
        _layerNotice('The layer changed. Try again.');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is FormatException
                ? e.message
                : 'Could not update the SVG layer.',
          ),
        ),
      );
    } finally {
      if (mounted) _setLayerState(() => _committingPaths = false);
    }
  }

  Future<void> _importSvg() async {
    if (doc.layerCount >= Sketch.maxLayers) {
      _layerNotice('No free layers.');
      return;
    }
    final drawing = doc, layer = doc.layerId(doc.activeLayer);
    try {
      final file = await pickSvgFile();
      if (!mounted ||
          file == null ||
          !identical(drawing, doc) ||
          layer != doc.layerId(doc.activeLayer))
        return;
      await _addSvg(file.name, file.svg);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is FormatException ? e.message : 'Could not read the SVG file.',
            ),
          ),
        );
    }
  }

  Future<void> _addSvg(String name, String svg) => _writePaths(() {
    final drawing = doc;
    final source = VectorSource.importSvg(svg, drawing.documentSize);
    return drawing.commitVector(
      source,
      name: name.replaceFirst(RegExp(r'\.svg$', caseSensitive: false), ''),
      stillOpen: () => mounted && identical(drawing, doc),
    );
  });

  Future<void> _editPaths(int index) async {
    if (!doc.layerCapabilities(index).canEditPaths) return;
    final drawing = doc, source = doc.vectorSource(index)!;
    final edited = await editLayerPaths(context, source);
    if (edited == null || !mounted || source.metadata == edited.metadata)
      return;
    if (!identical(drawing, doc) ||
        index >= doc.layerCount ||
        !identical(source, doc.vectorSource(index))) {
      _layerNotice('The layer changed. Try again.');
      return;
    }
    await _writePaths(
      () => drawing.commitVector(
        edited,
        replace: index,
        stillOpen: () => mounted && identical(drawing, doc),
      ),
    );
  }

  Future<void> _exportSvg(int index) async {
    final source = doc.vectorSource(index);
    if (source == null) return;
    try {
      await deliverExport(
        context,
        ExportDestination.files,
        '${exportBaseName(doc.layerName(index))}.svg',
        utf8.encode(source.metadata),
        'image/svg+xml',
      );
    } catch (error) {
      if (mounted) _layerNotice('Could not save the SVG. Please retry.');
    }
  }

  void _transformSvg(int index) {
    if (_transform != null ||
        doc.hasFloatingMove ||
        doc.liveRecording ||
        !doc.layerCapabilities(index).canTransform) {
      _layerNotice('Choose a visible, unlocked SVG layer.');
      return;
    }
    final source = doc.vectorSource(index)!;
    surface.currentState?.abort();
    // Transform the whole layer. A painted selection must never cut a path.
    final r = source.bounds;
    final area = PixelSelection.rectangle(
      Rect.fromLTRB(
        r.left.floorToDouble(),
        r.top.floorToDouble(),
        r.right.ceilToDouble(),
        r.bottom.ceilToDouble(),
      ),
    );
    _setLayerState(() {
      _leaveLayerPicker();
      _finishModification();
      doc.selectLayer(index);
      doc.region = area;
      colorAction = null;
      drawingAction = null;
      _selectionPanelOpen = true;
      _implicitRegion = true;
      _lastTrayTool = TrayTool.transform;
      _transform = SelectionTransform(doc, source: area);
    });
  }

  void _applyTransform() {
    final tool = _transform;
    if (tool == null) return;
    if (tool.paths == null) return _finishTransform();
    if (!tool.current ||
        !tool.changed ||
        !identical(tool.paths, doc.vectorSource(doc.activeLayer))) {
      return _finishTransform(cancel: true);
    }
    final pose = tool.transform, drawing = doc, index = doc.activeLayer;
    _finishTransform(cancel: true);
    unawaited(
      _writePaths(
        () => drawing.transformVector(
          index,
          pose,
          stillOpen: () => mounted && identical(drawing, doc),
        ),
      ),
    );
  }
}
