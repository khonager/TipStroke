part of 'world_book.dart';

/// Reconstruct an optional print proof, in a private coordinate system
/// enlarged by [density]. Different grain samples, wet pickup, pressure
/// transfer and coverage can produce a *different* painting. The default
/// export always preserves the original pigment, including prior blending.
extension WorldProof on WorldBook {
  Future<WorldBook> printProof(
    Rect area,
    int density, {
    void Function()? check,
    WorldExportProgress? progress,
  }) async {
    if (adaptive)
      throw UnsupportedError('Adaptive drawings preserve captured washes');
    if (density < 1 || area.isEmpty || !area.isFinite)
      throw ArgumentError('Invalid proof region');
    await settled;
    if (_closed) throw StateError('Closed canvas');
    final rev = revision;
    void guard() {
      check?.call();
      if (isClosed || rev != revision)
        throw StateError('Drawing changed during proof');
    }

    guard();
    final d = density.toDouble();
    List<RevealPoint> zoom(List<RevealPoint> samples) => [
      for (final s in samples)
        (
          point: s.point * d,
          pressure: s.pressure,
          direction: s.direction,
          tilt: s.tilt,
          speed: s.speed,
          micros: s.micros,
        ),
    ];
    // Traverse backwards. A stroke reaching the window may have picked up
    // pigment before entering it. Reconstruct its entire ordered dependency
    // chain, never reset the brush at an export band edge.
    final requested = WorldIndex()..add(-1, area.inflate(2 / d));
    final actions = <int>[];
    final cells = <_Cell>{};
    WorldStroke scale(WorldStroke cmd) => WorldStroke(
      brush: cmd.brush,
      samples: zoom(cmd.samples),
      seed: cmd.seed,
      color: cmd.color,
      width: cmd.width * d,
      opacity: cmd.opacity,
    );
    for (int i = _position - 1; i >= 0; i--) {
      guard();
      final step = _disk?.records[i];
      final item = step == null ? _commands[i] : null;
      if (step?.kind == 'edit' || item is _EditLogo) continue;
      final box =
          step?.bounds ??
          (item is _Geometry ? item.bounds : (item as WorldStroke).bounds);
      if (step?.kind == 'logo' || step?.kind == 'line' || item is _Geometry) {
        if (box.inflate(2 / d).overlaps(area)) actions.add(i);
        continue;
      }
      if (!requested.overlaps(box)) continue;
      requested.add(i, box);
      actions.add(i);
      if (persistent) continue;
      final scaled = scale(item as WorldStroke);
      final r = scaled.bounds;
      // Complete preflight: both the per-contact scratch and the union
      // of retained pigment tiles are bounded. No silent density downgrade.
      for (
        var y = (r.top / _side).floor();
        y < (r.bottom / _side).ceil();
        y++
      ) {
        for (
          var x = (r.left / _side).floor();
          x < (r.right / _side).ceil();
          x++
        ) {
          cells.add((x, y));
          if (cells.length > WorldStroke.scratchTiles) {
            throw UnsupportedError(
              'Wet proof exceeds its memory budget. Export the saved pigment or a smaller region.',
            );
          }
        }
      }
    }
    final WorldBook printBook;
    if (_disk != null) {
      final tmp = await Directory.systemTemp.createTemp('wash-proof-');
      try {
        printBook = await WorldBook.open(
          tmp,
          tileCapacity: _disk.cap,
          onStage: (_) => guard(),
        );
        printBook._proofScratch = tmp;
      } catch (_) {
        await tmp.delete(recursive: true);
        rethrow;
      }
    } else {
      printBook = WorldBook();
    }
    try {
      progress?.beginRemix(actions.length);
      for (final i in actions.reversed) {
        guard();
        final item = _disk == null
            ? (_commands[i] is _Geometry ? _at(i) : _commands[i])
            : _disk.records[i].kind == 'wash'
            ? await _disk.wet(i)
            : await _disk.geometry(i);
        guard();
        if (item is _Line) {
          await printBook.pen(
            zoom(item.samples),
            color: item.color,
            width: item.width * d,
          );
        } else if (item is _Logo) {
          await printBook.addLogo(
            item.id,
            item.source,
            item.origin * d,
            scale: item.scale * d,
          );
        } else {
          await printBook.wash(scale(item as WorldStroke));
        }
        progress?.remixed++;
      }
      guard();
      printBook._layers = layers;
      return printBook;
    } catch (_) {
      await printBook.close();
      rethrow;
    }
  }

  Future<void> exportProof(
    IOSink out,
    Rect area,
    int density, {
    void Function()? check,
    WorldExportProgress? progress,
  }) async {
    final printBook = await printProof(
      area,
      density,
      check: check,
      progress: progress,
    );
    try {
      await printBook.export(
        out,
        Rect.fromPoints(
          area.topLeft * density.toDouble(),
          area.bottomRight * density.toDouble(),
        ),
        1,
        check: check,
        progress: progress,
      );
    } finally {
      await printBook.close();
    }
  }
}
