import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import 'export_destination.dart';
import 'sketch.dart';
import 'sketch_store.dart';
import 'tip_icon.dart';

const iconSide = 240;

// Keep the editable sketch separate from the last applied monochrome mask.
// Decode and composite off the input thread. Paper never covers the icon.
Future<Uint8List?> iconMask(String path) async {
  final doc = Sketch();
  if (!await SketchStore(File(path)).open(doc)) return null;
  if (doc.width != iconSide || doc.height != iconSide) {
    throw const FormatException(
      'Resize the canvas back to 240 × 240 to apply it.',
    );
  }
  final image = img.Image(width: iconSide, height: iconSide, numChannels: 4);
  var painted = false;
  for (int y = 0; y < iconSide; y++) {
    for (int x = 0; x < iconSide; x++) {
      final alpha = doc.compositePixel(x, y, includeBackground: false) >>> 24;
      if (alpha != 0) painted = true;
      image.setPixelRgba(x, y, 255, 255, 255, alpha);
    }
  }
  return painted ? img.encodePng(image) : null;
}

typedef IconDraftFile = ({int number, String id, String label, String path});
typedef IconExport = ({String name, String mime, Uint8List bytes});

IconExport iconPng(int number, String id, Uint8List bytes) => (
  name: 'tipstroke-${number.toString().padLeft(3, '0')}-$id.png',
  mime: 'image/png',
  bytes: bytes,
);

Future<IconExport> packageIcons(List<IconDraftFile> files) async {
  if (files.isEmpty) throw const FormatException('Choose a draft to export.');
  final archive = Archive();
  for (final draft in files) {
    final png = await iconMask(draft.path);
    if (png == null)
      throw FormatException(
        'Icon #${draft.number} is blank. Draw it or deselect it.',
      );
    final item = iconPng(draft.number, draft.id, png);
    if (files.length == 1) return item;
    archive.addFile(
      ArchiveFile.bytes(item.name, png)..compression = CompressionType.none,
    );
  }
  return (
    name: 'tipstroke-icons.zip',
    mime: 'application/zip',
    bytes: ZipEncoder().encodeBytes(archive),
  );
}

Future<bool> sendIcons(
  BuildContext context,
  ExportDestination destination,
  IconExport file,
) => deliverExport(context, destination, file.name, file.bytes, file.mime);

Future<void> showDraftExport(
  BuildContext context,
  IconLibrary library,
  List<(String, ReplaceableIcon, String)> legend,
) => showDialog<void>(
  context: context,
  builder: (_) => _DraftExport(library, legend),
);

class _DraftExport extends StatefulWidget {
  const _DraftExport(this.library, this.legend);
  final IconLibrary library;
  final List<(String, ReplaceableIcon, String)> legend;
  @override
  State<_DraftExport> createState() => _DraftExportState();
}

class _DraftExportState extends State<_DraftExport> {
  final drafts = <IconDraftFile>[];
  final selected = <IconDraftFile>{};
  bool busy = true;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final root = Directory('${widget.library.directory.path}/drafts');
      if (await root.exists()) {
        final folders = await root
            .list(followLinks: false)
            .where((f) => f is Directory)
            .map((f) => f.path)
            .toSet();
        for (final (index, (_, icon, label)) in widget.legend.indexed) {
          final file = widget.library.draft(icon.iconId);
          if (folders.contains(file.parent.path) &&
              (await file.exists() ||
                  await File('${file.path}.previous').exists())) {
            drafts.add((
              number: index + 1,
              id: icon.iconId,
              label: label,
              path: file.path,
            ));
          }
        }
      }
    } on FileSystemException {
      error = 'Could not read the draft folder.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> export(ExportDestination destination) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final file = await compute(packageIcons, selected.toList());
      if (mounted && await sendIcons(context, destination, file) && mounted)
        Navigator.pop(context);
    } on FormatException catch (e) {
      error = e.message;
    } catch (e) {
      error = 'Could not export the selected drafts. Try saving to Files.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
    title: const Text('Export drafts'),
    insetPadding: const EdgeInsets.all(16),
    content: SizedBox(
      width: 420,
      child: ListView(
        shrinkWrap: true,
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (!busy && drafts.isEmpty && error == null)
            const Text('Draw an icon in the legend first.'),
          if (drafts.isNotEmpty) ...[
            const Text(
              'One draft exports as a transparent PNG. Multiple drafts export together as a ZIP file.',
            ),
            for (final draft in drafts)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('#${draft.number}  ${draft.label}'),
                value: selected.contains(draft),
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        if (value == true) {
                          selected.add(draft);
                        } else {
                          selected.remove(draft);
                        }
                      }),
              ),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      for (final (label, destination) in [
        ('Save', ExportDestination.files),
        ('Share', ExportDestination.share),
      ])
        TextButton(
          onPressed: busy || selected.isEmpty
              ? null
              : () => export(destination),
          child: Text(label),
        ),
    ],
  );
}
