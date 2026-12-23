import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'lettering.dart';
import 'sketch.dart';

/// Use the same shaped paragraph for the movable proof and committed tiles.
/// A fixed em during shaping keeps fractional sizes usable on pixel canvases.
class LetterProof {
  LetterProof(this.value)
    : paragraph = TextPainter(
        text: TextSpan(
          text: value.text,
          style: TextStyle(
            fontFamily: value.family,
            fontFamilyFallback: const ['Nunito'],
            fontSize: 100,
            fontWeight: value.bold ? FontWeight.bold : FontWeight.normal,
            fontStyle: value.italic ? FontStyle.italic : FontStyle.normal,
            height: value.leading,
            letterSpacing: value.tracking * 100,
            color: Color(value.color),
          ),
        ),
        textDirection: ui.TextDirection.ltr,
        textAlign: [
          TextAlign.left,
          TextAlign.center,
          TextAlign.right,
        ][value.align],
      )..layout();
  final Lettering value;
  final TextPainter paragraph;
  Size get size => paragraph.size * (value.size / 100);
  Rect get bounds => Rect.fromCenter(
    center: value.center,
    width: size.width,
    height: size.height,
  );
  void orient(Canvas canvas) {
    final c = value.center;
    canvas.translate(c.dx, c.dy);
    canvas.rotate(value.rotation);
    canvas.translate(-c.dx, -c.dy);
  }

  void paint(Canvas canvas) {
    canvas.save();
    orient(canvas);
    canvas.translate(bounds.left, bounds.top);
    canvas.scale(value.size / 100);
    paragraph.paint(canvas, Offset.zero);
    canvas.restore();
  }

  void dispose() => paragraph.dispose();

  Future<Map<int, Uint32List>> rasterize(Sketch doc) async {
    final c = math.cos(value.rotation).abs(),
        s = math.sin(value.rotation).abs();
    final rect = bounds.inflate(value.size * .4);
    final area =
        Rect.fromCenter(
          center: value.center,
          width: rect.width * c + rect.height * s,
          height: rect.height * c + rect.width * s,
        ).intersect(
          Rect.fromLTWH(0, 0, doc.width.toDouble(), doc.height.toDouble()),
        );
    if (area.isEmpty) return {};
    final x0 = area.left.floor(), y0 = area.top.floor();
    final width = area.right.ceil() - x0, height = area.bottom.ceil() - y0;
    final tiles = <int, Uint32List>{};
    // Keep temporary images small even when a title spans an 8K canvas.
    for (int y = 0; y < height; y += 256) {
      final h = math.min(256, height - y);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..translate(-x0.toDouble(), -(y0 + y).toDouble());
      paint(canvas);
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, h);
      picture.dispose();
      final raw = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      image.dispose();
      if (raw == null) throw const FormatException('Could not render text.');
      for (int row = 0; row < h; row++) {
        final py = y0 + y + row;
        for (int x = 0; x < width; x++) {
          final p = raw.getUint32(4 * (row * width + x));
          if (p & 255 == 0) continue;
          final px = x + x0;
          const side = Sketch.tileSize;
          final key = py ~/ side * doc.columns + px ~/ side;
          final tile = tiles[key] ??= Uint32List(Sketch.tilePixels);
          tile[py % side * side + px % side] = (p >>> 8) | (p << 24);
        }
      }
      if (tiles.length > doc.undoBudgetTiles)
        throw const FormatException(
          'Reduce the text size to fit the undo budget.',
        );
    }
    return tiles;
  }
}
