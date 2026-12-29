part of 'sketch.dart';

/// Borrow the latest editable mark. Scratch writes use the stroke editor's
/// copy-on-write boundary without opening a transaction in the document.
class InkReplay {
  InkReplay._(this._doc, this._mark);
  final Sketch _doc;
  final _Gesture _mark;
  int get seed => _mark.colorSeed;
  int get color => _mark.appearance.color;
  int get count => _mark.length;
  Iterable<RevealPoint> get accepted => _mark.points;

  static InkReplay? last(Sketch doc, int contact, int revision) {
    final mark = doc._strokes.lastOrNull;
    if (mark == null ||
        mark.brush == null ||
        mark.tool != DrawingTool.pen ||
        doc.contactId != contact ||
        mark.revision != revision ||
        !doc.canEditLastStroke ||
        !doc._onActiveCel(mark) ||
        doc.wetStroke ||
        !identical(mark.undoToken, doc.undoToken))
      return null;
    for (var i = 0; i < mark.length; i++) {
      if (mark.widthAt(i) != mark.diameter) return null;
    }
    return InkReplay._(doc, mark);
  }

  bool get valid =>
      !_doc.wetStroke &&
      _doc.artworkRevision == _mark.revision &&
      identical(_mark, _doc._strokes.lastOrNull) &&
      _doc._onActiveCel(_mark) &&
      identical(_doc.undoToken, _mark.undoToken);

  Sketch scratch(InkMode mode) {
    final copy = Sketch(width: _doc.width, height: _doc.height)
      ..inkMode = mode
      ..tool = _mark.tool
      ..nib = _mark.nib
      ..libraryBrush = LibraryBrush.fromPackage(_mark.brush!)
      ..size = _mark.diameter
      ..color = color
      ..tipOpacity = _mark.appearance.opacity;
    final target = copy._layers.first;
    target.cels[target.frameId] = _ReplayTiles(
      _mark.base,
      const {},
      _mark.layer.tiles,
    );
    return copy;
  }

  // Include tiles that only one path touched. Null is transparent black.
  ({int changed, int different}) measure(Sketch copy) {
    final tiles = copy._layers.first.tiles as _ReplayTiles;
    var changed = 0, different = 0;
    for (final key in {..._mark.base.keys, ...tiles.writes.keys}) {
      final live = _mark.layer.tiles[key];
      final before = _mark.base.containsKey(key) ? _mark.base[key] : live;
      final after = tiles[key];
      for (var i = 0; i < Sketch.tilePixels; i++) {
        final wanted = live?[i] ?? 0;
        if (wanted != (before?[i] ?? 0)) changed++;
        if (wanted != (after?[i] ?? 0)) different++;
      }
    }
    return (changed: changed, different: different);
  }
}
