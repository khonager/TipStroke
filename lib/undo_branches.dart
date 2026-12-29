part of 'sketch.dart';

/// Paths share edit objects. An edit's swap buffers always face away from
/// the current cursor, so only the two sides of a fork need to be traversed.
class UndoBranch {
  UndoBranch._(this._path, this._preview);
  final List<_Edit> _path;
  final _BranchPreview? _preview;
  Object get id => _path.last.token;
  int get length => _path.length;
  Uint32List? get pixels => _preview?.pixels;
  int get width => _preview?.width ?? 0;
  int get height => _preview?.height ?? 0;
}

typedef _BranchPreview = ({Uint32List pixels, int width, int height});

extension BranchHistory on Sketch {
  bool get hasBranches => _branches.isNotEmpty;
  Iterable<UndoBranch> get branches => _branches.reversed;
  int get historyWeight =>
      undoTileWeight + _redo.fold<int>(_branchWeight, (n, e) => n + e.weight);
  int get historyLength => _undo.length + _redo.length + _branchCount;
  Iterable<Object> get undoSteps => _undo.map((e) => e.token);

  // Take a small sample only when leaving an ending, never on pen input.
  // Don't pull compressed cels or media through the thumbnail sampler.
  _BranchPreview? _sampleEnding() {
    if (frameCount > 1 ||
        videoEdit != null ||
        _layers.length > 12 ||
        _layers.any((l) => l.photo != null || l.clipSourceId != null))
      return null;
    final scale = math.min(1.0, 48 / math.max(width, height));
    final w = math.max(1, (width * scale).round());
    final h = math.max(1, (height * scale).round());
    final pixels = Uint32List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        pixels[y * w + x] = compositePixel(
          ((x + .5) * width / w).floor(),
          ((y + .5) * height / h).floor(),
        );
      }
    }
    return (pixels: pixels, width: w, height: h);
  }

  void _clearHistory() {
    _forgetBranches();
    _undo.clear();
    _redo.clear();
    _undoWeight = 0;
  }

  void _forgetBranches() {
    _branches.clear();
    _endingPreview = null;
    _branchCount = _branchWeight = 0;
  }

  void _parkEnding() {
    _branches.add(UndoBranch._([..._undo, ..._redo.reversed], _endingPreview));
    _redo.clear();
    _endingPreview = null;
    if (_branches.length > 6) _branches.removeAt(0);
    _countAlternatives();
  }

  // Recount only at forks, eviction or explicit navigation. For a new
  // stroke on the current path the inactive suffixes are unchanged.
  void _countAlternatives() {
    final seen = <_Edit>{..._undo, ..._redo};
    _branchCount = _branchWeight = 0;
    for (final branch in _branches) {
      for (final edit in branch._path) {
        if (seen.add(edit)) {
          _branchCount++;
          _branchWeight += edit.weight;
        }
      }
    }
  }

  void _trimHistory() {
    final budget = undoBudgetTiles;
    while (_branches.isNotEmpty &&
        (historyLength > 256 || _undoWeight + _branchWeight > budget)) {
      _branches.removeAt(0);
      _countAlternatives();
    }
    while (_undo.length > 1 && (_undo.length > 256 || _undoWeight > budget)) {
      _undoWeight -= _undo.removeAt(0).weight;
    }
  }

  int _commonPrefix(UndoBranch branch) {
    var n = 0;
    while (n < _undo.length &&
        n < branch.length &&
        identical(_undo[n], branch._path[n])) {
      n++;
    }
    return n;
  }

  int editsAfterFork(UndoBranch branch) =>
      branch.length - _commonPrefix(branch);

  bool switchBranch(UndoBranch target) {
    if (!_branches.contains(target) ||
        _before != null ||
        _live != null ||
        _previewOwner != null ||
        hasFloatingMove)
      return false;
    final fork = _commonPrefix(target);
    final old = UndoBranch._([
      ..._undo,
      ..._redo.reversed,
    ], _redo.isEmpty ? _sampleEnding() : _endingPreview);
    _branches.remove(target);
    // Reuse ordinary swaps, including region and timeline bookkeeping.
    while (_undo.length > fork) {
      _undoStep();
    }
    _redo
      ..clear()
      ..addAll(target._path.skip(fork).toList().reversed);
    while (_redo.isNotEmpty) {
      redo();
    }
    _branches.add(old);
    _endingPreview = null;
    _countAlternatives();
    return true;
  }
}
