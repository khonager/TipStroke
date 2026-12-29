import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/path_brush.dart';
import 'package:ink_lab/vector_art.dart';
import 'package:ink_lab/vector_source.dart';

const ink = Color(0xff1b70ba);
const start = Offset(12.25, 13.75);
const end = Offset(92.5, 71.75);

PathBrush _brush(PathBrushKind kind, {Color color = ink, double width = 8}) =>
    PathBrush(kind: kind, start: start, color: color, width: width);

Future<Uint8List> _pixels(void Function(Canvas) draw) async {
  final recorder = PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(108, 92);
    try {
      return (await image.toByteData(format: ImageByteFormat.rawRgba))!.buffer
          .asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('freehand samples stay editable and hold both endpoints', () {
    final pen = _brush(PathBrushKind.pen)
      ..add(start)
      ..add(const Offset(30, 21))
      ..add(const Offset(51.25, 24.5))
      ..add(end)
      ..add(end);
    final mark = pen.finish()!;
    expect(mark.commands, ['M', 'L', 'C', 'C']);
    expect(mark.points.first, start);
    expect(mark.points.last, end);
    expect(mark.stroke, ink);
    expect(mark.fill, isNull);
    final source = VectorSource.fromFrame(
      VectorFrame(const Size(108, 92), [mark]),
    );
    expect(
      VectorSource.read(source.metadata)!.frame().marks.first.points,
      mark.points,
    );
    mark.points.clear();
    expect(pen.finish()!.points.last, end);
  });

  test('tap gives a filled round dot at the selected diameter', () async {
    final pen = _brush(PathBrushKind.pen)..add(start);
    final dot = pen.finish()!;
    expect(dot.fill, ink);
    expect(dot.stroke, isNull);
    expect(dot.path.getBounds(), Rect.fromCircle(center: start, radius: 4));
    expect(dot.path.contains(start), isTrue);
    expect(dot.path.contains(start + const Offset(3.5, 3.5)), isFalse);
    expect(await _pixels(pen.paint), await _pixels(dot.paint));
  });

  test('reversals stay sharp, short steps do not inherit long handles', () {
    final pen = _brush(PathBrushKind.pen)
      ..add(const Offset(100, 13.75))
      ..add(const Offset(100.125, 13.875))
      ..add(const Offset(80, 12));
    final mark = pen.finish()!;
    expect(mark.commands, ['M', 'L', 'C', 'L']);
    expect((mark.points[2] - mark.points[1]).distance, lessThan(.1));
    expect(mark.path.getBounds().right, 100.125);
  });

  test('outlines update from start to current pointer in either direction', () {
    for (final kind in [
      PathBrushKind.line,
      PathBrushKind.rectangle,
      PathBrushKind.ellipse,
    ]) {
      final brush = _brush(kind);
      expect(brush.finish(), isNull);
      const other = Offset(-40, -26);
      brush
        ..add(end)
        ..add(other);
      expect(brush.points, [start, other]);
      final mark = brush.finish()!;
      expect(mark.path.getBounds(), Rect.fromPoints(start, other));
      expect(mark.stroke, ink);
      expect(mark.fill, isNull);
      if (kind == PathBrushKind.line) {
        expect(mark.commands, ['M', 'L']);
        expect(mark.points, [start, other]);
      } else {
        expect(mark.commands.last, 'Z');
        expect(
          mark.path.contains(Rect.fromPoints(start, other).center),
          isTrue,
        );
      }
      brush.add(start);
      expect(brush.finish(), isNull);
    }
  });

  test('lasso is a solid closed shape with even-odd holes', () {
    final brush = _brush(PathBrushKind.polygon);
    brush
      ..add(const Offset(25, 13.75))
      ..add(const Offset(92.5, 13.75));
    expect(brush.finish(), isNull);
    brush
      ..add(end)
      ..add(const Offset(12.25, 71.75))
      ..add(start)
      ..add(const Offset(30, 30))
      ..add(const Offset(60, 30))
      ..add(const Offset(60, 54))
      ..add(const Offset(30, 54))
      ..add(const Offset(30, 30));
    final shape = brush.finish()!;
    expect(shape.commands.last, 'Z');
    expect(shape.stroke, isNull);
    expect(shape.fill, ink);
    expect(shape.path.contains(const Offset(75, 34)), isTrue);
    expect(shape.path.contains(const Offset(43, 38)), isFalse);
  });

  test('eraser exposes a sweep without emitting paint', () {
    final eraser = _brush(PathBrushKind.eraser)
      ..add(const Offset(40, 65))
      ..add(end)
      ..add(end);
    expect(eraser.finish(), isNull);
    expect(eraser.points, [start, const Offset(40, 65), end]);
    expect(() => eraser.points.clear(), throwsUnsupportedError);
  });

  test('long or corrupt gestures fail as a whole outside pointer handling', () {
    final invalid = _brush(PathBrushKind.pen)..add(const Offset(double.nan, 8));
    expect(invalid.finish, throwsFormatException);
    final long = _brush(PathBrushKind.pen);
    for (int i = 0; i < 50001; i++) {
      long.add(Offset(i.toDouble(), start.dy));
    }
    expect(long.finish, throwsFormatException);
    expect(
      _brush(PathBrushKind.pen, width: 65536).finish()!.path.getBounds().width,
      65536,
    );
  });

  test(
    'live path and committed mark paint identical translucent coverage',
    () async {
      for (final kind in PathBrushKind.values.where(
        (k) => k != PathBrushKind.eraser,
      )) {
        final brush = _brush(kind, color: const Color(0x995e18ca), width: 5.25);
        brush
          ..add(const Offset(26, 51))
          ..add(const Offset(54, 76))
          ..add(const Offset(83.5, 10))
          ..add(const Offset(30, 14))
          ..add(end);
        final preview = await _pixels(brush.paint);
        expect(preview.any((v) => v > 0), isTrue, reason: kind.name);
        final mark = brush.finish()!;
        expect(preview, await _pixels(mark.paint), reason: kind.name);
        final art = VectorFrame(const Size(108, 92), [mark]);
        final restored = VectorSource.read(
          VectorSource.fromFrame(art).metadata,
        )!;
        expect(preview, await _pixels(restored.paint), reason: kind.name);
      }
    },
  );
}
