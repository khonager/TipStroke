import 'app_accents.dart' show AppAccents;
import 'dart:math' as math;
import 'dart:ui';

enum RulerMode { off, onePoint, twoPoint }

enum AidPoint { mirrorCenter, firstVanishing, secondVanishing }

/// These guides belong to an editor session, never to a brush preset or artwork.
class BrushAids {
  bool paintInside = false, elasticLine = false;
  int mirrorCopies = 1;
  Offset? mirrorCenter, firstVanishing, secondVanishing;
  RulerMode ruler = RulerMode.off;
  AidPoint? placing;
  bool get hasRuler => ruler != RulerMode.off;

  Offset center(Size document) => mirrorCenter ?? document.center(Offset.zero);
  Offset first(Size document) =>
      firstVanishing ?? Offset(document.width * .25, document.height * .35);
  Offset second(Size document) =>
      secondVanishing ?? Offset(document.width * .85, document.height * .35);

  void place(Offset point, Size document) {
    switch (placing) {
      case AidPoint.mirrorCenter:
        mirrorCenter = Offset(
          point.dx.clamp(0, document.width),
          point.dy.clamp(0, document.height),
        );
      case AidPoint.firstVanishing:
        firstVanishing = point;
      case AidPoint.secondVanishing:
        secondVanishing = point;
      case null:
        return;
    }
    placing = null;
  }

  Offset copyPoint(Offset point, int index, Size document) {
    if (index == 0) return point;
    final origin = center(document);
    if (mirrorCopies == 2) return Offset(2 * origin.dx - point.dx, point.dy);
    final delta = point - origin;
    final angle = 2 * math.pi * index / mirrorCopies;
    final c = math.cos(angle), s = math.sin(angle);
    return origin +
        Offset(delta.dx * c - delta.dy * s, delta.dx * s + delta.dy * c);
  }

  double copyAngle(double angle, int index) {
    if (index == 0) return angle;
    return mirrorCopies == 2
        ? -angle
        : angle + 2 * math.pi * index / mirrorCopies;
  }

  void drawGuides(Canvas canvas, Size document, double scale) {
    if (hasRuler) {
      final paint = Paint()
        ..color = AppAccents.ruler
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 / scale;
      final extent = 4 * document.bottomRight(Offset.zero).distance;
      for (final vp in [
        first(document),
        if (ruler == RulerMode.twoPoint) second(document),
      ]) {
        for (var i = 0; i < 16; i++) {
          canvas.drawLine(
            vp,
            vp + Offset.fromDirection(math.pi * i / 8, extent),
            paint,
          );
        }
        canvas.drawCircle(vp, 6 / scale, paint);
      }
    }
    if (mirrorCopies > 1) {
      final c = center(document), r = 8 / scale;
      final paint = Paint()
        ..color = const Color(0xff808080)
        ..strokeWidth = 1.5 / scale;
      canvas.drawLine(c - Offset(r, 0), c + Offset(r, 0), paint);
      canvas.drawLine(c - Offset(0, r), c + Offset(0, r), paint);
    }
  }
}

/// Port of the native MagneticRuler. The first deliberate movement picks one
/// axis. Subsequent samples can travel in either direction along that axis.
class MagneticRuler {
  MagneticRuler(BrushAids aids, Size document, this.anchor, this.threshold)
    : candidates = [
        const Offset(0, 1),
        aids.first(document) - anchor,
        aids.ruler == RulerMode.onePoint
            ? const Offset(1, 0)
            : aids.second(document) - anchor,
      ];
  final Offset anchor;
  final double threshold;
  final List<Offset> candidates;
  Offset? direction;
  Offset project(Offset point) {
    final delta = point - anchor;
    if (direction == null) {
      if (delta.distance < threshold) return anchor;
      var best = -1.0;
      for (final candidate in candidates) {
        final distance = candidate.distance;
        if (distance <= .001) continue;
        final unit = candidate / distance;
        final agreement = (delta.dx * unit.dx + delta.dy * unit.dy).abs();
        if (agreement > best) {
          direction = unit;
          best = agreement;
        }
      }
    }
    final axis = direction!;
    return anchor + axis * (delta.dx * axis.dx + delta.dy * axis.dy);
  }
}
