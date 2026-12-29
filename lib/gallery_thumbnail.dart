import 'dart:io';

import 'package:archive/archive.dart' show getCrc32;

import 'gallery_manifest.dart';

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

Future<Uint8List> galleryArtworkFile(
  File file,
  int maxEdge, {
  PageBook? book,
}) async {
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

String _stamp(String revision, String? palette, Uint8List bytes) =>
    '$revision:${palette ?? ''}:${getCrc32(bytes)}';

Future<Uint8List?> cachedGalleryCover(
  File project,
  String revision,
  String? palette,
) async {
  final marker = galleryAreaMarker(project.parent);
  try {
    if (!await marker.exists()) return null;
    final stamp = await marker.readAsString();
    if (!stamp.startsWith('$revision:${palette ?? ''}:')) return null;
    final bytes = await File('${project.parent.path}/thumbnail.png')
        .readAsBytes();
    return stamp == _stamp(revision, palette, bytes) ? bytes : null;
  } on IOException {
    return null;
  } on FormatException {
    return null;
  }
}

Future<void> _publish(
  File project,
  Uint8List png,
  String revision,
  String? palette,
) async {
  final file = File('${project.parent.path}/thumbnail.png');
  final temp = File(
    '${file.path}.${math.Random.secure().nextInt(1 << 32)}.tmp',
  );
  try {
    await temp.writeAsBytes(png, flush: true);
    // Painting, switching pages or a second window may have saved meanwhile.
    if ((await galleryManifest(project)).revision != revision) return;
    await temp.rename(file.path);
    await galleryAreaMarker(project.parent)
        .writeAsString(_stamp(revision, palette, png));
  } finally {
    if (await temp.exists()) await temp.delete();
  }
}

Future<void> saveGalleryThumbnail(
  Sketch doc,
  File project, {
  String? palette,
}) async {
  final (revision, png) = await (
    galleryManifest(project),
    renderGalleryCover(doc, project.parent, 144),
  ).wait;
  await _publish(project, png, revision.revision, palette);
}

// One artwork decode at a time. Cached cards never wait behind a repair.
Future<void> _repairs = Future.value();

Future<Uint8List> loadGalleryCover(File project, {PageBook? book}) async {
  final revision = (await galleryManifest(project)).revision;
  final palette = book?.paletteRevision;
  final cached = await cachedGalleryCover(project, revision, palette);
  if (cached != null) return cached;
  final work = _repairs.then((_) async {
    final current = (await galleryManifest(project)).revision;
    final existing = await cachedGalleryCover(project, current, palette);
    if (existing != null) return existing;
    final png = await galleryArtworkFile(project, 144, book: book);
    if (current.isNotEmpty && palette == book?.paletteRevision) {
      try {
        await _publish(project, png, current, palette);
      } on IOException {
        // A read-only folder or a full disk must not hide readable artwork.
      }
    }
    return png;
  });
  _repairs = work.then<void>((_) {}, onError: (Object _) {});
  return work;
}
