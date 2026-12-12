import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import 'sketch.dart';
import 'page_book.dart';
import 'gallery_resample.dart';
import 'sketch_store.dart';
import 'motion_export.dart' show renderClipSnapshot;
import 'video_renderer.dart';

typedef _Preview = ({int width, int height, Uint8List bytes, int turns});
Uint8List _encode(_Preview p) {
  final image = img.Image.fromBytes(
    width: p.width,
    height: p.height,
    bytes: p.bytes.buffer,
    bytesOffset: p.bytes.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return img.encodePng(
    p.turns == 0 ? image : img.copyRotate(image, angle: p.turns * 90),
  );
}

Future<Uint8List> galleryArtworkFile(File file, int maxEdge,{PageBook? book}) async {
  final doc = Sketch();
  await SketchStore(file).readArtwork(doc);
  book?.resolveColors(doc);
  return renderGalleryCover(doc, file.parent, maxEdge);
}

Future<Uint8List> renderGalleryCover(
  Sketch doc,
  Directory directory,
  int maxEdge,
) async {
  final scale = math.min(1.0, maxEdge / math.max(doc.width, doc.height));
  final w = math.max(1, (doc.width * scale).round()),
      h = math.max(1, (doc.height * scale).round());
  final painting = doc.snapshotForDisk(currentFrameOnly: true);
  final Uint8List rgba;
  if (doc.videoEdit?.hasPaintLayerPlacement == true) {
    rgba = (await resampleLayeredPreview(doc, directory, painting, w, h))!;
  } else {
    final media = await videoFrameRgba(
      doc,
      directory,
      doc.videoPositionUs,
      w,
      h,
    );
    rgba = scale < 1
        ? await resampleGallery(painting, w, h, media)
        : await renderClipSnapshot(painting, w, h, video: media);
  }
  return compute(_encode, (
    width: w,
    height: h,
    bytes: rgba,
    turns: painting.galleryRotationQuarterTurns,
  ));
}

File galleryAreaMarker(Directory project) =>
    File('${project.path}/thumbnail.area-v1');

Future<void> saveGalleryThumbnail(Sketch doc, File project) async {
  final png = await renderGalleryCover(doc, project.parent, 144);
  final file = File('${project.parent.path}/thumbnail.png');
  final temp = File('${file.path}.tmp');
  await temp.writeAsBytes(png, flush: true);
  await temp.rename(file.path);
  await galleryAreaMarker(project.parent).create();
}
