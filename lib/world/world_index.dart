import 'dart:math' as math;
import 'dart:ui' show Rect;

/// An insertion-ordered spatial index of command footprints in world units.
///
/// A mark occupies one leaf regardless of its size or distance from the origin.
/// Every branch encloses its two children. Balancing by height bounds the cost
/// of appending a long stroke and undoing its tail even for coincident marks.
/// IDs are opaque. Re-add after undo appends in the new painter order.
final class WorldIndex {
  final _leaves = <int, _Leaf>{};
  _Node? _root;
  int _serial = 0;
  int _visited = 0;

  Rect? get extent => _root?.box;

  int get length => _leaves.length;

  /// Nodes whose bounds were tested, for diagnostics independent of timing.
  int get lastQueryVisits => _visited;

  /// [bounds] must enclose the complete rendered footprint, including any
  /// stroke radius, sampling dependencies and antialiasing margin.
  void add(int id, Rect bounds) {
    if (!bounds.isFinite || bounds.isEmpty) {
      throw ArgumentError.value(
        bounds,
        'bounds',
        'Expected a finite painted area.',
      );
    }
    if (_leaves.containsKey(id)) {
      throw ArgumentError.value(
        id,
        'id',
        'A command with this ID is already indexed.',
      );
    }
    final leaf = _Leaf(id, _serial++, bounds);
    _leaves[id] = leaf;
    final root = _root;
    if (root == null) {
      _root = leaf;
      return;
    }

    // Grow the tighter subtree. Heights break ties for coincident footprints.
    var adjacent = root;
    while (adjacent is _Branch) {
      final a = adjacent.a, b = adjacent.b;
      final costA = _growth(a.box, bounds), costB = _growth(b.box, bounds);
      adjacent = costA < costB || costA == costB && a.height <= b.height
          ? a
          : b;
    }
    final parent = adjacent.parent;
    final pair = _Branch(adjacent, leaf);
    if (parent == null) {
      _root = pair;
    } else {
      parent.replace(adjacent, pair);
      _refit(parent);
    }
  }

  /// Remove by identity without scanning the world or touching stored ink.
  void remove(int id) {
    final leaf = _leaves.remove(id);
    if (leaf == null) return;
    final pair = leaf.parent;
    if (pair == null) {
      _root = null;
      _serial = 0;
      _leaves.clear();
      return;
    }
    final sibling = identical(pair.a, leaf) ? pair.b : pair.a;
    final parent = pair.parent;
    if (parent == null) {
      _root = sibling..parent = null;
    } else {
      parent.replace(pair, sibling);
      _refit(parent);
    }
  }

  /// Fast reverse dependency check. No sorted array of all later marks.
  bool overlaps(Rect area) {
    if (!area.isFinite) throw ArgumentError.value(area, 'area');
    bool visit(_Node node) =>
        node.box.overlaps(area) &&
        (node is _Leaf ||
            (node is _Branch && (visit(node.a) || visit(node.b))));
    final root = _root;
    return root != null && !area.isEmpty && visit(root);
  }

  /// Return every positive-area intersection in original painter order.
  /// Exact rendering still needs the caller's ordered state and source data.
  List<int> query(Rect area) {
    _visited = 0;
    if (!area.isFinite) throw ArgumentError.value(area, 'area');
    final root = _root;
    if (root == null || area.isEmpty) return [];
    final box = root.box;
    if (area.left <= box.left &&
        area.right >= box.right &&
        area.top <= box.top &&
        area.bottom >= box.bottom) {
      _visited = 1;
      return _leaves.keys.toList();
    }

    final hits = <_Leaf>[];
    void visit(_Node node) {
      _visited++;
      if (!node.box.overlaps(area)) return;
      switch (node) {
        case _Leaf():
          hits.add(node);
        case _Branch():
          visit(node.a);
          visit(node.b);
      }
    }

    visit(root);
    // Coincident broad marks can cover the view even when it does not
    // contain their union. In that case map order is already exact.
    if (hits.length == _leaves.length) return _leaves.keys.toList();
    // BVH order is spatial. Blending and wet pickup require command order.
    if (hits.length > 1) hits.sort((a, b) => a.serial.compareTo(b.serial));
    return [for (final leaf in hits) leaf.id];
  }

  // Increment in half-perimeter favours nearby objects even on long narrow
  // strokes. Scale before subtraction to avoid overflow on finite extremes.
  static double _growth(Rect box, Rect incoming) =>
      math.max(0.0, box.left * .125 - incoming.left * .125) +
      math.max(0.0, box.top * .125 - incoming.top * .125) +
      math.max(0.0, incoming.right * .125 - box.right * .125) +
      math.max(0.0, incoming.bottom * .125 - box.bottom * .125);

  void _refit(_Branch? node) {
    while (node != null) {
      node.refresh();
      final parent = node.parent;
      final delta = node.a.height - node.b.height;
      if (delta.abs() > 1) {
        // Promote the tall child and move its shorter subtree to the other
        // side. There is no left/right ordering constraint on spatial nodes.
        final tall = (delta > 0 ? node.a : node.b) as _Branch;
        final other = delta > 0 ? node.b : node.a;
        final a = tall.a, b = tall.b;
        final move =
            a.height < b.height ||
                a.height == b.height &&
                    _growth(other.box, a.box) <= _growth(other.box, b.box)
            ? a
            : b;
        if (parent == null) {
          _root = tall..parent = null;
        } else {
          parent.replace(node, tall);
        }
        node.replace(tall, move);
        tall.replace(move, node);
        node.refresh();
        tall.refresh();
      }
      node = parent;
    }
  }
}

sealed class _Node {
  _Node(this.box, this.height);
  Rect box;
  int height;
  _Branch? parent;
}

final class _Leaf extends _Node {
  _Leaf(this.id, this.serial, Rect box) : super(box, 0);
  final int id, serial;
}

final class _Branch extends _Node {
  _Branch(this.a, this.b)
    : super(a.box.expandToInclude(b.box), 1 + math.max(a.height, b.height)) {
    a.parent = b.parent = this;
  }
  _Node a, b;

  void replace(_Node old, _Node next) {
    assert(identical(old, a) || identical(old, b));
    if (identical(old, a)) {
      a = next;
    } else {
      b = next;
    }
    next.parent = this;
  }

  void refresh() {
    box = a.box.expandToInclude(b.box);
    height = 1 + math.max(a.height, b.height);
    assert((a.height - b.height).abs() <= 2);
  }
}
