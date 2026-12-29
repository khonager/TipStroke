import 'export_destination.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'fine_slider.dart';
import 'tip_icon.dart';
import 'package:image/image.dart' as img;

import 'sketch.dart';
import 'page_orientation.dart';
import 'native_package.dart';
import 'video_renderer.dart';
import 'gallery_thumbnail.dart';
import 'motion_export.dart' show renderLayeredClipSnapshot;

enum ArtworkFormat {
  png('PNG', 'png', 'image/png'),
  jpeg('JPEG', 'jpg', 'image/jpeg'),
  webp('WebP', 'webp', 'image/webp');

  const ArtworkFormat(this.label, this.extension, this.mime);
  final String label, extension, mime;
}

typedef ExportRequest = ({
  SketchDiskImage document,
  ArtworkFormat format,
  int divisor,
  bool whitePaper,
  int? quality,
});

class _PngChunks implements Sink<List<int>> {
  final output = BytesBuilder(copy: false)
    ..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> data) {
    final name = ascii.encode(type);
    final length = ByteData(4)..setUint32(0, data.length);
    final checksum = ByteData(4)..setUint32(0, getCrc32(data, getCrc32(name)));
    output
      ..add(length.buffer.asUint8List())
      ..add(name)
      ..add(data)
      ..add(checksum.buffer.asUint8List());
  }

  @override
  void add(List<int> bytes) => chunk('IDAT', bytes);

  @override
  void close() => chunk('IEND', []);
}

Future<Uint8List> encodeCurrentArtwork(
  Sketch doc,
  ArtworkFormat format, {
  required int divisor,
  required bool includePaper,
  int? quality,
}) async {
  final request = (
    document: doc.snapshotForDisk(currentFrameOnly: true),
    format: format,
    divisor: divisor,
    whitePaper: includePaper,
    quality: quality,
  );
  if (doc.videoEdit == null) return compute(encodeArtwork, request);
  final project = doc.videoDirectory;
  if (project == null)
    throw StateError('The media files for this project are unavailable.');
  final w = (doc.width + divisor - 1) ~/ divisor,
      h = (doc.height + divisor - 1) ~/ divisor;
  final layered = doc.videoEdit!.hasPaintLayerPlacement;
  final media = layered
      ? await renderLayeredClipSnapshot(
          doc,
          project,
          doc.videoPositionUs,
          request.document,
          w,
          h,
          includePaper: includePaper,
          sampleStep: divisor,
        )
      : await videoFrameRgba(doc, project, doc.videoPositionUs, w, h);
  return compute(_encodeMediaArtwork, (
    request: request,
    media: media,
    layered: layered,
  ));
}

Uint8List _encodeMediaArtwork(
  ({ExportRequest request, Uint8List? media, bool layered}) input,
) => encodeArtwork(input.request, input.media, input.layered);

/// Compose one tile row at a time. PNG additionally streams scanlines through zlib.
Uint8List encodeArtwork(
  ExportRequest request, [
  Uint8List? media,
  bool alreadyComposed = false,
]) {
  final doc = Sketch()..restoreFromDisk(request.document);
  final step = request.divisor;
  if (![1, 2, 4].contains(step)) throw ArgumentError.value(step, 'divisor');
  final page = PageOrientation(
    (doc.width + step - 1) ~/ step,
    (doc.height + step - 1) ~/ step,
    doc.galleryRotationQuarterTurns,
  );
  final width = page.displayWidth, height = page.displayHeight;
  final paper = request.format == ArtworkFormat.jpeg;
  final png = request.format == ArtworkFormat.png ? _PngChunks() : null;
  final channels = paper ? 3 : 4;
  final bitmap = png == null
      ? img.Image(width: width, height: height, numChannels: channels)
      : null;
  ByteConversionSink? compressor;
  if (png != null) {
    final header = Uint8List(13);
    ByteData.sublistView(header)
      ..setUint32(0, width)
      ..setUint32(4, height);
    header[8] = 8;
    header[9] = paper ? 2 : 6;
    png.chunk('IHDR', header);
    compressor = ZLibEncoder().startChunkedConversion(png);
  }
  const size = Sketch.tileSize;
  int backdrop(int x, int y) => request.whitePaper ? doc.backgroundAt(x, y) : 0;
  // Scan one source tile row (or column for portrait turns) at a time.
  final vertical = page.turns.isOdd;
  var band = -1;
  var tiles = <Uint32List?>[];
  for (var y = 0; y < height; y++) {
    final (firstX, firstY) = page.source(0, y);
    final next = (vertical ? firstX : firstY) * step ~/ size;
    if (media == null && next != band) {
      band = next;
      tiles = List.generate(
        vertical ? doc.rows : doc.columns,
        (i) => doc.compositeTile(
          vertical ? i * doc.columns + band : band * doc.columns + i,
          includeBackground: request.whitePaper,
        ),
      );
    }
    final scanline = png == null ? null : Uint8List(1 + width * channels);
    for (int x = 0; x < width; x++) {
      final (u, v) = page.source(x, y);
      final sx = u * step, sy = v * step;
      final offset = (v * page.width + u) * 4;
      final p = alreadyComposed && media != null
          ? rgbaPixel(media, offset)
          : media == null
          ? (tiles[(vertical ? sy : sx) ~/ size]?[(sy % size) * size +
                    sx % size] ??
                backdrop(sx, sy))
          : compositeMediaPixel(doc, sx, sy, media, offset, backdrop(sx, sy));
      final alpha = p >>> 24;
      int channel(int shift) {
        final c = (p >>> shift) & 255;
        return paper ? (c * alpha + 255 * (255 - alpha) + 127) ~/ 255 : c;
      }

      final r = channel(16), g = channel(8), b = channel(0);
      if (scanline == null) {
        bitmap!.setPixelRgba(x, y, r, g, b, paper ? 255 : alpha);
      } else {
        final i = 1 + x * channels;
        scanline[i] = r;
        scanline[i + 1] = g;
        scanline[i + 2] = b;
        if (!paper) scanline[i + 3] = alpha;
      }
    }
    if (scanline != null) compressor!.add(scanline);
  }
  if (png != null) {
    compressor!.close();
    return png.output.takeBytes();
  }
  return request.format == ArtworkFormat.jpeg
      ? img.encodeJpg(bitmap!, quality: request.quality ?? 93)
      : img.encodeWebP(
          bitmap!,
          lossless: request.quality == null,
          quality: request.quality ?? 100,
        );
}

Future<void> exportArtwork(
  BuildContext context,
  Sketch doc,
  String title,
) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _ExportDialog(doc: doc, title: title),
  );
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.doc, required this.title});
  final Sketch doc;
  final String title;
  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  ArtworkFormat format = ArtworkFormat.png;
  int divisor = 1, quality = 90;
  late String fileName = exportBaseName(widget.title);
  bool white = true, busy = false, losslessWebP = false;
  String? error;

  Future<void> save({bool share = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final destination = share
          ? ExportDestination.share
          : await chooseExportDestination(context, format.mime);
      if (destination == null || !mounted) return;
      final bytes = await encodeCurrentArtwork(
        widget.doc,
        format,
        divisor: divisor,
        includePaper: format == ArtworkFormat.jpeg || white,
        quality: format == ArtworkFormat.webp && losslessWebP ? null : quality,
      );
      if (!mounted) return;
      final saved = await deliverExport(
        context,
        destination,
        '${exportBaseName(fileName)}.${format.extension}',
        bytes,
        format.mime,
      );
      if (saved && mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = 'Could not export this drawing. $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Export artwork'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButton<ArtworkFormat>(
            isExpanded: true,
            value: format,
            items: [
              for (final f in ArtworkFormat.values)
                DropdownMenuItem(value: f, child: Text(f.label)),
            ],
            onChanged: busy ? null : (v) => setState(() => format = v!),
          ),
          if (format == ArtworkFormat.webp)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Lossless WebP'),
              value: losslessWebP,
              onChanged: busy ? null : (v) => setState(() => losslessWebP = v!),
            ),
          if (format == ArtworkFormat.jpeg ||
              (format == ArtworkFormat.webp && !losslessWebP)) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: Text('Quality · $quality%'),
            ),
            FineSlider(
              min: 20,
              max: 100,
              divisions: 80,
              value: quality.toDouble(),
              label: '$quality%',
              onChanged: busy
                  ? null
                  : (v) => setState(() => quality = v.round()),
            ),
          ],
          DropdownButton<int>(
            isExpanded: true,
            value: divisor,
            items: [
              for (final d in [1, 2, 4])
                DropdownMenuItem(
                  value: d,
                  child: Text(
                    '${100 ~/ d}% · ${(widget.doc.pageWidth + d - 1) ~/ d} × ${(widget.doc.pageHeight + d - 1) ~/ d}',
                  ),
                ),
            ],
            onChanged: busy ? null : (v) => setState(() => divisor = v!),
          ),
          if (format != ArtworkFormat.jpeg)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Include canvas background'),
              value: white,
              onChanged: busy ? null : (v) => setState(() => white = v!),
            ),
          TextFormField(
            initialValue: fileName,
            enabled: !busy,
            decoration: InputDecoration(
              labelText: 'Filename',
              suffixText: '.${format.extension}',
            ),
            onChanged: (value) => fileName = value,
          ),
          if (busy) const LinearProgressIndicator(),
          if (error != null) Text(error!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton.icon(
        onPressed: busy ? null : () => save(share: true),
        icon: const TipIcon(Icons.ios_share),
        label: const Text('Share'),
      ),
      FilledButton(onPressed: busy ? null : save, child: const Text('Save')),
    ],
  );
}

Future<void> addEditableDrawing(
  List<ProjectPackageInput> projects,
  Map<int, Uint8List> covers,
  Sketch doc,
  String name,
  Directory? directory,
) async {
  final index = projects.length;
  projects.add((drawing: doc.snapshotForDisk(), name: name));
  if (doc.videoEdit != null && directory != null) {
    // An unsupported preview codec must still allow the editable sources to travel.
    try {
      covers[index] = await renderGalleryCover(doc, directory, 256);
    } catch (error) {
      debugPrint('Could not render media cover for editable project: $error');
    }
  }
}

Future<bool> deliverEditableProjects(
  BuildContext context,
  ExportDestination destination,
  String title,
  List<ProjectPackageInput> projects, {
  List<ProjectPackageStack> stacks = const [],
  Map<int, Uint8List> covers = const {},
}) async {
  final dir = await Directory.systemTemp.createTemp(
    'tipstroke-project-export-',
  );
  try {
    final name = '${exportBaseName(title)}.tipstroke';
    final file = File('${dir.path}/$name');
    await compute(
      (r) => writeNativePackages(
        r.file,
        r.projects,
        stacks: r.stacks,
        covers: r.covers,
      ),
      (file: file, projects: projects, stacks: stacks, covers: covers),
    );
    if (!context.mounted) return false;
    return await deliverExportFile(
      context,
      destination,
      file,
      name,
      'application/octet-stream',
    );
  } finally {
    await dir.delete(recursive: true);
  }
}

const editableNotice = 'Editable files may include original photos, hidden layers, earlier drafts and replay history. Cropping or blurring may leave the original intact. For viewing only, share a checked PNG instead.';

Future<bool> confirmEditableExport(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save an editable project?'),
        content: const SingleChildScrollView(child: Text(editableNotice)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continue')),
        ],
      ),
    ) ?? false;

Future<bool> exportEditableProject(
  BuildContext context,
  Sketch doc,
  String title,
) async {
  try {
    final projects = <ProjectPackageInput>[], covers = <int, Uint8List>{};
    await addEditableDrawing(projects, covers, doc, title, doc.videoDirectory);
    if (!context.mounted) return false;
    return await deliverEditableProjects(
      context,
      ExportDestination.files,
      title,
      projects,
      covers: covers,
    );
  } catch (error) {
    if (context.mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Project export failed: $error')));
    return false;
  }
}
