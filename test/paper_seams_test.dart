import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/artwork_export.dart';
import 'package:ink_lab/gallery_resample.dart';
import 'package:ink_lab/paper_preview.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

const materials = [PaperSurface.smooth, PaperSurface.rough, PaperSurface.linen];
const tint = 0xfff4efe7;
void main() {
  testWidgets(
    'A lost perimeter texel never enters the repeat or filter footprint',
    (t) async {
      await t.runAsync(() async {
        const side = PaperSurface.side + 6;
        final tile = ui.PictureRecorder();
        // Leave the outermost row and column clear on all sides to simulate
        // offscreen coverage loss independent of the test device's backend.
        Canvas(tile).drawRect(
          const Rect.fromLTWH(1, 1, side - 2.0, side - 2.0),
          Paint()..color = const Color(0xffd0d0d0),
        );
        final source = tile.endRecording();
        final texture = await source.toImage(side, side);
        for (final mode in [BlendMode.src, BlendMode.srcOver]) {
          final frame = ui.PictureRecorder();
          final canvas = Canvas(frame)
            ..translate(-.34, -.71)
            ..scale(3.52);
          paintPaperRepeats(
            canvas,
            const Rect.fromLTWH(0, 0, 389, 263),
            texture,
            Paint()
              ..filterQuality = FilterQuality.low
              ..isAntiAlias = false
              ..blendMode = mode
              ..color = const Color(0x80ffffff),
          );
          final picture = frame.endRecording();
          final output = await picture.toImage(1109, 779);
          final rgba = (await output.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          ))!;
          for (var i = 0; i < rgba.lengthInBytes; i += 4) {
            if (rgba.getUint8(i + 3) != 128 ||
                (rgba.getUint8(i) - 208).abs() > 1) {
              fail(
                'Bad coverage at ${i ~/ 4 % 1109},${i ~/ 4 ~/ 1109} with $mode',
              );
            }
          }
          output.dispose();
          picture.dispose();
        }
        texture.dispose();
        source.dispose();
      });
    },
  );

  testWidgets('Panned, rotated and magnified paper has no coverage holes', (
    t,
  ) async {
    await t.runAsync(() async {
      for (final surface in materials) {
        for (final zoom in [.37, 1.0, 1.778, 3.52, 9.25]) {
          for (final angle in [0.0, .327]) {
            final recorder = ui.PictureRecorder();
            final c = Canvas(recorder)
              ..translate(205.3, 146.7)
              ..rotate(angle)
              ..scale(zoom)
              ..translate(-256, -384);
            paintPaper(
              c,
              const Rect.fromLTWH(-1024, -1024, 2561, 2563),
              surface,
              const Color(0x80f4efe7),
            );
            final pic = recorder.endRecording();
            final image = await pic.toImage(411, 293);
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.rawStraightRgba,
            ))!;
            for (int i = 0; i < data.lengthInBytes; i += 4) {
              final a = data.getUint8(i + 3), r = data.getUint8(i);
              if ((a - 128).abs() > 1 || r < 175) {
                fail(
                  '$surface $zoom $angle at ${i ~/ 4 % 411},${i ~/ 4 ~/ 411} has alpha $a red $r',
                );
              }
            }
            image.dispose();
            pic.dispose();
          }
        }
      }
    });
  });
  test(
    'Odd-sized sparse paper agrees across raster tiles, preview and export',
    () async {
      const w = 389, h = 263;
      final doc = Sketch(width: w, height: h)
        ..addImportedTiles(0, {
          0: Uint32List(Sketch.tilePixels)..[0] = 0xff334455,
          5: Uint32List(Sketch.tilePixels)..[41] = 0xff443322,
        });
      for (final material in materials) {
        doc.setBackground(tint, 1, surface: material);
        final saved = doc.snapshotForDisk();
        final thumb = (await resamplePreview(saved, w, h, null))!;
        img.Image encode(ArtworkFormat format) => img.decodeImage(
          encodeArtwork((
            document: saved,
            format: format,
            divisor: 1,
            whitePaper: true,
            quality: 98,
          )),
        )!;
        final png = encode(ArtworkFormat.png),
            jpeg = encode(ArtworkFormat.jpeg);
        for (final x in [126, 127, 128, 129, 255, 256, 383, 384, 388]) {
          for (final y in [0, 1, 126, 127, 128, 129, 255, 256, 262]) {
            final expected = material.pixel(tint, x, y) & 255;
            expect(doc.compositePixel(x, y) & 255, expected);
            expect(png.getPixel(x, y).b, expected);
            expect(thumb[(y * w + x) * 4 + 2], expected);
            expect(jpeg.getPixel(x, y).b, closeTo(expected, 12));
          }
        }
      }
    },
  );
  testWidgets('Layers surface samples and canvas at 352% remain filled', (
    t,
  ) async {
    const size = Size(1152, 720);
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 647, height: 515)..setBackground(tint, 1));
    await t.binding.setSurfaceSize(size);
    await t.pumpAndSettle();
    final p = view.paper;
    p.zoom = 3.52 / p.base;
    p.pan = const Offset(-12.4, 26.5);
    p.setState(() {});
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsIdentifier('editor-layers'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Canvas background'));
    await t.pumpAndSettle();
    await t.tap(find.text('Surfaces'));
    await t.pumpAndSettle();
    for (final surface in materials) {
      await t.tap(find.text(surface.label));
      await t.pumpAndSettle();
      expect(p.widget.doc.displaySurface, surface);
      final finder = find.byWidgetPredicate(
        (w) => w is PaperPreview && w.surface == surface,
      );
      final rect = t.getRect(finder).deflate(9);
      expect(rect.width, greaterThan(128));
      final root = t.binding.renderViews.single.debugLayer as OffsetLayer;
      await t.runAsync(() async {
        final image = await root.toImage(Offset.zero & size);
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        ))!;
        for (int y = rect.top.ceil(); y < rect.bottom; y++) {
          for (int x = rect.left.ceil(); x < rect.right; x++) {
            if (data.getUint8((y * image.width + x) * 4) < 175)
              fail('Dark $surface swatch at $x, $y');
          }
        }
        image.dispose();
      });
      final pixels = await view.pixels();
      final edge = view.screen(256, 256);
      for (int i = -30; i <= 30; i++) {
        for (int j = -30; j <= 30; j++) {
          final color = pixels(edge.dx.round() + i, edge.dy.round() + j);
          if (color >>> 24 < 175 || color & 255 != 255)
            fail('Dark $surface seam at $i,$j');
        }
      }
    }
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Close layers'));
    await t.pumpAndSettle();
    await view.close();
  });
}
