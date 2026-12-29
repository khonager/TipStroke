import 'dart:math' as math;
import 'dart:ui';

import 'package:path_parsing/path_parsing.dart';
import 'package:xml/xml.dart';

// Paths stay in viewBox coordinates. Only thumbnails and PNG export use pixels.
class VectorMark implements PathProxy {
  VectorMark({this.stroke, this.fill, this.width = 3, this.evenOdd = false});
  Color? stroke, fill;
  double width;
  bool evenOdd;
  final commands = <String>[];
  final points = <Offset>[];
  void _point(double x, double y) {
    if (!x.isFinite ||
        !y.isFinite ||
        x.abs() > 1e7 ||
        y.abs() > 1e7 ||
        points.length >= 50000) {
      throw const FormatException('Unsupported SVG coordinates.');
    }
    points.add(Offset(x, y));
  }

  @override
  void moveTo(double x, double y) {
    commands.add('M');
    _point(x, y);
  }

  @override
  void lineTo(double x, double y) {
    commands.add('L');
    _point(x, y);
  }

  @override
  void cubicTo(double a, double b, double c, double d, double x, double y) {
    commands.add('C');
    _point(a, b);
    _point(c, d);
    _point(x, y);
  }

  @override
  void close() => commands.add('Z');
  VectorMark copy() =>
      VectorMark(stroke: stroke, fill: fill, width: width, evenOdd: evenOdd)
        ..points.addAll(points)
        ..commands.addAll(commands);

  Path get path {
    final path = Path()
      ..fillType = evenOdd ? PathFillType.evenOdd : PathFillType.nonZero;
    int i = 0;
    for (final op in commands) {
      switch (op) {
        case 'M':
          final p = points[i++];
          path.moveTo(p.dx, p.dy);
        case 'L':
          final p = points[i++];
          path.lineTo(p.dx, p.dy);
        case 'C':
          final a = points[i++], b = points[i++], p = points[i++];
          path.cubicTo(a.dx, a.dy, b.dx, b.dy, p.dx, p.dy);
        case 'Z':
          path.close();
      }
    }
    return path;
  }

  void paint(Canvas canvas) {
    final geometry = path;
    if (fill != null) canvas.drawPath(geometry, Paint()..color = fill!);
    if (stroke != null && width > 0)
      canvas.drawPath(
        geometry,
        Paint()
          ..color = stroke!
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
  }

  bool hit(Offset p, double slop) {
    final geometry = path;
    if (!geometry.getBounds().inflate(slop + width / 2).contains(p))
      return false;
    if (fill != null && geometry.contains(p)) return true;
    final radius = slop + width / 2;
    for (final metric in geometry.computeMetrics()) {
      final step = math.max(metric.length / 2048, radius * .65);
      for (double d = 0; d <= metric.length; d += step) {
        final pos = metric.getTangentForOffset(d)?.position;
        if (pos != null && (pos - p).distance <= radius) return true;
      }
    }
    return false;
  }

  String svg() {
    final data = StringBuffer();
    int i = 0;
    for (final op in commands) {
      data.write(op);
      for (
        int n = op == 'C'
            ? 3
            : op == 'Z'
            ? 0
            : 1;
        n > 0;
        n--
      ) {
        final p = points[i++];
        data.write('${p.dx} ${p.dy} ');
      }
    }
    String color(Color? c) => c == null
        ? 'none'
        : '#${(c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, "0")}';
    String opacity(String name, Color? c) {
      final alpha = c == null ? 255 : c.toARGB32() >>> 24;
      return alpha == 255 ? '' : ' $name-opacity="${alpha / 255}"';
    }

    return '<path d="$data" fill="${color(fill)}"${opacity('fill', fill)} stroke="${color(stroke)}"${opacity('stroke', stroke)} stroke-width="$width" stroke-linecap="round" stroke-linejoin="round" fill-rule="${evenOdd ? "evenodd" : "nonzero"}"/>';
  }
}

String ovalData(Rect r) {
  final a = r.width / 2, b = r.height / 2;
  return 'M${r.left} ${r.center.dy}a$a $b 0 1 0 ${r.width} 0a$a $b 0 1 0 ${-r.width} 0Z';
}

String boxData(Rect r, double radius) {
  final k = radius.clamp(0.0, r.shortestSide / 2);
  if (k == 0) return 'M${r.left} ${r.top}h${r.width}v${r.height}h${-r.width}Z';
  final a = r.width - 2 * k, b = r.height - 2 * k;
  return 'M${r.left + k} ${r.top}h$a a$k $k 0 0 1 $k $k v$b a$k $k 0 0 1 ${-k} $k h${-a} a$k $k 0 0 1 ${-k} ${-k} v${-b} a$k $k 0 0 1 $k ${-k}Z';
}

class VectorFrame {
  VectorFrame(this.size, [Iterable<VectorMark> marks = const []])
    : marks = List.of(marks);
  final Size size;
  final List<VectorMark> marks;
  VectorFrame copy() => VectorFrame(size, marks.map((m) => m.copy()));
  void paint(Canvas canvas) {
    for (final mark in marks) {
      mark.paint(canvas);
    }
  }

  String get content => marks.map((m) => m.svg()).join();
  String svg() => wrap(content);
  String wrap(String body) =>
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${size.width} ${size.height}">$body</svg>';

  // A deliberately small, static SVG vocabulary. Never resolve external files,
  // embedded resources, CSS or scripts. Reject unsupported artwork explicitly.
  static VectorFrame parse(String source, {Size? fit}) {
    if (source.length > 4000000 || source.contains('<!'))
      throw const FormatException(
        'Use a simple SVG without declarations or embedded content.',
      );
    final root = XmlDocument.parse(source).rootElement;
    if (root.name.local != 'svg')
      throw const FormatException('Choose an SVG file.');
    double numAttr(XmlElement e, String key, [double fallback = 0]) {
      final raw = e.getAttribute(key);
      if (raw == null) return fallback;
      final n = double.parse(raw.replaceFirst(RegExp(r'px$'), ''));
      if (!n.isFinite || n.abs() > 1e7)
        throw const FormatException('Invalid SVG size.');
      return n;
    }

    final view =
        root
            .getAttribute('viewBox')
            ?.trim()
            .split(RegExp(r'[,\s]+'))
            .map(double.parse)
            .toList() ??
        [0.0, 0.0, numAttr(root, 'width', 256), numAttr(root, 'height', 256)];
    if (view.length != 4 ||
        view.any((e) => !e.isFinite || e.abs() > 1e7) ||
        view[2] <= 0 ||
        view[3] <= 0)
      throw const FormatException('Invalid SVG viewBox.');
    final size = fit ?? Size(view[2], view[3]);
    final scale = math.min(size.width / view[2], size.height / view[3]);
    final shift = Offset(
      (size.width - view[2] * scale) / 2 - view[0] * scale,
      (size.height - view[3] * scale) / 2 - view[1] * scale,
    );
    final frame = VectorFrame(size);
    Color? color(String s) {
      if (s == 'none') return null;
      if (s == 'black' || s == 'currentColor') return const Color(0xff000000);
      if (s == 'white') return const Color(0xffffffff);
      if (!RegExp(r'^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$').hasMatch(s))
        throw const FormatException('Use solid hex colors in the SVG.');
      var hex = s.substring(1);
      if (hex.length == 3) hex = hex.split('').map((a) => a + a).join();
      return Color(0xff000000 | int.parse(hex, radix: 16));
    }

    int total = 0;
    void read(
      XmlElement e,
      String fill,
      String stroke,
      double width,
      int depth,
    ) {
      if (depth > 32 || frame.marks.length > 2000)
        throw const FormatException('SVG has too many objects.');
      for (final key in [
        'transform',
        'style',
        'opacity',
        if (e.name.local != 'path') ...['stroke-opacity', 'fill-opacity'],
        'clip-path',
        'mask',
        'filter',
        'stroke-dasharray',
      ]) {
        if (e.getAttribute(key) != null)
          throw FormatException('Flatten SVG $key before importing.');
      }
      final type = e.name.local;
      fill = e.getAttribute('fill') ?? fill;
      stroke = e.getAttribute('stroke') ?? stroke;
      width = numAttr(e, 'stroke-width', width);
      if (type == 'g' || type == 'svg') {
        for (final child in e.childElements) {
          read(child, fill, stroke, width, depth + 1);
        }
        return;
      }
      if (['desc', 'title', 'metadata'].contains(type)) return;
      double n(String key) => numAttr(e, key);
      final d = switch (type) {
        'path' => e.getAttribute('d') ?? '',
        'circle' || 'ellipse' => ovalData(
          Rect.fromCenter(
            center: Offset(n('cx'), n('cy')),
            width: 2 * n(type == 'circle' ? 'r' : 'rx'),
            height: 2 * n(type == 'circle' ? 'r' : 'ry'),
          ),
        ),
        'rect' => boxData(
          Rect.fromLTWH(n('x'), n('y'), n('width'), n('height')),
          numAttr(e, 'rx', n('ry')),
        ),
        'line' => "M${n('x1')} ${n('y1')}L${n('x2')} ${n('y2')}",
        'polyline' || 'polygon' =>
          "M${e.getAttribute('points') ?? ''}${type == 'polygon' ? 'Z' : ''}",
        _ => throw FormatException(
          'Unsupported SVG element <$type>. Convert it to paths first.',
        ),
      };
      Color? solid(String channel, String raw) {
        final paint = color(raw);
        final value = e.getAttribute('$channel-opacity');
        if (value == null) return paint;
        final alpha = double.tryParse(value);
        if (alpha == null || !alpha.isFinite || alpha < 0 || alpha > 1) {
          throw const FormatException('Invalid SVG paint opacity.');
        }
        return paint?.withAlpha((alpha * 255).round());
      }

      final m = VectorMark(
        stroke: solid('stroke', stroke),
        fill: solid('fill', fill),
        width: width * scale,
        evenOdd: e.getAttribute('fill-rule') == 'evenodd',
      );
      if (!m.width.isFinite || m.width < 0 || m.width > 1e7)
        throw const FormatException('Invalid stroke width.');
      writeSvgPathDataToPath(d, m);
      if (m.points.isEmpty) return;
      total += m.points.length;
      if (total > 100000)
        throw const FormatException('SVG has too many points.');
      for (var i = 0; i < m.points.length; i++) {
        final p = m.points[i] * scale + shift;
        if (!p.isFinite || p.distance > 1e7)
          throw const FormatException('Invalid path.');
        m.points[i] = p;
      }
      frame.marks.add(m);
    }

    read(root, 'black', 'none', 1, 0);
    return frame;
  }
}

String animatedSvg(List<VectorFrame> frames) {
  if (frames.length == 1) return frames.first.svg();
  final n = frames.length;
  final result = StringBuffer();
  for (int i = 0; i < n; i++) {
    final end = (i + 1) / n;
    final times = [0, if (i > 0) i / n, if (end < 1) end, 1];
    final values = [
      'hidden',
      if (i > 0) 'hidden',
      if (end < 1) 'hidden',
      'hidden',
    ];
    values[i == 0 ? 0 : 1] = 'visible';
    result.write(
      '<g visibility="hidden">${frames[i].content}<animate attributeName="visibility" calcMode="discrete" dur="${n / 12}s" repeatCount="indefinite" values="${values.join(';')}" keyTimes="${times.join(';')}"/></g>',
    );
  }
  return frames.first.wrap(result.toString());
}

// A pose is ordinary editable path geometry. Repeated coordinates on this
// compound path are the same joint when the artist drags a handle.
VectorMark stickFigure(Size size, Color ink, double width) {
  final mark = VectorMark(stroke: ink, width: width);
  final s = size.shortestSide / 320;
  final center = size.center(Offset.zero);
  Offset at(double x, double y) => center + Offset(x, y) * s;
  writeSvgPathDataToPath(
    ovalData(Rect.fromCircle(center: at(0, -95), radius: 24 * s)),
    mark,
  );
  void limb(List<Offset> pts) {
    mark.moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      mark.lineTo(p.dx, p.dy);
    }
  }

  final shoulders = at(0, -43), hip = at(0, 30);
  limb([at(0, -71), shoulders, hip]);
  limb([at(-83, 12), at(-49, -21), shoulders, at(43, -8), at(80, -45)]);
  limb([at(-55, 117), at(-17, 77), hip, at(40, 64), at(53, 117)]);
  return mark;
}

VectorFrame betweenPoses(VectorFrame a, VectorFrame b, double t) {
  const mismatch = FormatException(
    'Duplicate a pose, then move its points before adding in-between frames.',
  );
  if (a.marks.length != b.marks.length || a.size != b.size) throw mismatch;
  final frame = a.copy();
  for (int i = 0; i < frame.marks.length; i++) {
    final left = frame.marks[i], right = b.marks[i];
    if (left.commands.join() != right.commands.join()) throw mismatch;
    left.width += (right.width - left.width) * t;
    for (int j = 0; j < left.points.length; j++) {
      left.points[j] = Offset.lerp(left.points[j], right.points[j], t)!;
    }
  }
  return frame;
}
