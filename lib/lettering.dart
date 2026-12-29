import 'dart:math' show pi;
import 'dart:ui';

/// Text coordinates and type size are in document pixels, independent of zoom.
class Lettering {
  const Lettering({
    required this.text,
    required this.family,
    required this.center,
    required this.size,
    required this.color,
    this.bold = false,
    this.italic = false,
    this.tracking = 0,
    this.leading = 1.15,
    this.align = 1,
    this.rotation = 0,
  });
  final String text, family;
  final Offset center;
  final double size, tracking, leading, rotation;
  final int color, align;
  final bool bold, italic;
  Lettering shifted(Offset by) => Lettering(
    text: text,
    family: family,
    center: center + by,
    size: size,
    color: color,
    align: align,
    rotation: rotation,
    bold: bold,
    italic: italic,
    tracking: tracking,
    leading: leading,
  );

  Map<String, dynamic> get metadata => {
    'text': text,
    'family': family,
    'x': center.dx,
    'y': center.dy,
    'size': size,
    'color': color,
    'bold': bold,
    'italic': italic,
    'tracking': tracking,
    'leading': leading,
    'align': align,
    if (rotation != 0) 'rotation': rotation,
  };

  static Lettering? read(Object? data) {
    if (data is! Map) return null;
    final text = data['text'], family = data['family'], color = data['color'];
    if (text is! String ||
        text.length > 4096 ||
        family is! String ||
        family.length > 100 ||
        color is! int)
      return null;
    double number(String key, double low, double high, double fallback) {
      final v = data[key];
      return v is num && v.isFinite ? v.clamp(low, high).toDouble() : fallback;
    }

    return Lettering(
      text: text,
      family: family,
      center: Offset(
        number('x', -65536, 65536, 0),
        number('y', -65536, 65536, 0),
      ),
      size: number('size', 1, 4096, 48),
      color: color,
      align: number('align', 0, 2, 1).toInt(),
      rotation: number('rotation', -pi, pi, 0),
      bold: data['bold'] == true,
      italic: data['italic'] == true,
      tracking: number('tracking', -.1, .5, 0),
      leading: number('leading', .7, 2.5, 1.15),
    );
  }
}
