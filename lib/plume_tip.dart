part of 'sketch.dart';

extension _PlumeStroke on Sketch {
  void _plumeDab(
    LibraryBrush brush,
    Offset center,
    double pressure,
    double bearing,
    int index,
  ) {
    final p = brush.plume!;
    final size = math.max(
      1.0,
      _strokeDiameter /
          _dabPixelSize *
          brush.widthAt(pressure) *
          brush.widthAtSpeed(strokeSpeed, _strokeDiameter),
    );
    final alpha = brush.opacityAt(pressure);
    final pigment = color;
    // Stable through Undo, replay, changes of ink and changes of sample rate.
    var seed = (index + 1) * 0x45d9f3b;
    double noise() {
      seed = (1664525 * seed + 1013904223) & 0xffffffff;
      return seed / 4294967296;
    }

    final axis = p.fire ? const Offset(0, -1) : Offset.fromDirection(bearing);
    final across = Offset(-axis.dy, axis.dx);
    final hot = p.coreColor ?? Sketch.blend(pigment, 0xffffffff, .96);
    final light = p.glowColor ?? Sketch.blend(pigment, 0xffffffff, .38);
    final selection = region;
    final copies = aids.mirrorCopies;
    // A lock usually stays in one tile for many adjacent samples. Reuse
    // that writable tile until crossing a boundary. Constrained layers
    // still require the regular pixel path.
    final layer = _paintingLayer;
    final direct =
        selection == null &&
        !_inside &&
        !layer.locked &&
        !layer.alphaLocked &&
        !layer.reference &&
        layer.linkedColor == null &&
        !hasReferenceLayer &&
        mediaDrawingActive;
    var lastKey = -1;
    late Uint32List tile;
    void put(int x, int y, int ink, double weight) {
      if (x < 0 ||
          y < 0 ||
          x >= width ||
          y >= height ||
          weight < .002 ||
          selection != null && !selection.contains(x, y))
        return;
      if (!direct) {
        _write(x, y, _inkOver(read(x, y), ink, weight));
        return;
      }
      final key =
          (y ~/ Sketch.tileSize) * Sketch._stride + x ~/ Sketch.tileSize;
      final offset =
          (y % Sketch.tileSize) * Sketch.tileSize + x % Sketch.tileSize;
      if (key != lastKey) {
        final existing = layer.tiles[key];
        final old = existing?[offset] ?? 0;
        final value = Sketch.blend(old, ink, weight);
        if (value == old) return;
        tile = _writableStrokeTile(layer.tiles, key, existing);
        lastKey = key;
        _touch(key);
        tile[offset] = value;
      } else {
        tile[offset] = Sketch.blend(tile[offset], ink, weight);
      }
    }

    // Scan each lock along its dominant axis. A subpixel hair shares its
    // energy between adjacent pixels, even at shallow angles.
    void sweep(
      Offset root,
      Offset vector,
      double radius,
      double bow,
      double wave,
      double phase,
      int ink,
      double strength, {
      bool flame = false,
      bool soft = false,
    }) {
      for (var i = 0; i < copies; i++) {
        final a = i == 0 ? root : aids.copyPoint(root, i, documentSize);
        final d = i == 0
            ? vector
            : aids.copyPoint(root + vector, i, documentSize) - a;
        _desk?.band(documentSize, a, a + d, radius, 0);
        final vertical = d.dy.abs() > d.dx.abs();
        final start = vertical ? a.dy : a.dx, side = vertical ? a.dx : a.dy;
        final run = vertical ? d.dy : d.dx, drift = vertical ? d.dx : d.dy;
        final length = math.max(1.0, run.abs());
        final sign = run < 0 ? -1 : 1;
        final end = start + sign * length;
        final limit = vertical ? height : width,
            crossLimit = vertical ? width : height;
        final first = math.min(start, end).floor().clamp(0, limit);
        final last = math.max(start, end).ceil().clamp(0, limit);
        final projection = math.sqrt(1 + drift * drift / (length * length));
        final orientation = (vertical ? -sign : sign) * projection;
        for (var j = first; j < last; j++) {
          final t = ((j + .5 - start) * sign / length).clamp(0.0, 1.0);
          final u = 1 - t;
          final bend = bow * 4 * t * u + wave * t * math.sin(phase + t * 8);
          final mid = side + drift * t + orientation * bend;
          final r =
              radius *
              projection *
              (flame
                  ? math.sqrt(u) *
                        (.68 +
                            .26 * math.sin(t * 11 + phase) +
                            .12 * math.sin(t * 19))
                  : u * (1 + .8 * t));
          final span = flame ? r * 2.7 : r;
          final left = (mid - span - .5).floor().clamp(0, crossLimit);
          final right = (mid + span + .5).ceil().clamp(0, crossLimit);
          for (var k = left; k < right; k++) {
            final dist = (k + .5 - mid).abs();
            var value = ink;
            double coverage;
            if (flame) {
              final q = dist / (r + .35);
              final heat = (1 - q * .68 - t * .94).clamp(0.0, 1.0);

              value = heat < .5
                  ? Sketch.blend(ink, light, heat * 2)
                  : Sketch.blend(light, hot, heat * 2 - 1);
              coverage =
                  (1.25 - q).clamp(0.0, 1.0) * .86 +
                  .14 * (1 - q / 2.7).clamp(0.0, 1.0);
              coverage *=
                  math.min(1.0, u * 6) *
                  math.min(1.0, t * 12) *
                  math.min(1.0, r * 2);
            } else if (soft) {
              final v = (1 - dist / (r + .5)).clamp(0.0, 1.0);
              coverage = v * v * math.min(1.0, t * 6);
            } else {
              coverage = math.min(r * 2, (r + .5 - dist).clamp(0.0, 1.0));
            }
            put(vertical ? k : j, vertical ? j : k, value, coverage * strength);
          }
        }
      }
    }

    int sparkInk() {
      // Consume the same noise sample even when the color is overridden.
      final amount = noise() * .6;
      return p.sparkColor ?? Sketch.blend(pigment, 0xffffffff, amount);
    }

    if (p.fire) {
      sweep(
        center - axis * size * .18,
        axis * size * .36,
        size * .43,
        0,
        0,
        0,
        light,
        alpha * .8,
        soft: true,
      );
      final wind = math.sin(index * .52) * p.bend;
      for (var i = 0; i < 1 + (p.density * 3).round(); i++) {
        final h =
            size *
            p.length *
            (.3 + .74 * noise()) *
            (.87 + .22 * math.sin(index * 1.72));
        final root =
            center +
            across * ((noise() - .5) * size * .32) -
            axis * (size * (.07 + .15 * noise()));
        sweep(
          root,
          axis * h +
              across * (h * (wind * .27 + (noise() - .5) * p.bend * .42)),
          size * (.062 + .19 * p.width) * (.5 + noise() * .63),
          h * (noise() - .5) * p.bend * .36,
          h * p.bend * .097,
          index * .72 + noise() * 2,
          pigment,
          alpha * .95,
          flame: true,
        );
        if (noise() < p.variation * .48) {
          sweep(
            root + axis * (h * (.85 + noise() * .6)),
            (axis + across * wind) * size * (.025 + noise() * .09),
            .6 + size * .018,
            0,
            0,
            0,
            sparkInk(),
            alpha * .88,
            soft: true,
          );
        }
      }
      return;
    }
    final locks = 3 + (p.density * 6).round();
    for (var i = 0; i < locks; i++) {
      final lateral = (i + noise()) / locks - .5;
      final root =
          center +
          across * (size * lateral) +
          axis * (size * (noise() - .5) * .4);
      final reach = size * p.length * (.48 + .65 * noise());
      final lean = (noise() - .5) * .35 + lateral * .18;
      final curl = (noise() - .5) * p.bend * reach * .66;
      final phase = noise() * 6.28;
      final tone = (noise() - .58) * p.variation;
      final shadow = Sketch.blend(pigment, 0xff130f19, p.variation * .43);
      sweep(
        root,
        axis * reach + across * (reach * lean),
        size * .145,
        curl,
        reach * .13 * p.bend * p.bend,
        phase,
        shadow,
        alpha * p.density * .7,
        soft: true,
      );
      for (var j = 0; j < 4 + (p.density * 6).round(); j++) {
        final shade = tone + (noise() - .5) * p.variation * .78;
        final ink = Sketch.blend(
          pigment,
          shade > 0 ? 0xfffff8ed : 0xff130f19,
          shade.abs(),
        );
        final spread = (noise() - .5) * size * .16;
        sweep(
          root + across * spread + axis * ((noise() - .5) * size * .18),
          axis * (reach * (.62 + noise() * .63)) +
              across * (reach * (lean + (noise() - .5) * .13) - spread * .68),
          (.28 + size * .011 * p.width) * (.48 + noise() * .77),
          curl + spread * .27,
          reach * .13 * p.bend * p.bend,
          phase,
          ink,
          alpha * (.42 + .55 * noise()),
        );
      }
    }
  }
}
