import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import 'sketch.dart';

typedef _Preview = ({int width, int height, Uint8List bytes});
Uint8List _encode(_Preview p) => img.encodePng(
  img.Image.fromBytes(
    width: p.width,
    height: p.height,
    bytes: p.bytes.buffer,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  ),
);

Future<void> saveGalleryThumbnail(Sketch doc, File project) async {
  const longest = 144;
  final scale = math.min(1.0, longest / math.max(doc.width, doc.height));
  final w = math.max(1, (doc.width * scale).round()),
      h = math.max(1, (doc.height * scale).round());
  final bytes = Uint8List(w * h * 4);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final pixel = doc.compositePixel(
        ((x + .5) * doc.width / w).floor(),
        ((y + .5) * doc.height / h).floor(),
      );
      final i = (y * w + x) * 4;
      bytes[i] = (pixel >> 16) & 255;
      bytes[i + 1] = (pixel >> 8) & 255;
      bytes[i + 2] = pixel & 255;
      bytes[i + 3] = pixel >>> 24;
    }
  }
  final png = await compute(_encode, (width: w, height: h, bytes: bytes));
  final file = File('${project.parent.path}/thumbnail.png');
  final temp = File('${file.path}.tmp');
  await temp.writeAsBytes(png, flush: true);
  await temp.rename(file.path);
}
