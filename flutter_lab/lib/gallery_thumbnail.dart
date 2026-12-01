import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import 'sketch.dart';
import 'sketch_store.dart';
import 'motion_export.dart' show renderClipFrame;
import 'video_renderer.dart';

typedef _Preview = ({int width, int height, Uint8List bytes, int turns});
Uint8List _encode(_Preview p) {
  final image = img.Image.fromBytes(
    width: p.width,
    height: p.height,
    bytes: p.bytes.buffer,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return img.encodePng(
    p.turns == 0 ? image : img.copyRotate(image, angle: p.turns * 90),
  );
}

_Preview _sample(Sketch doc, int longest) {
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
  return (
    width: w,
    height: h,
    bytes: bytes,
    turns: doc.galleryRotationQuarterTurns,
  );
}

Future<Uint8List> galleryArtworkFile(File file, int maxEdge) async {
  final doc = Sketch();
  await SketchStore(file).open(doc);
  return _renderArtwork(doc, file, maxEdge);
}

Future<Uint8List> _renderArtwork(Sketch doc, File file, int maxEdge) async {
  final scale = math.min(1.0, maxEdge / math.max(doc.width, doc.height));
  final w = math.max(1, (doc.width * scale).round()),
      h = math.max(1, (doc.height * scale).round());
  final media = await videoFrameRgba(
    doc,
    file.parent,
    doc.videoPositionUs,
    w,
    h,
  );
  final rgba = await renderClipFrame(
    doc,
    w,
    h,
    video: media,
    backgroundOnly: doc.videoEdit != null && !doc.mediaDrawingActive,
  );
  return compute(_encode, (
    width: w,
    height: h,
    bytes: rgba,
    turns: doc.galleryRotationQuarterTurns,
  ));
}

Future<void> saveGalleryThumbnail(Sketch doc, File project) async {
  final png = doc.videoEdit != null && doc.previewBase == null
      ? await _renderArtwork(doc, project, 144)
      : await compute(_encode, _sample(doc, 144));
  final file = File('${project.parent.path}/thumbnail.png');
  final temp = File('${file.path}.tmp');
  await temp.writeAsBytes(png, flush: true);
  await temp.rename(file.path);
}
