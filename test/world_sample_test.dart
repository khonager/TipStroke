import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart' show RevealPoint;
import 'package:ink_lab/world/paint_patch.dart';
import 'package:ink_lab/world/world_book.dart';

RevealPoint sample(Offset point, int i) => (
  point: point,
  pressure: .7 + .24 * math.sin(i * .16),
  tilt: .12,
  direction: .37,
  speed: 56.0,
  micros: 12000 * i,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('compare a real pressure-pen and Watercolor Wash crop at 8x', () async {
    final book = WorldBook();
    addTearDown(book.dispose);
    final wash = paintPresets().singleWhere((t) => t.id == 'paint-wash-v1');
    for (final (j, color) in [
      0xff078e93,
      0xff1a75a4,
      0xffef7f43,
      0xffec5079,
    ].indexed) {
      await book.wash(
        WorldStroke(
          brush: wash,
          seed: j + 43,
          color: color,
          width: 24 + j * 2,
          opacity: .98,
          samples: [
            for (int i = 0; i < 43; i++)
              sample(
                Offset(
                  8 + 2 * i.toDouble(),
                  10 + 14 * j + 14 * math.sin(i / 11 + j / 3),
                ),
                i,
              ),
          ],
        ),
      );
    }
    for (final j in [0, 1, 2, 3, 4]) {
      await book.pen(
        [
          for (int i = 0; i < 70; i++)
            sample(
              Offset(
                i + 15.0,
                50 -
                    13 * math.sin((i - 4) * .079) -
                    i * .29 +
                    j * (1.3 + i * .021),
              ),
              i,
            ),
        ],
        width: j == 0 ? 1.06 : .46,
        color: 0xff132b42,
      );
    }
    const region = Rect.fromLTWH(24, 18, 52, 52);
    final proof = await book.printProof(region, 8);
    addTearDown(proof.dispose);
    Future<Image> render(WorldBook b, Rect area, double scale) async {
      final pic = await b.view(area, scale);
      try {
        return await pic.toImage(
          (area.width * scale).round(),
          (area.height * scale).round(),
        );
      } finally {
        pic.dispose();
      }
    }

    final examples = [
      await render(book, region, 1),
      await render(book, region, 8),
      await render(
        proof,
        Rect.fromPoints(region.topLeft * 8, region.bottomRight * 8),
        1,
      ),
    ];
    for (final image in examples) {
      addTearDown(image.dispose);
    }
    expect(examples.map((e) => e.width), [52, 416, 416]);
    final font = FontLoader('Nunito')
      ..addFont(rootBundle.load('assets/fonts/Nunito.ttf'));
    await font.load();
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(const Color(0xff18191d), BlendMode.src);
    void label(
      String value,
      double x,
      double y,
      double size,
      int color, {
      double max = 1280,
      bool bold = false,
    }) {
      final b =
          ParagraphBuilder(
              ParagraphStyle(
                fontFamily: 'Nunito',
                fontSize: size,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              ),
            )
            ..pushStyle(TextStyle(color: Color(color)))
            ..addText(value);
      final p = b.build()..layout(ParagraphConstraints(width: max));
      canvas.drawParagraph(p, Offset(x, y));
      p.dispose();
    }

    label('TIPSTROKE   /   STUDIO TEST', 40, 23, 17, 0xffff9369, bold: true);
    label(
      'Was beim Vergrößern mit der Farbe passiert',
      40,
      51,
      34,
      0xfff7f8fc,
      bold: true,
    );
    label(
      'Derselbe Ausschnitt mit Watercolor Wash und fünf druckabhängigen Linien, jeweils 8-fach vergrößert.',
      40,
      105,
      19,
      0xffc3c7ce,
    );
    for (final (i, image) in examples.indexed) {
      final x = 40 + 440 * i.toDouble(), rect = Rect.fromLTWH(x, 157, 416, 416);
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(12)),
      );
      canvas.drawRect(rect, Paint()..color = const Color(0xffffffff));
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        rect,
        Paint()..filterQuality = FilterQuality.none,
      );
      canvas.restore();
      label(
        ['Bild vergrößert', 'Linien neu berechnet', 'Farbe neu gemischt'][i],
        x,
        593,
        24,
        0xfff7f8fc,
        bold: true,
        max: 415,
      );
      label(
        [
          'Die ursprünglichen 52 × 52 Pixel werden als ganze Blöcke sichtbar.',
          'Die feinen Linien bleiben scharf. Die Farbe bewahrt ihre ursprüngliche Struktur.',
          'Auch die Farbstruktur wird feiner. Der Verlauf kann sich beim Mischen ändern.',
        ][i],
        x,
        637,
        18,
        0xffc3c7ce,
        max: 414,
      );
    }
    final pic = recorder.endRecording();
    final rendered = await pic.toImage(1376, 724);
    pic.dispose();
    final bytes = await rendered.toByteData(format: ImageByteFormat.png);
    rendered.dispose();
    expect(bytes!.lengthInBytes, greaterThan(10000));
    final out = Platform.environment['WORLD_SAMPLE'];
    if (out != null)
      await File(out).writeAsBytes(bytes.buffer.asUint8List(), flush: true);
  });
}
