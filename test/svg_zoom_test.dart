import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/canvas_diagnostics.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

typedef _Read = int Function(int, int);

Future<_Read> _camera(
  CanvasSnapshot view,
  double scale, {
  Offset pan = Offset.zero,
  double rotation = 0,
}) async {
  final paper = view.paper;
  paper.setState(() {
    paper.zoom = scale / (paper.base as double);
    paper.pan = pan;
    paper.rotation = rotation;
  });
  await view.tester.pump();
  return view.pixels();
}

int _read(_Read read, Offset p) => read(p.dx.floor(), p.dy.floor());

int _rgba(int argb) => ((argb << 8) & 0xffffffff) | (argb >>> 24);

void _expectPixel(int actual, int expected) {
  for (final shift in [0, 8, 16, 24]) {
    expect(
      (actual >> shift) & 255,
      closeTo((expected >> shift) & 255, 2),
      reason: '${actual.toRadixString(16)} vs ${expected.toRadixString(16)}',
    );
  }
}

void main() {
  testWidgets(
    '869% mixed editor draws the curve across tile boundaries at screen detail and keeps hard paint pixels',
    (t) async {
      final doc = Sketch(width: 256, height: 256)
        ..addImportedTiles(0, {
          2: Uint32List(Sketch.tilePixels)..[6 * 128 + 127] = 0xff8844dd,
          3: Uint32List(Sketch.tilePixels)..[6 * 128] = 0xff11bb33,
        });
      expect(
        await t.runAsync(
          () => doc.importSvg(
            '<svg viewBox="0 0 256 256">'
            '<path d="M104 113 C120 110 136 146 152 143" '
            'fill="none" stroke="#202020" stroke-width=".56"/>'
            '</svg>',
          ),
        ),
        isTrue,
      );
      final source = doc.vectorSource(1)!;
      final tile = doc.layerPixel(1, 128, 128);
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final live = view.paper.widget.doc as Sketch;
      final history = live.undoCount;
      view.paper.syncImagesSupported = false;
      final native = await _camera(view, 1);
      _expectPixel(
        _read(native, view.screen(128.5, 128.5)),
        _rgba(live.compositePixel(128, 128)),
      );

      for (final (scale, rotation, pan) in [
        (8.69, 0.0, const Offset(0.45, -3.22)),
        (16.0, .33, const Offset(-8.65, 17.32)),
        (8.69, -.22, const Offset(24.33, -2.8)),
      ]) {
        // An in-flight fill uses the ordinary document compositor. No fill
        // was started, so there's no bloom or actual paint in this baseline.
        view.paper.fillFeedback.preparing = true;
        final legacy = await _camera(view, scale, pan: pan, rotation: rotation);
        view.paper.fillFeedback.preparing = false;
        final pixel = await _camera(view, scale, pan: pan, rotation: rotation);
        final p = view.screen(128, 128), origin = view.screen(0, 0);
        const width = 104;
        final x0 = p.dx.floor() - width ~/ 2, y0 = p.dy.floor() - width ~/ 2;
        final screen = t.getSize(view.canvas);
        final sw = screen.width.round(), sh = screen.height.round();
        // Use the original cubic as the reference, with no native tile stage.
        final reference = (await t.runAsync(() async {
          final recorder = PictureRecorder();
          final canvas = Canvas(recorder)
            ..drawColor(const Color(0xffffffff), BlendMode.src)
            ..translate(origin.dx, origin.dy)
            ..rotate(rotation)
            ..scale(scale);
          source.paint(canvas);
          final picture = recorder.endRecording();
          final image = await picture.toImage(sw, sh);
          final bytes = await image.toByteData(
            format: ImageByteFormat.rawStraightRgba,
          );
          image.dispose();
          picture.dispose();
          return bytes;
        }))!;
        int dark = 0, differences = 0, actualError = 0, legacyError = 0;
        for (var y = 10; y < width - 10; y++) {
          for (var x = 10; x < width - 10; x++) {
            final expected = reference.getUint8(4 * ((y + y0) * sw + x + x0));
            final actual = pixel(x + x0, y + y0) >>> 24;
            if (actual < 50) dark++;
            if ((actual - expected).abs() > 12) differences++;
            actualError += (actual - expected).abs();
            legacyError += ((legacy(x + x0, y + y0) >>> 24) - expected).abs();
          }
        }
        expect(actualError, lessThan(legacyError ~/ 10));
        expect(dark, greaterThan(120), reason: 'thin line coverage at $scale');
        expect(differences, lessThan(50), reason: 'device-space AA at $scale');
        expect(_read(pixel, view.screen(127.75, 134.5)), 0x8844ddff);
        expect(_read(pixel, view.screen(128.25, 134.5)), 0x11bb33ff);
      }
      expect(live.vectorSource(1)!.metadata, source.metadata);
      expect(live.layerPixel(1, 128, 128), tile);
      expect(live.undoCount, history);
      await view.close();
    },
  );

  testWidgets(
    'zoom and pan reuse paint surfaces and memory pressure evicts only disposable textures',
    (t) async {
      final doc = Sketch(width: 256, height: 256)
        ..addImportedTiles(0, {
          3: Uint32List(Sketch.tilePixels)..[0] = 0xff3477ff,
        });
      expect(
        await t.runAsync(
          () => doc.importSvg(
            '<svg viewBox="0 0 256 256">'
            '<rect x="123" y="123" width="5.5" height="12" fill="#663300"/>'
            '</svg>',
          ),
        ),
        isTrue,
      );
      final view = CanvasSnapshot(t);
      await view.open(doc);
      await _camera(view, 8.69);
      await t.tap(find.byTooltip('Canvas actions'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Diagnostics'));
      await t.pumpAndSettle();
      await t.tap(find.text('Diagnostics'));
      await t.pumpAndSettle();
      final measurements = t
          .widget<CanvasDiagnostics>(find.byType(CanvasDiagnostics))
          .measurements;
      final uploads = measurements.textures;
      for (var i = 0; i < 10; i++) {
        final paper = view.paper;
        paper.setState(() {
          paper.pan = Offset(i * 2.0, i * -1.0);
          paper.zoom = (8.69 + i / 10) / (paper.base as double);
        });
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(measurements.textures, uploads);
      t.binding.handleMemoryPressure();
      final pixel = await _camera(view, 16);
      expect(measurements.textures - uploads, 1);
      expect(_read(pixel, view.screen(128.25, 128.5)), 0x663300ff);
      expect(_read(pixel, view.screen(128.75, 128.5)), 0x3477ffff);
      await view.close();
    },
  );

  testWidgets(
    'a hidden translucent paint clip and an SVG clip multiply coverage in order',
    (t) async {
      final mask = Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0x80000000);
      final doc = Sketch(width: 256, height: 256)
        ..addImportedTiles(0, {0: mask, 1: mask})
        ..setLayerVisible(0, false)
        ..setLayerOpacity(0, .15);
      expect(
        await t.runAsync(
          () => doc.importSvg(
            '<svg viewBox="0 0 256 256">'
            '<rect x="118" y="120" width="12.5" height="16" fill="#ff0000"/>'
            '</svg>',
          ),
        ),
        isTrue,
      );
      expect(doc.setLayerClip(1, 0), isTrue);
      doc
        ..addLayer()
        ..addImportedTiles(2, {
          1: Uint32List(Sketch.tilePixels)
            ..fillRange(0, Sketch.tilePixels, 0xff0000ff),
        });
      expect(doc.setLayerClip(2, 1), isTrue);
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final live = view.paper.widget.doc as Sketch;
      final pixel = await _camera(view, 16);
      for (final (x, y) in [(124, 124), (128, 124), (124, 130), (131, 124)]) {
        _expectPixel(
          _read(pixel, view.screen(x + .5, y + .5)),
          _rgba(live.compositePixel(x, y)),
        );
      }
      // Both the paint above and the vector itself end halfway through x=130.
      _expectPixel(
        _read(pixel, view.screen(130.25, 124.5)),
        _rgba(live.compositePixel(129, 124)),
      );
      expect(_read(pixel, view.screen(130.75, 124.5)), 0xffffffff);
      final before = live.vectorSource(1)!.metadata;
      live.setLayerVisible(1, false);
      final hidden = await _camera(view, 16);
      expect(_read(hidden, view.screen(124, 124)), 0xffffffff);
      _expectPixel(
        _read(hidden, view.screen(130.25, 124.5)),
        _rgba(live.compositePixel(129, 124)),
      );
      expect(_read(hidden, view.screen(130.75, 124.5)), 0xffffffff);
      live.undo();
      final restored = await _camera(view, 16);
      _expectPixel(
        _read(restored, view.screen(124, 124)),
        _rgba(live.compositePixel(124, 124)),
      );
      expect(live.vectorSource(1)!.metadata, before);
      await view.close();
    },
  );

  testWidgets(
    'group opacity and Multiply apply once across overlapping paths, between paint layers',
    (t) async {
      final base = Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xff348865);
      final doc = Sketch(width: 256, height: 256)
        ..addImportedTiles(0, {0: base, 1: base, 2: base, 3: base});
      expect(
        await t.runAsync(
          () => doc.importSvg(
            '<svg viewBox="0 0 256 256">'
            '<rect x="114" y="112" width="20.5" height="32" fill="#ff4400"/>'
            '<rect x="126" y="112" width="8.5" height="32" fill="#ff4400"/>'
            '</svg>',
          ),
        ),
        isTrue,
      );
      doc
        ..setLayerOpacity(1, .7)
        ..setLayerBlendMode(1, LayerBlendMode.multiply)
        ..addLayer()
        ..addImportedTiles(2, {
          3: Uint32List(Sketch.tilePixels)..[0] = 0xff0468aa,
        })
        ..groupWithBelow(2)
        ..setGroupAppearance(1, opacity: .6);
      final view = CanvasSnapshot(t);
      await view.open(doc);
      final live = view.paper.widget.doc as Sketch;
      final pixel = await _camera(view, 8.69, rotation: .25);
      for (final x in [120, 127, 128, 135]) {
        _expectPixel(
          _read(pixel, view.screen(x + .5, 128.5)),
          _rgba(live.compositePixel(x, 128)),
        );
      }
      _expectPixel(
        _read(pixel, view.screen(134.25, 128.5)),
        _rgba(live.compositePixel(133, 128)),
      );
      _expectPixel(
        _read(pixel, view.screen(134.75, 128.5)),
        _rgba(live.compositePixel(135, 128)),
      );
      await view.close();
    },
  );
}
