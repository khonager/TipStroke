import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart' show Sketch, DrawingTool, RevealPoint;
import 'package:ink_lab/world/world_book.dart';
import 'package:ink_lab/world/paint_patch.dart';

RevealPoint pen(double x, double y, int i) => (
  point: Offset(x, y),
  pressure: .6 + i % 5 * .085,
  tilt: .21,
  direction: .8,
  speed: 12.0,
  micros: i * 10000,
);
final brush = paintPresets().singleWhere((b) => b.id == 'paint-wash-v1');
final strokes = [
  for (final j in [0, 1])
    WorldStroke(
      brush: brush,
      samples: [
        for (int i = 0; i <= 20; i++)
          j == 0 ? pen(123, 42 + i * 8, i) : pen(36 + i * 9, 122 + i * 1.25, i),
      ],
      seed: 131 + j,
      color: j == 0 ? 0xff1050ad : 0xffbe271c,
      width: 48,
      opacity: .88,
    ),
];

Sketch native(int scale, {List<WorldStroke>? commands}) {
  final ref = Sketch(width: 256 * scale, height: 256 * scale)
    ..inkMode = InkMode.baseline
    ..tool = DrawingTool.pen;
  ref.tips.useScreenSize = false;
  for (final s in commands ?? strokes) {
    ref
      ..libraryBrush = s.brush
      ..size = scale * s.width
      ..tipOpacity = s.opacity
      ..color = s.color;
    for (final (i, p) in s.samples.indexed) {
      ref.strokeSpeed = p.speed;
      if (i == 0) {
        ref.start(
          p.point * scale.toDouble(),
          p.pressure,
          p.tilt,
          p.direction,
          colorSeed: s.seed,
        );
      } else {
        ref.extend(p.point * scale.toDouble(), p.pressure, p.tilt, p.direction);
      }
    }
    ref.finish();
  }
  return ref;
}

Future<File> render(WorldBook doc, Rect r, int density) async {
  final dir = await Directory.systemTemp.createTemp('world-export');
  addTearDown(() => dir.delete(recursive: true));
  final file = File('${dir.path}/output.png');
  final sink = file.openWrite();
  try {
    await doc.export(sink, r, density);
  } finally {
    await sink.close();
  }
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('wet region inside PNG equals the working pigment plane and is explicitly unlike a new 4x simulation', () async {
    final doc = WorldBook();
    addTearDown(doc.dispose);
    for (final s in strokes) {
      await doc.wash(s);
    }
    final one = native(1), four = native(4);
    int nativeErrors = 0,
        hybridErrors = 0,
        changed = 0,
        active = 0,
        absolute = 0;
    const r = Rect.fromLTWH(0, 0, 256, 256);
    final png = await render(doc, r, 4);
    final codec = await instantiateImageCodec(await png.readAsBytes());
    final frame = (await codec.getNextFrame()).image;
    final data = Uint8List.sublistView(
      (await frame.toByteData(format: ImageByteFormat.rawStraightRgba))!,
    );
    expect([frame.width, frame.height], [1024, 1024]);
    frame.dispose();
    codec.dispose();
    for (int y = 0; y < 256; y++)
      for (int x = 0; x < 256; x++) {
        if (doc.nativePixel(x, y) != one.layerPixel(0, x, y)) nativeErrors++;
      }
    for (int y = 0; y < 1024; y++)
      for (int x = 0; x < 1024; x++) {
        final a = data[(y * 1024 + x) * 4 + 3],
            b = four.layerPixel(0, x, y) >>> 24;
        if (a != one.layerPixel(0, x ~/ 4, y ~/ 4) >>> 24) hybridErrors++;
        if (a != 0 || b != 0) active++;
        if (a != b) {
          changed++;
          absolute += (a - b).abs();
        }
      }
    print(
      'WASH errors=$nativeErrors exportAlphaErrors=$hybridErrors changed=$changed active=$active meanActiveAlphaDifference=${absolute / active}',
    );
    expect(nativeErrors, 0);
    expect(hybridErrors, 0);
    expect(changed, greaterThan(0));
  });
  test('4x reconstruction retains pickup outside the region, with complete preflight', () async {
    final doc = WorldBook();
    addTearDown(doc.dispose);
    for (final s in strokes) {
      await doc.wash(s);
    }
    await doc.wash(
      WorldStroke(
        brush: brush,
        samples: [pen(89001, 24002, 0)],
        seed: 5,
        color: 0xffaae029,
        width: 55,
      ),
    );
    final snapshot = doc.checkpoint();
    final four = native(4);
    // The blue stroke touches the red one before it enters this crop.
    const r = Rect.fromLTWH(163, 90, 80, 99);
    final watch = Stopwatch()..start();
    final proof = await doc.printProof(r, 4);
    addTearDown(proof.dispose);
    expect(proof.length, 2);
    int wrong = 0;
    for (int y = 0; y < 1024; y++)
      for (int x = 0; x < 1024; x++) {
        if (proof.nativePixel(x, y) != four.layerPixel(0, x, y)) wrong++;
      }
    print(
      'PRINT_PROOF rawMismatches=$wrong ms=${watch.elapsedMilliseconds} bytes=${proof.paintBytes}',
    );
    expect(wrong, 0);
    final folder = await Directory.systemTemp.createTemp('tip-world-print');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/reconstructed.png');
    final out = file.openWrite();
    try {
      await doc.exportProof(out, r, 4);
    } finally {
      await out.close();
    }
    final codec = await instantiateImageCodec(await file.readAsBytes());
    final image = (await codec.getNextFrame()).image;
    expect([image.width, image.height], [320, 396]);
    final pixels = Uint8List.sublistView(
      (await image.toByteData(format: ImageByteFormat.rawStraightRgba))!,
    );
    int alphaErrors = 0;
    for (int y = 0; y < image.height; y++)
      for (int x = 0; x < image.width; x++) {
        if (pixels[(y * image.width + x) * 4 + 3] !=
            (four.layerPixel(0, x + 652, y + 360) >>> 24))
          alphaErrors++;
      }
    image.dispose();
    codec.dispose();
    expect(alphaErrors, 0);
    final blank = File('${folder.path}/refused.png');
    final sink = blank.openWrite();
    try {
      await expectLater(doc.exportProof(sink, r, 128), throwsUnsupportedError);
    } finally {
      await sink.close();
    }
    expect(await blank.length(), 0);
    expect(doc.checkpoint(), snapshot);
  });
  test('export signed coordinates as a 16K-wide region without filling the world or disturbing the display cache', () async {
    final doc = WorldBook();
    addTearDown(doc.dispose);
    const origin = 1073741824.0;
    await doc.pen(
      [pen(origin - 1010, 0, 0), pen(origin + 1010, 12, 1)],
      width: 1.25,
      color: 0xff136348,
    );
    final pic = await doc.view(
      const Rect.fromLTWH(origin - 240, -120, 480, 240),
      1,
    );
    pic.dispose();
    final before = doc.cacheBytes;
    final sw = Stopwatch()..start();
    final out = await render(
      doc,
      const Rect.fromLTWH(origin - 1024, -32, 2048, 64),
      8,
    );
    final header = ByteData.sublistView(
      Uint8List.fromList(await out.openRead(0, 24).first),
    );
    expect([header.getUint32(16), header.getUint32(20)], [16384, 512]);
    expect(await out.length(), greaterThan(1200));
    expect(doc.cacheBytes, before);
    expect(doc.paintBytes, 0);
    print(
      'LARGE_PNG ms=${sw.elapsedMilliseconds} bytes=${await out.length()} cached=$before',
    );
  });
}
