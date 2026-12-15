import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_performance.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/sketch.dart';
import 'package:image/image.dart' as img;

// flutter test tool/experimental_brushes_test.dart -r expanded
void main() {
  test('sample experimental tips and report median of five CPU p95 runs', () {
    final pack = decodeBrushFile(
      File('assets/brushes/Experimental.tipbrushpack').readAsBytesSync(),
    );
    final output = Platform.environment['TIPSTROKE_SAMPLES'];
    if (output != null) Directory(output).createSync(recursive: true);
    for (final tip in pack.brushes) {
      final times = [
        for (var i = 0; i < 5; i++) measureBrush(BrushProbe.library(tip)),
      ]..sort();
      print('${tip.name}|${tip.size.round()}|${times[2]}');
      if (output == null) continue;
      final doc = Sketch(width: 420, height: 116)
        ..tool = DrawingTool.pen
        ..libraryBrush = tip
        ..size = tip.size
        ..color = switch (tip.name) {
          'Fire' => 0xffff721d,
          'Embers' => 0xffffaf42,
          'Aurora' => 0xff50f6b2,
          'Star Trail' => 0xffda9aff,
          'Lightning' => 0xffffdb62,
          'Smoke' => 0xffe6e1f4,
          'Liquid Glass' ||
          'Bubbles' ||
          'Sea Foam' ||
          'Snowflakes' => 0xffe1faff,
          'Water Light' || 'Rain Ripples' || 'Driving Rain' => 0xff63ddff,
          _ => 0xff1a509d,
        };
      for (var i = 0; i <= 100; i++) {
        final t = i / 100, p = .15 + .85 * math.sin(math.pi * t);
        final a = 2 * math.pi * t;
        final point = tip.name == 'Bubbles'
            ? Offset(
                210 + 130 * math.cos(a),
                58 + 39 * math.sin(a) + 12 * math.sin(3 * a),
              )
            : Offset(42 + t * 336, 58 + 24 * math.sin(a));
        if (i == 0) {
          doc.start(point, p, 0, .4);
        } else {
          doc.extend(point, p, t * 1.1, .4);
        }
      }
      doc.finish();
      final sample = img.Image(
        width: doc.width,
        height: doc.height,
        numChannels: 4,
      );
      for (var y = 0; y < doc.height; y++) {
        for (var x = 0; x < doc.width; x++) {
          final c = doc.read(x, y);
          sample.setPixelRgba(
            x,
            y,
            c >> 16 & 255,
            c >> 8 & 255,
            c & 255,
            c >>> 24,
          );
        }
      }
      File('$output/${tip.name}.png').writeAsBytesSync(img.encodePng(sample));
    }
  });
}
