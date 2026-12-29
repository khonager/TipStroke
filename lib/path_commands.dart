part of 'sketch.dart';

/// Edits carry *geometry*, never captured pixels. Resolving the command at
/// execution time lets consecutive pen contacts build on the previous edit.
sealed class PathCommand {
  const PathCommand();
  VectorSource? apply(VectorSource source);
}

final class AddPath extends PathCommand {
  AddPath(VectorMark geometry) : mark = geometry.copy();
  final VectorMark mark;

  @override
  VectorSource apply(VectorSource source) => source.append(mark);
}

final class PaintPath extends PathCommand {
  const PaintPath(this.at, this.color, {this.erase = false, this.selection});
  final Offset at;
  final Color color;
  final bool erase;
  final PixelSelection? selection;

  @override
  VectorSource? apply(VectorSource source) {
    // The fill tool can also paint inside an outlined, closed object. A
    // normal layer hit test would pass straight through a hollow centre.
    var hit = hitPath(source, at);
    if (!erase) {
      for (int i = source.length - 1; i > (hit ?? -1); i--) {
        final m = source.mark(i);
        if (m.fill == null && m.commands.contains('Z') && m.path.contains(at)) {
          hit = i;
          break;
        }
      }
    }
    if (hit == null ||
        (selection != null &&
            !selectedPaths(source, selection).contains(hit))) {
      return null;
    }
    if (erase)
      return removePaths(source, {hit}) ?? VectorSource.blank(source.size);
    final frame = source.frame();
    final target = frame.marks[hit];
    if ((target.fill != null || target.commands.contains('Z')) &&
        target.path.contains(at)) {
      target.fill = color;
    } else if (target.stroke != null) {
      target.stroke = color;
    } else {
      target.fill = color;
    }
    return VectorSource.fromFrame(frame);
  }
}

final class ErasePaths extends PathCommand {
  ErasePaths(Iterable<Offset> trail, this.radius, this.selection)
    : trail = List.unmodifiable(trail);
  final List<Offset> trail;
  final double radius;
  final PixelSelection? selection;

  @override
  VectorSource? apply(VectorSource source) {
    final hits = sweptPaths(source, trail, radius);
    if (hits.isEmpty) return null;
    final chosen = selection == null
        ? hits
        : hits.intersection(selectedPaths(source, selection));
    if (chosen.isEmpty) return null;
    return removePaths(source, chosen) ?? VectorSource.blank(source.size);
  }
}

final class MovePathNode extends PathCommand {
  const MovePathNode(this.source, this.index, this.point, this.delta);
  final VectorSource source;
  final int index;
  // A null point translates the complete object, preserving all its handles.
  final int? point;
  final Offset delta;
  @override
  VectorSource? apply(VectorSource current) {
    if (!identical(source, current) || delta == Offset.zero) return null;
    final frame = source.frame(), mark = frame.marks[index];
    for (var i = 0; i < mark.points.length; i++) {
      if (point == null || i == point) mark.points[i] += delta;
    }
    return VectorSource.fromFrame(frame);
  }
}

/// Whole-path selection is analogous to an object selection. It never cuts a
/// curve at the marquee or substitutes the paint proof for editable content.
extension PathEdits on Sketch {
  Future<bool> applyPathCommand(
    int index,
    PathCommand command, {
    bool Function()? stillOpen,
  }) async {
    if (!_validLayer(index) ||
        !layerCapabilities(index).canInkPaths ||
        stillOpen?.call() == false)
      return false;
    final source = vectorSource(index)!;
    final next = command.apply(source);
    if (next == null) return false;
    return commitVector(
      next,
      replace: index,
      stillOpen: stillOpen,
      appended: command is AddPath,
    );
  }

  Future<bool> editSelectedPaths({
    required bool copy,
    bool Function()? stillOpen,
  }) async {
    final i = activeLayer;
    if (!layerCapabilities(i).canInkPaths ||
        region == null ||
        selectedLayerCount != 1)
      return false;
    final source = vectorSource(i)!;
    final chosen = selectedPaths(source, region);
    if (chosen.isEmpty) return false;
    final next = copy
        ? copyPaths(source, chosen)!
        : removePaths(source, chosen) ?? VectorSource.blank(source.size);
    final result = await commitVector(
      next,
      replace: copy ? null : i,
      name: '${layerName(i)} copy',
      stillOpen: stillOpen,
    );
    if (result) region = null;
    return result;
  }
}
