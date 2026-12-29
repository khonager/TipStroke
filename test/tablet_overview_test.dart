import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/linked_paint.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/tile_overview.dart';

// Positions and view transform from the signed 768x1024 Android capture. Its
// 610px fitted square starts at (151, 232) on the unconstrained canvas.
final screenRows = [
  360,
  370,
  380,
  390,
  for (int i = 0; i < 32; i++) 425 + i * 7,
];
Offset sample(int sx, int sy) =>
    Offset((sx - 151) * 8192 / 610, (sy - 232) * 8192 / 610);
Sketch specimen(bool light) {
  final doc = Sketch(width: 8192, height: 8192)
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..size = 10
    ..color = light ? 0xffeeeeee : 0xff25232b;
  if (light) doc.setBackground(0xff242424, 1);
  for (final sy in screenRows) {
    doc.start(sample(295, sy), 1, 0, 0);
    doc.extend(sample(473, sy), 1, 0, 0);
    doc.finish();
  }
  return doc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('linked uploads match recolored tiles at every zoom level', () {
    final random = Random(486);
    final tile = Uint32List.fromList(List.generate(128 * 128, (_) => random.nextInt(1 << 32)));
    for (final color in [0xff8215cf, 0xff000000, 0xffffffff]) {
      final painted = linkedPaintTile(tile, color)!;
      for (var step = 1; step <= 128; step *= 2) {
        expect(linkedTileBgra(tile, 128, step, color), tileBgra(painted, 128, step));
      }
    }
  });
  test('an 8K view scans touched columns and retains them through undo', () {
    final doc = Sketch(width: 8192, height: 8192);
    int candidates() {
      int count = 0;
      for (int y = 0; y < doc.rows; y++) {
        final row = doc.touchedColumns(y);
        for (int x = row.first; x < row.end; x++) count++;
      }
      return count;
    }

    expect(candidates(), 0);
    doc.start(const Offset(8110, 8110), 1, 0, 0);
    doc.finish();
    expect(doc.touchedColumns(63), (first: 63, end: 64));
    expect(candidates(), 1);
    doc.undo();
    expect(candidates(), 1);
    doc.redo();
    final reopened = Sketch()..restoreFromDisk(doc.snapshotForDisk());
    expect(reopened.touchedColumns(63), (first: 63, end: 64));
    reopened.restoreFromDisk(Sketch(width: 129, height: 128).snapshotForDisk());
    expect(reopened.touchedColumns(0), (first: 2, end: 0));
  });
  test(
    'full-scale texture bytes match straight alpha conversion for every alpha and channel value',
    () {
      final pixels = Uint32List(256 * 256);
      final expected = Uint8List(pixels.length * 4);
      for (var alpha = 0; alpha < 256; alpha++) {
        for (var channel = 0; channel < 256; channel++) {
          final i = alpha * 256 + channel;
          final r = 255 - channel, g = channel ^ 0x55, b = channel;
          pixels[i] = alpha << 24 | r << 16 | g << 8 | b;
          expected[i * 4] = (b * alpha + 127) ~/ 255;
          expected[i * 4 + 1] = (g * alpha + 127) ~/ 255;
          expected[i * 4 + 2] = (r * alpha + 127) ~/ 255;
          expected[i * 4 + 3] = alpha;
        }
      }
      expect(tileBgra(pixels, 256, 1), expected);
    },
  );

  test(
    'area texture weights premultiplied color and alpha independently of GPU filtering',
    () {
      final tile = Uint32List.fromList([
        0xffff0000,
        0x000000ff,
        0xffff0000,
        0x0022ffff,
      ]);
      expect(tileBgra(tile, 2, 2), [0, 0, 128, 128]);
      expect(overviewStep(610 / 8192, 128), 16);
      expect(overviewStep(1, 128), 1);
    },
  );
  test(
    'all overview levels match a premultiplied average for flat and mixed paint',
    () {
      final random = Random(5906);
      final source = Uint32List(128 * 128);
      for (var y = 0; y < 128; y++) {
        final rowColor = random.nextInt(1 << 32);
        for (var x = 0; x < 128; x++) {
          source[y * 128 + x] = switch (y % 3) {
            0 => rowColor,
            1 when x % 16 != 2 => rowColor,
            _ => random.nextInt(1 << 32),
          };
        }
      }
      for (final step in [2, 4, 8, 16, 32, 64, 128]) {
        final expected = <int>[];
        for (var y = 0; y < 128; y += step) {
          for (var x = 0; x < 128; x += step) {
            final colors = [
              for (var dy = 0; dy < step; dy++)
                ...source.sublist(
                  (y + dy) * 128 + x,
                  (y + dy) * 128 + x + step,
                ),
            ];
            for (final shift in [0, 8, 16]) {
              final sum = colors.fold<int>(
                0,
                (s, v) => s + (v >>> 24) * ((v >>> shift) & 255),
              );
              expected.add((sum / (255 * colors.length)).round());
            }
            expected.add(
              (colors.fold<int>(0, (s, v) => s + (v >>> 24)) / colors.length)
                  .round(),
            );
          }
        }
        expect(tileBgra(source, 128, step), expected, reason: 'Step $step');
      }
    },
  );
  test(
    'native-size textures own their bytes and preserve premultiplied edges',
    () {
      final source = Uint32List.fromList([
        0xffabcdef,
        0xff123456,
        0xff000000,
        0xffabcdef,
      ]);
      final opaque = tileBgra(source, 2, 1);
      source[3] = 0x807f32ff;
      final mixed = tileBgra(source, 2, 1);
      expect(opaque.sublist(12), [0xef, 0xcd, 0xab, 0xff]);
      expect(mixed.sublist(12), [128, 25, 64, 128]);
      expect(mixed.sublist(0, 12), opaque.sublist(0, 12));
    },
  );
  for (final light in [false, true]) {
    test(
      'gallery thumbnail credits all 36 recorded 8K bands, light ink = $light',
      () async {
        final doc = specimen(light),
            dir = await Directory.systemTemp.createTemp('tablet-preview');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/sketch');
        await saveGalleryThumbnail(doc, file);
        final preview = img.decodePng(
          await File('${dir.path}/thumbnail.png').readAsBytes(),
        )!;
        expect((preview.width, preview.height), (144, 144));
        for (final y in screenRows) {
          final row = (sample(360, y).dy * 144 / 8192).floor();
          final x = (sample(360, y).dx * 144 / 8192).floor();
          final ink = preview.getPixel(x, row).r.toInt(),
              paper = preview.getPixel(7, row).r.toInt();
          expect(
            light ? ink - paper : paper - ink,
            greaterThan(8),
            reason: 'band at screen y $y',
          );
        }
        expect(await galleryAreaMarker(dir).exists(), true);
      },
    );
  }
  testWidgets(
    'a cold 8K tablet shows every recorded band at its saved document position',
    (t) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(768, 1024);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final dir = Directory.systemTemp.createTempSync('tablet-cold');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/sketch');
      final doc = specimen(false);
      await t.runAsync(() => SketchStore(file).save(doc));
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            home: DrawingPage(sketchFile: file, brushDirectory: dir),
          ),
        ),
      );
      final surface = find.byKey(const ValueKey('drawing-surface'));
      for (int i = 0; i < 200 && surface.evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump();
      }
      expect(surface, findsOneWidget);
      final dynamic painter = t
          .widget<CustomPaint>(
            find
                .descendant(of: surface, matching: find.byType(CustomPaint))
                .first,
          )
          .painter;
      final origin = t.getTopLeft(surface) + (painter.origin as Offset),
          scale = painter.scale as double;
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final marks = screenRows.map((sy) => origin + sample(370, sy) * scale);
      var visible = 0, unexpected = 0;
      for (int i = 0; i < 80 && visible != 36; i++) {
        await t.runAsync(
          () => Future.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump();
        await t.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            bool hasInk(Offset point) {
              for (
                int y = point.dy.floor() - 1;
                y <= point.dy.floor() + 1;
                y++
              ) {
                if (data.getUint8((y * image.width + point.dx.round()) * 4) <
                    230)
                  return true;
              }
              return false;
            }

            visible = marks.where(hasInk).length;
            unexpected = marks
                .where((p) => hasInk(Offset(origin.dx + 500 * scale, p.dy)))
                .length;
          } finally {
            image.dispose();
          }
        });
      }
      expect((visible, unexpected), (36, 0));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );
}
