import 'dart:ui';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/artwork_export.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'still export composites the selected media time and keeps transparent margins',
    () async {
      final project = await Directory.systemTemp.createTemp('media-still-');
      addTearDown(() => project.delete(recursive: true));
      final media = await Directory('${project.path}/media').create();
      final blue = img.Image(width: 16, height: 8)
        ..clear(img.ColorRgb8(16, 32, 237));
      await File('${media.path}/blue.png').writeAsBytes(img.encodePng(blue));
      final doc = Sketch(width: 16, height: 16)..videoDirectory = project;
      doc.setVideoEdit(
        VideoEdit(
          {'blue': VideoAsset('blue', 'Blue', 'image', 'blue.png', 200000)},
          [VideoClip('clip', 'blue', 'Blue', 0, 200000)],
        ),
      );
      doc.setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 100000);
      doc
        ..tool = DrawingTool.pen
        ..size = 3
        ..color = 0xffee1122
        ..start(const Offset(4, 8), 1, 0, 0)
        ..finish();
      final artwork = img.decodePng(
        await encodeCurrentArtwork(
          doc,
          ArtworkFormat.png,
          divisor: 1,
          includePaper: false,
        ),
      )!;
      expect(artwork.getPixel(4, 8).r, 238);
      expect(artwork.getPixel(14, 8).b, 237);
      expect(artwork.getPixel(14, 0).a, 0);
      doc.seekVideo(150000);
      final gap = img.decodeWebP(
        await encodeCurrentArtwork(
          doc,
          ArtworkFormat.webp,
          divisor: 2,
          includePaper: true,
        ),
      )!;
      expect([gap.width, gap.height], [8, 8]);
      expect(gap.getPixel(2, 4).b, 237);
      expect(gap.getPixel(7, 0).r, 255);
    },
  );
  test('JPEG and WebP quality reach their encoders', () {
    final doc = Sketch(width: 64, height: 64)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..size = 4;
    for (var i = 0; i < 60; i++) {
      doc.color = 0xff000000 | ((i * 16769023) & 0xffffff);
      doc.start(
        Offset((i * 7 % 64).toDouble(), (i * 13 % 64).toDouble()),
        1,
        0,
        0,
      );
      doc.finish();
    }
    final snapshot = doc.snapshotForDisk(currentFrameOnly: true);
    for (final format in [ArtworkFormat.jpeg, ArtworkFormat.webp]) {
      final sizes = <int>[];
      for (final quality in [20, 95]) {
        final data = encodeArtwork((
          document: snapshot,
          format: format,
          divisor: 1,
          whitePaper: true,
          quality: quality,
        ));
        expect(img.decodeImage(data)!.width, 64);
        sizes.add(data.length);
      }
      expect(sizes[0], lessThan(sizes[1]));
    }
  });
  test(
    'still exports retain visible layer color, alpha and odd canvas bounds',
    () {
      final sketch = Sketch(width: 129, height: 33)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..size = 8
        ..color = 0xff2040cc;
      sketch.start(const Offset(126, 9), 1, 0, 0);
      sketch.finish();
      for (final f in ArtworkFormat.values) {
        final encoded = encodeArtwork((
          document: sketch.snapshotForDisk(currentFrameOnly: true),
          format: f,
          divisor: 2,
          whitePaper: false,
          quality: null,
        ));
        final result = img.decodeImage(encoded)!;
        expect((result.width, result.height), (65, 17));
        if (f != ArtworkFormat.jpeg) {
          expect(result.getPixel(0, 0).a, 0);
          expect(result.getPixel(63, 4).b, 204);
        } else {
          expect(result.getPixel(0, 0).r, greaterThan(245));
        }
      }
    },
  );
  test('a still exports the selected cel without the other frames', () {
    final doc = Sketch(width: 32, height: 32)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..size = 6
      ..color = 0xffff0000;
    doc.start(const Offset(5, 5), 1, 0, 0);
    doc.finish();
    doc.addFrame();
    doc.color = 0xff0000ff;
    doc.start(const Offset(20, 20), 1, 0, 0);
    doc.finish();
    final image = doc.snapshotForDisk(currentFrameOnly: true);
    expect(image.timeline, isNull);
    expect(image.layers.every((layer) => layer.cels.isEmpty), isTrue);
    final bytes = encodeArtwork((
      document: image,
      format: ArtworkFormat.png,
      divisor: 1,
      whitePaper: false,
      quality: null,
    ));
    final png = img.decodePng(bytes)!;
    expect(png.getPixel(5, 5).a, 0);
    expect(png.getPixel(20, 20).b, 255);
    expect(doc.selectedFrame, 1);
  });
}
