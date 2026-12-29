part of 'main.dart';

extension _VectorLayerActions on _DrawingPageState {
  Future<void> _paintPath(Offset point, int ink, {bool erase = false}) async {
    final target = doc, index = doc.activeLayer;
    if (target.layerCapabilities(index).target(LayerOperation.fill) !=
        LayerTarget.geometry) {
      _layerNotice('Choose a visible, unlocked SVG layer.');
      return;
    }
    await _writePaths(() async {
      final ok = await target.applyPathCommand(
        index,
        PaintPath(point, Color(ink), erase: erase, selection: target.region),
        stillOpen: () => mounted && identical(doc, target),
      );
      if (ok && mounted && !erase) {
        colors.record(ink);
        brushPrefs?.activity.record(['tool:Fill']);
      }
      return ok;
    }, unchanged: 'Tap a different path or the inside of a closed shape.');
  }

  Future<void> _writePaths(
    Future<bool> Function() action, {
    String unchanged = 'The layer changed. Try again.',
  }) async {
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
        _layerNotice(unchanged);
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
    if (!doc.layerCapabilities(index).canInkPaths) return;
    doc.selectLayer(index);
    if (!await _select(DrawingTool.select) || !mounted) return;
    _changeDetail(PathDetail.nodes);
  }

  void _changeDetail(PathDetail? detail) {
    surface.currentState?.abort();
    _setLayerState(() {
      _pathDetail = detail;
      doc.region = null;
      _finishModification();
    });
    if (detail == PathDetail.nodes)
      _layerNotice('Tap a path, then drag it or its points');
  }

  Future<bool> _offerPaintCopy() async {
    final drawing = doc, i = doc.activeLayer;
    if (drawing.paintCopyUnavailableReason(i) case final reason?) {
      _layerNotice(reason);
      return false;
    }
    final source = drawing.vectorSource(i);
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Make paint copy?'),
        content: const Text(
          'This tool works on pixels. Keep the editable SVG hidden and use a separate paint layer for this effect.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Make paint copy'),
          ),
        ],
      ),
    );
    if (accepted != true ||
        !mounted ||
        !identical(doc, drawing) ||
        drawing.activeLayer != i ||
        !identical(source, doc.vectorSource(i)) ||
        !drawing.makePaintCopy(i))
      return false;
    _changed();
    return true;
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

  void _transformSvg(int index, {bool useSelection = false}) {
    if (_transform != null ||
        doc.hasFloatingMove ||
        doc.liveRecording ||
        !doc.layerCapabilities(index).canTransform) {
      _layerNotice('Choose a visible, unlocked SVG layer.');
      return;
    }
    if (useSelection && doc.selectedLayerCount > 1) {
      _layerNotice('Choose a single SVG layer.');
      return;
    }
    final source = doc.vectorSource(index)!;
    surface.currentState?.abort();
    final indices = useSelection && doc.region != null
        ? selectedPaths(source, doc.region)
        : null;
    final r = indices == null ? source.bounds : pathBounds(source, indices);
    if (r == null || r.isEmpty) {
      _layerNotice('No path selected');
      return;
    }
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
      if (indices == null) doc.region = area;
      colorAction = null;
      drawingAction = null;
      _selectionPanelOpen = true;
      _implicitRegion = indices == null;
      _lastTrayTool = TrayTool.transform;
      _transform = SelectionTransform(doc, source: area, pathIndices: indices);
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
    final indices = tool.pathIndices;
    if (committingLayer) return;
    // The projection is asynchronous. Keep the moved artwork on the paper
    // until its replacement has actually reached the document.
    bool current() => mounted && identical(drawing, doc) && identical(_transform, tool);
    unawaited(
      _writePaths(() async {
        final changed = await drawing.transformVector(
          index,
          pose,
          objects: indices,
          stillOpen: current,
        );
        if (changed && current()) {
          surface.currentState?.holdPathPreview(tool);
          _finishTransform(cancel: true);
        }
        return changed;
      }),
    );
  }
}
