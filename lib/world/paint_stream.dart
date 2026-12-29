import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../brush_catalog.dart';
import '../sketch.dart';
import '../stamp_dynamics.dart';
import 'paint_patch.dart';

typedef _Cell = (int, int);
typedef _Read = Future<Uint32List?> Function(int x, int y);
typedef _Write = Future<void> Function(int x, int y, Uint32List tile);
const _side = Sketch.tileSize;

/// Stage replacement tiles in one uncommitted transaction. The host must
/// discard the stage on any failure. All reads use signed tile coordinates.
/// [readTile] is the previous contact, immutable for the whole invocation.
/// [readStaged] includes earlier writes from this invocation and otherwise
/// returns the same value as [readTile]. Only the streaming path needs it.
Future<void> streamWorldStroke(
  WorldStroke command, {
  required _Read readTile,
  required _Write writeTile,
  _Read? readStaged,
  void Function()? check,
}) async {
  check?.call();
  if (!command.fitsPatch) {
    if (readStaged == null) {
      throw UnsupportedError(
        'Long wet contacts require a transactional store.',
      );
    }
    return _streamWash(command, readTile, writeTile, readStaged, check, 32);
  }
  final area = command.bounds;
  final left = area.left ~/ _side, top = area.top ~/ _side;
  final cols = area.width ~/ _side, rows = area.height ~/ _side;
  final job = _NativeJob(command);
  for (int i = 0; i < cols * rows; i++) {
    check?.call();
    final tile = await readTile(left + i % cols, top + i ~/ cols);
    if (tile != null) job.base[i] = tile;
  }
  check?.call();
  final changed = await Isolate.run(job.run);
  for (final e in changed.entries) {
    check?.call();
    await writeTile(left + e.key % cols, top + e.key ~/ cols, e.value);
  }
  check?.call();
}

final class _NativeJob {
  _NativeJob(this.command);
  final WorldStroke command;
  final base = <int, Uint32List>{};
  Map<int, Uint32List> run() => command.nativeTiles(base);
}

@visibleForTesting
Future<void> streamWashForTest(
  WorldStroke command, {
  required _Read readTile,
  required _Write writeTile,
  required _Read readStaged,
  required int lease,
  void Function()? check,
}) => _streamWash(command, readTile, writeTile, readStaged, check, lease);

// A separate experimental cursor only for the immutable, native round wash.
// Refuse other dynamics rather than guessing a brush from its display name.
// Pin the tested recipe so future preset edits cannot silently switch
// pressure transfer, grain handling or motion in this private proof.
// Only size and opacity are intentionally overridden by each gesture.
const _qualified =
    'dc4c1fff9452c67ab30591dad42afbd40c5a72414142800679747a5db7aa5770';
String _recipe(LibraryBrush b) {
  final recipe = b.package()
    ..remove('size')
    ..remove('opacity');
  return sha256.convert(utf8.encode(jsonEncode(recipe))).toString();
}

Future<void> _streamWash(
  WorldStroke command,
  _Read read,
  _Write stage,
  _Read latest,
  void Function()? check,
  int lease,
) async {
  final tip = command.brush;
  if (_recipe(tip) != _qualified) {
    throw UnsupportedError(
      'Large sparse contacts are verified only for Watercolor Wash.',
    );
  }
  tip.opacity = command.opacity;
  final area = command.bounds;
  final tx = area.left ~/ _side, ty = area.top ~/ _side;
  final cells = <_Cell>{};
  final stripes = <_Strip>[];
  var state = _Contact();
  Future<void> submit() async {
    check?.call();
    final job = _Job(
      tip,
      command.width,
      command.color,
      command.seed,
      tx * _side,
      ty * _side,
      stripes,
      state,
    );
    for (final cell in cells) {
      final x = tx + cell.$1, y = ty + cell.$2;
      check?.call();
      final base = await read(x, y);
      final prior = await latest(x, y);
      if (base != null) job.frozen[cell] = base;
      if (prior != null) job.current[cell] = prior;
      if ((base != null && base.length != Sketch.tilePixels) ||
          (prior != null && prior.length != Sketch.tilePixels)) {
        throw const FormatException('Invalid pigment tile.');
      }
    }
    check?.call();
    // Send only this lease. The cursor holds the running unrounded pickup
    // and deposit, with no reference to the previous cells or the document.
    final result = await Isolate.run(job.draw);
    state = result.$1;
    for (final entry in result.$2.entries) {
      check?.call();
      await stage(tx + entry.key.$1, ty + entry.key.$2, entry.value);
    }
    stripes.clear();
    cells.clear();
    check?.call();
  }

  for (final band in _bands(command, tip, lease)) {
    check?.call();
    final ids = band.cells.toList(growable: false);
    if (stripes.length >= 128 ||
        ids.where((k) => !cells.contains(k)).length + cells.length > lease) {
      await submit();
    }
    cells.addAll(ids);
    stripes.add(band);
  }
  if (stripes.isNotEmpty) await submit();
}

final class _Strip {
  const _Strip(
    this.center,
    this.radius,
    this.travel,
    this.pressure,
    this.left,
    this.top,
    this.right,
    this.bottom,
    this.first,
  );
  final Offset center;
  final double radius, travel, pressure;
  final int left, top, right, bottom;
  final bool first;

  Iterable<_Cell> get cells sync* {
    for (int ty = top ~/ _side; ty <= (bottom - 1) ~/ _side; ty++) {
      for (int tx = left ~/ _side; tx <= (right - 1) ~/ _side; tx++) {
        yield (tx, ty);
      }
    }
  }
}

// The approved preset has one round impression, no scatter/tilt/rotation,
// no speed taper and constant intervals. Match Sketch's exact segment phase,
// including duplicate point suppression and its long-segment minimum step.
Iterable<_Strip> _bands(WorldStroke stroke, LibraryBrush tip, int lease) sync* {
  if (lease < 1) throw ArgumentError.value(lease);
  final o = stroke.bounds.topLeft;
  final size = stroke.width;
  final interval = math.max(
    math.min(1.0, size * .25),
    size * tip.spacing.clamp(.02, 2),
  );
  Iterable<_Strip> stamp(Offset center, double p, double travel) sync* {
    final r = math.max(.75, size * tip.widthAt(p) / 2);
    final l = (center.dx - r - 1).floor(), t = (center.dy - r - 1).floor();
    final right = (center.dx + r + 1).ceil(),
        bottom = (center.dy + r + 1).ceil();
    final cols = (right - 1) ~/ _side - l ~/ _side + 1;
    final lines = lease ~/ cols;
    var first = true;
    for (int y = t; y < bottom;) {
      // Preserve floating-point pickup summation in strict Y/X order.
      // A single row wider than the lease is split at tile boundaries.
      final stop = lines == 0
          ? y + 1
          : math.min(bottom, (y ~/ _side + lines) * _side);
      for (int x = l; x < right;) {
        final end = math.min(right, (x ~/ _side + lease) * _side);
        yield _Strip(center, r, travel, p, x, y, end, stop, first);
        first = false;
        x = end;
      }
      y = stop;
    }
  }

  var prev = stroke.samples.first.point - o;
  var pressure = stroke.samples.first.pressure;
  yield* stamp(prev, pressure, 0);
  var until = interval, travel = 0.0;
  for (final sample in stroke.samples.skip(1)) {
    final point = sample.point - o;
    final delta = point - prev;
    final distance = delta.distance;
    if (distance < .05) continue;
    while (until <= distance) {
      final t = until / distance;
      yield* stamp(
        prev + delta * t,
        lerpDouble(pressure, sample.pressure, t)!,
        travel + until,
      );
      until += math.max(distance / 8192, interval);
    }
    travel += distance;
    until -= distance;
    prev = point;
    pressure = sample.pressure;
  }
}

final class _Contact {
  final wet = _PaintReservoir();
  int index = 0, pigment = 0;
  double amount = 0;
}

final class _Job {
  _Job(
    this.brush,
    this.diameter,
    this.color,
    this.seed,
    this.ox,
    this.oy,
    this.work,
    this.state,
  );
  final LibraryBrush brush;
  final double diameter;
  final int color, seed, ox, oy;
  final List<_Strip> work;
  final _Contact state;
  final frozen = <_Cell, Uint32List>{}, current = <_Cell, Uint32List>{};

  (_Contact, Map<_Cell, Uint32List>) draw() {
    final mark = <_Cell, Uint32List>{};
    final grain = brush.stampGrain!, d = brush.dynamics!, wet = state.wet;
    final hardness = brush.edgeHardness, edge = d.value('wetEdge');
    for (final s in work) {
      if (s.first) {
        state.pigment = wet.begin(
          d,
          color,
          s.pressure,
          diameter,
          s.travel,
          ++state.index,
          seed,
          brush.flow,
        );
        state.amount = (brush.opacityAt(s.pressure) * brush.flow * wet.deposit)
            .clamp(0.0, 1.0);
      }
      for (var y = s.top; y < s.bottom; y++) {
        final v = (y + .5 - s.center.dy) / s.radius;
        for (var left = s.left; left < s.right;) {
          final key = (left ~/ _side, y ~/ _side);
          final base = frozen[key], prior = current[key];
          var target = mark[key];
          final stop = math.min(s.right, (key.$1 + 1) * _side);
          for (var x = left; x < stop; x++) {
            final u = (x + .5 - s.center.dx) / s.radius;
            if (u.abs() > 1 || v.abs() > 1) continue;
            final length2 = u * u + v * v;
            final distance = math.sqrt(length2);
            var a =
                ((1 - distance) * s.radius + .5).clamp(0.0, 1.0) * state.amount;
            if (a <= 0) continue;
            if (distance > hardness) {
              final feather = ((1 - distance) / (1 - hardness)).clamp(0.0, 1.0);
              a *= feather * feather;
            }
            if (a <= 0) continue;
            a *= wet.texture(
              grain.sample((x + ox).toDouble(), (y + oy).toDouble()),
            );
            a *= 1 - edge * (1 - length2.clamp(0.0, 1.0)) * .8;
            final i = (y % _side) * _side + x % _side;
            if (a > 0) wet.sample(base?[i] ?? 0, a);
            final old = target?[i] ?? prior?[i] ?? 0;
            final next = Sketch.blend(old, state.pigment, a);
            if (next == old) continue;
            target ??= mark[key] = prior == null
                ? Uint32List(Sketch.tilePixels)
                : Uint32List.fromList(prior);
            target[i] = next;
          }
          left = stop;
        }
      }
    }
    return (state, mark);
  }
}

// The native reservoir is library-private. Keep its exact small state
// machine here only for this isolated lab. The regression checks the full
// source against wet_paint.dart. Share the class before product integration.
class _PaintReservoir {
  double? _previous;
  double _fresh = 0, _carried = 0;
  double _red = 0, _green = 0, _blue = 0;
  double _area = 0, _mass = 0, _r = 0, _g = 0, _b = 0;
  double _grade = 0, _pull = 0;
  double deposit = 1;

  @pragma('vm:prefer-inline')
  double texture(double a) =>
      _grade == 0 ? a : a + _grade * a * (1 - a) * (2 * a - 1);

  @pragma('vm:prefer-inline')
  void sample(int color, double weight) {
    _area += weight;
    final alpha = color >>> 24;
    if (alpha == 0 || _pull == 0) return;
    final m = weight * alpha;
    _mass += m;
    _r += m * (color >>> 16 & 255);
    _g += m * (color >>> 8 & 255);
    _b += m * (color & 255);
  }

  int begin(
    StampDynamics d,
    int paint,
    double pressure,
    double diameter,
    double travel,
    int index,
    int seed,
    double flow,
  ) {
    final charge = d.value('charge');
    final attack = d.value('attack') * pressure.clamp(0.0, 1.0);
    final water =
        (d.value('dilution') +
                d.value('wetVariation') *
                    (2 * StampDynamics.noise(seed ^ index, 71) - 1))
            .clamp(0.0, 1.0);
    _grade = d.value('grade');
    _pull = d.value('pull');
    final previous = _previous;
    _previous = travel;
    if (previous == null) {
      _fresh = .25 + .75 * charge;
    } else if (_area > 0) {
      // Length is measured in diameters rather than pointer events. These
      // response scales are TipStroke's own, not vendor-calibrated constants.
      final distance =
          math.max(0.0, travel - previous) / math.max(1.0, diameter);
      final release = distance * flow * (1 + attack);
      _fresh *= math.exp(-release / (1 + 15 * charge));
      _carried *= math.exp(-release / (1 + _pull));
      if (_mass > 0) {
        final coverage = _mass / (255 * _area);
        final exchange = coverage * (1 - math.exp(-4 * distance * _pull));
        final retained = _carried * (1 - exchange);
        _carried = retained + exchange;
        if (exchange > 0) {
          final fraction = exchange / _carried;
          _red += (_r / _mass - _red) * fraction;
          _green += (_g / _mass - _green) * fraction;
          _blue += (_b / _mass - _blue) * fraction;
        }
      }
    }
    _area = _mass = _r = _g = _b = 0;
    final available = _fresh + _carried;
    deposit = (1 - .9 * water) * math.min(1.0, available * (1 + attack));
    if (_carried == 0) return paint;
    int channel(int shift, double picked) =>
        (((paint >>> shift & 255) * _fresh + picked * _carried) / available)
            .round()
            .clamp(0, 255);
    return (paint & 0xff000000) |
        channel(16, _red) << 16 |
        channel(8, _green) << 8 |
        channel(0, _blue);
  }
}
