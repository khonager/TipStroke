import 'dart:async' show Completer;
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/vector_source.dart';
import 'package:ink_lab/world/paint_patch.dart';
import 'package:ink_lab/world/world_book.dart';

import 'world_logo_fixture.dart';

RevealPoint point(Offset pos, int i) => (
  point: pos,
  pressure: .7 + .25 * math.sin(i * .11),
  tilt: .12,
  direction: .25,
  speed: 68,
  micros: 9000 * i,
);
Future<void> color(WorldBook doc) async {
  final wash = paintPresets().singleWhere((b) => b.id == 'paint-wash-v1');
  for (final (j, ink) in [0xff0b8398, 0xfffb6442].indexed) {
    await doc.wash(
      WorldStroke(
        brush: wash,
        samples: [
          for (int i = 0; i <= 32; i++)
            point(
              j == 0
                  ? Offset(-148 + 9.25 * i, -38 + 2.4 * i)
                  : Offset(-52 + 3.25 * i, -105 + 6.5 * i),
              i,
            ),
        ],
        seed: 16 + j,
        color: ink,
        width: 64,
        opacity: .93,
      ),
    );
  }
}

Future<Uint8List> bytes(Image image) async {
  try {
    return Uint8List.sublistView(
      (await image.toByteData(format: ImageByteFormat.rawRgba))!,
    );
  } finally {
    image.dispose();
  }
}

Future<Uint8List> view(WorldBook doc, Rect area, double d) async {
  final pic = await doc.view(area, d);
  try {
    return await bytes(
      await pic.toImage((area.width * d).round(), (area.height * d).round()),
    );
  } finally {
    pic.dispose();
  }
}

// Independent, continuous, untiled rendering of the one crop used only for
// this oracle. Draw a single native pigment image and direct vector paths.
Future<Uint8List> continuous(
  WorldBook book,
  int scale, {
  required bool artboard,
}) async {
  // Evaluate two independent no-tile oracles. Rasterizers can choose
  // different cubic coverage when translated relative to the clip. Use
  // the original logo artboard phase for the strict pixel comparison.
  final crop = artboard
      ? origin & logoSize
      : const Rect.fromLTWH(-176, -144, 352, 288);
  final w = crop.width.toInt(), h = crop.height.toInt();
  final raw = Uint8List(w * h * 4);
  int k = 0;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final p = book.nativePixel(x + crop.left.toInt(), y + crop.top.toInt());
      final a = p >>> 24;
      for (final b in [16, 8, 0]) {
        raw[k++] = (((p >>> b) & 255) * a + 127) ~/ 255;
      }
      raw[k++] = a;
    }
  }
  final result = Completer<Image>();
  decodeImageFromPixels(raw, w, h, PixelFormat.rgba8888, result.complete);
  final base = await result.future;
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale.toDouble());
  canvas.drawImage(
    base,
    Offset.zero,
    Paint()..filterQuality = FilterQuality.none,
  );
  canvas.translate(origin.dx - crop.left, origin.dy - crop.top);
  book.logo(logoId)!.paint(canvas);
  final pic = recorder.endRecording();
  base.dispose();
  try {
    return await bytes(await pic.toImage(w * scale, h * scale));
  } finally {
    pic.dispose();
  }
}

Future<Uint8List> png(WorldBook doc, int scale) async {
  final folder = await Directory.systemTemp.createTemp('world-logo');
  addTearDown(() => folder.delete(recursive: true));
  final path = Platform.environment['LOGO_EVIDENCE'];
  final file = File('${path ?? folder.path}/TipStroke-logo-${scale}x.png');
  final out = file.openWrite();
  try {
    await doc.export(out, crop, scale);
  } finally {
    await out.close();
  }
  final codec = await instantiateImageCodec(await file.readAsBytes());
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  expect([image.width, image.height], [352 * scale, 288 * scale]);
  return bytes(image);
}

// A separate finite deliverable for the released editor. The wet plane is
// ordinary editable paint. Preserve the logo as live, local SVG geometry.
Future<void> checkNative(WorldBook world, Directory temp) async {
  final drawing = Sketch(
    width: crop.width.toInt(),
    height: crop.height.toInt(),
  );
  const s = Sketch.tileSize;
  final tiles = <int, Uint32List>{};
  for (int y = 0; y < drawing.height; y++) {
    for (int x = 0; x < drawing.width; x++) {
      final v = world.nativePixel(crop.left.toInt() + x, crop.top.toInt() + y);
      // The normal editor exports only visible paint. Drop hidden RGB
      // in fully transparent samples at this explicit interchange boundary.
      if (v >>> 24 == 0) continue;
      final i = y ~/ s * drawing.columns + x ~/ s;
      (tiles[i] ??= Uint32List(Sketch.tilePixels))[(y % s) * s + x % s] = v;
    }
  }
  drawing.addImportedTiles(0, tiles);
  drawing.renameLayer(0, 'Watercolor Wash');
  final offset = origin - crop.topLeft;
  final art = world.logo(logoId)!.transformed((p) => p + offset, 1, crop.size);
  expect(await drawing.commitVector(art, name: 'Loop'), isTrue);
  final dir = Platform.environment['LOGO_EVIDENCE'] ?? temp.path;
  final file = File('$dir/TipStroke-Loop-and-Wash.tipstroke');
  writeNativePackages(file, [
    (name: 'Loop and Wash', drawing: drawing.snapshotForDisk()),
  ]);
  final opened = (await openNativePackage(file)).single.sketch;
  expect(opened.layerCount, 2);
  expect(opened.layerName(0), 'Watercolor Wash');
  expect(opened.vectorSource(1)!.metadata, art.metadata);
  for (final entry in tiles.entries) {
    expect(opened.rawPaintTile(entry.key, 0), orderedEquals(entry.value));
  }
  for (int i = 0; i < drawing.tileCount; i++) {
    expect(opened.compositeTile(i), drawing.compositeTile(i));
  }
  final after = MovePathNode(opened.vectorSource(1)!, 0, 1, const Offset(2, 3));
  expect(await opened.applyPathCommand(1, after), isTrue);
  expect(opened.vectorSource(1)!.metadata, isNot(art.metadata));
  opened.undo();
  expect(opened.vectorSource(1)!.metadata, art.metadata);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('immutable logo path command survives undo, SVG exchange and checkpoint alongside overlapping pigment', () async {
    final b = WorldBook();
    addTearDown(b.dispose);
    await addLogo(b);
    await color(b);
    final before = b.logo(logoId)!;
    final base = await view(b, crop, 1);
    final pigment = b.nativePixel(0, 0);
    expect(pigment >>> 24, greaterThan(0));
    expect(before.mark(0).commands, contains('C'));
    await b.editLogo(logoId, MovePathNode(before, 0, 1, const Offset(-8, 12)));
    final changed = b.logo(logoId)!;
    expect(
      changed.mark(0).points[1],
      before.mark(0).points[1] + const Offset(-8, 12),
    );
    final edited = await view(b, crop, 1);
    expect(edited, isNot(orderedEquals(base)));
    await b.undo();
    expect(await view(b, crop, 1), orderedEquals(base));
    await b.redo();
    expect(await view(b, crop, 1), orderedEquals(edited));
    expect(b.nativePixel(0, 0), pigment);
    final svg = changed.metadata;
    expect(svg, isNot(contains('<image')));
    expect(VectorSource.importSvg(svg, logoSize).metadata, svg);
    final path = Platform.environment['LOGO_EVIDENCE'];
    if (path != null)
      await File('$path/TipStroke-loop.svg').writeAsString(svg, flush: true);
    final dir = await Directory.systemTemp.createTemp('world-history');
    addTearDown(() => dir.delete(recursive: true));
    final file = await File('${dir.path}/logo.json')
        .writeAsString(b.checkpoint(), flush: true);
    final reopened = await WorldBook.restore(await file.readAsString());
    addTearDown(reopened.dispose);
    expect(reopened.logo(logoId)!.metadata, svg);
    expect(reopened.nativePixel(0, 0), pigment);
    expect(await view(reopened, crop, 1), orderedEquals(edited));
    await reopened.undo();
    expect(reopened.logo(logoId)!.metadata, before.metadata);
    await reopened.undo();
    expect(reopened.nativePixel(0, 0), isNot(pigment));
    await reopened.redo();
    await reopened.redo();
    for (int i = 0; i < 7; i++) {
      final pic = await reopened.view(
        crop.translate((i - 3) * 64.0, i * 8.0),
        [.5, 1.4, 2.0, 3.0][i % 4],
      );
      pic.dispose();
    }
    expect(await view(reopened, crop, 1), orderedEquals(edited));
    expect(reopened.checkpoint(), b.checkpoint());
    await checkNative(reopened, dir);
    final high = await reopened.printProof(crop, 4);
    addTearDown(high.dispose);
    expect(high.logo(logoId)!.metadata, svg);
    expect(high.length, 3);
    if (path != null) {
      final output = File('$path/TipStroke-logo-resimulated-4x.png')
          .openWrite();
      try {
        await reopened.exportProof(output, crop, 4);
      } finally {
        await output.close();
      }
    }
    for (final d in [1, 4]) {
      final whole = await continuous(reopened, d, artboard: false);
      final art = await continuous(reopened, d, artboard: true);
      final src = Uint8List.fromList(whole);
      final left = ((origin.dx - crop.left) * d).round(),
          top = ((origin.dy - crop.top) * d).round();
      final stride = (logoSize.width * d * 4).round();
      for (int y = 0; y < logoSize.height * d; y++) {
        final start = ((top + y) * 352 * d + left) * 4;
        src.setRange(start, start + stride, art, y * stride);
      }
      final dst = await png(reopened, d);
      final w = 352 * d;
      int changed = 0,
          worst = 0,
          seam = 0,
          holes = 0,
          seamPeak = 0,
          phaseChanges = 0,
          maxPhaseChange = 0;
      for (var i = 0; i < src.length; i += 4) {
        int delta = 0;
        for (int c = 0; c < 4; c++)
          delta = math.max(delta, (src[i + c] - dst[i + c]).abs());
        final x = i ~/ 4 % w, y = i ~/ 4 ~/ w;
        if (whole[i + 3] != src[i + 3]) phaseChanges++;
        maxPhaseChange = math.max(
          maxPhaseChange,
          (whole[i + 3] - src[i + 3]).abs(),
        );
        final edge = [
          (x - 176 * d) * 2,
          (y - 144 * d) * 2,
          x - 176 * d,
          y - 144 * d,
          x,
          y,
        ].any((v) => v % 256 <= 1 || v % 256 >= 254);
        if (delta != 0) changed++;
        worst = math.max(worst, delta);
        if (edge) {
          if (delta != 0) seam++;
          seamPeak = math.max(seamPeak, delta);
          if (src[i + 3] >= 245 && dst[i + 3] < 238) holes++;
        }
      }
      print(
        'LOGO ${d}x changed=$changed worst=$worst changedAtSeam=$seam seamPeak=$seamPeak holes=$holes phaseChanges=$phaseChanges maxPhaseChange=$maxPhaseChange',
      );
      expect(holes, 0);
      expect(seamPeak, lessThanOrEqualTo(1));
      expect(worst, lessThanOrEqualTo(1));
    }
  });
}
