import 'sketch.dart';
import 'sketch_store.dart';

typedef _PageEdit = ({String id, Object step});
typedef ParkedPage = ({Sketch doc, SketchStore store, int cost});

/// Keep recent undo closures with the document that owns their sparse tiles.
/// The order carries opaque tokens, never closures that keep evicted pages alive.
class PageHistory {
  final _pages = <String, ParkedPage>{};
  final _undo = <_PageEdit>[], _redo = <_PageEdit>[];
  static const _budget = 12 * 1024 * 1024;
  bool? pendingRedo;
  ParkedPage? take(String id) => _pages.remove(id);

  void remember(String id, Object? step) {
    if (step == null) return;
    _undo.add((id: id, step: step));
    if (_undo.length > 128) _undo.removeAt(0);
    _redo.clear();
  }

  String? target(String active, Sketch doc, {required bool redo}) {
    final stack = redo ? _redo : _undo;
    while (stack.isNotEmpty) {
      final last = stack.last;
      final page = last.id == active ? doc : _pages[last.id]?.doc;
      if (page != null &&
          identical(last.step, redo ? page.redoToken : page.undoToken))
        return last.id;
      stack.removeLast();
    }
    return null;
  }

  void apply(String id, Sketch doc, {required bool redo}) {
    final source = redo ? _redo : _undo, dest = redo ? _undo : _redo;
    final step = redo ? doc.redoToken : doc.undoToken;
    if (step == null) return;
    if (source.lastOrNull == (id: id, step: step)) source.removeLast();
    if (redo) {
      doc.redo();
    } else {
      doc.undo();
    }
    dest.add((id: id, step: step));
  }

  void park(
    String id,
    Sketch doc,
    SketchStore store, {
    required String destination,
  }) {
    if (!doc.canUndo && !doc.canRedo) return;
    final cost = doc.parkedPageBytes;
    if (cost > _budget) return;
    _pages[id] = (doc: doc, store: store, cost: cost);
    int total = 0;
    for (final page in _pages.values) {
      total += page.cost;
    }
    for (final key in _pages.keys.toList()) {
      if (total <= _budget && _pages.length <= 3) break;
      if (key != destination) total -= _pages.remove(key)!.cost;
    }
  }

  void forget(String id) {
    _pages.remove(id);
    _undo.removeWhere((edit) => edit.id == id);
    _redo.removeWhere((edit) => edit.id == id);
  }

  void releasePages() => _pages.clear();
}
