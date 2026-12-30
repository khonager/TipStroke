import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;

import 'export_destination.dart';
import 'motion_export.dart' show renderClipSnapshot;
import 'sketch.dart';
import 'sprite_sheet.dart';
import 'sprite_sheet_preview.dart';

/// A sheet has one slot per authored cel, even if two cels look alike.
/// The normal movie/PNG sequence expands holds, repeats and ping-pong instead.
SpriteTiming spriteTimingFor(Sketch doc, String name) {
  if (doc.videoEdit != null) {
    throw const FormatException('Sprite sheets require a drawing timeline.');
  }
  final repeats = <({int first, int last, int passes})>[];
  for (int i = 0; i < doc.frameCount; i++) {
    final section = doc.repeatAt(i);
    if (section != null) {
      repeats.add((
        first: section.first,
        last: section.last,
        passes: section.passes,
      ));
      i = section.last;
    }
  }
  return SpriteTiming(
    name: name,
    fps: doc.fps,
    mode: doc.playbackMode,
    exposures: List.generate(doc.frameCount, doc.frameExposure),
    repeats: repeats,
  );
}

/// Read the visible, unscaled layers of each original frame, including shared
/// layers. Never step the live playhead or copy the entire layer history.
Future<List<Uint8List>?> renderSpriteFrames(
  Sketch doc,
  SpriteGrid grid, {
  required bool Function() active,
  void Function(int)? progress,
}) async {
  grid.validate();
  final page = doc.page;
  final revision = doc.artworkRevision;
  if (doc.videoEdit != null ||
      doc.frameCount != grid.count ||
      grid.frameWidth != page.displayWidth ||
      grid.frameHeight != page.displayHeight) {
    throw const FormatException(
      'The sheet must fit each frame at document size.',
    );
  }
  void checkSource() {
    if (doc.artworkRevision != revision ||
        doc.frameCount != grid.count ||
        doc.galleryRotationQuarterTurns != page.turns) {
      throw const FormatException(
        'The animation changed. Open the sheet again.',
      );
    }
  }

  final frames = <Uint8List>[];
  for (int i = 0; i < grid.count; i++) {
    if (!active()) return null;
    checkSource();
    await doc.prepareFrame(i, active);
    if (!active()) return null;
    checkSource();
    frames.add(
      await renderClipSnapshot(
        doc.snapshotForFramePreview(i),
        page.width,
        page.height,
        includePaper: false,
        turns: page.turns,
      ),
    );
    if (!active()) return null;
    checkSource();
    progress?.call(i + 1);
  }
  return frames;
}

Uint8List _sheetPng((SpriteGrid, List<Uint8List>) input) =>
    encodeSpriteSheet(input.$1, input.$2, null);

Uint8List _sheetBundle((Uint8List, SpriteGrid, SpriteTiming) input) =>
    packSpriteSheet(input.$1, input.$2, input.$3);

Future<void> showSpriteSheetExport(
  BuildContext context,
  Sketch doc,
  String name,
) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _ExportSheet(doc: doc, name: name),
);

class _ExportSheet extends StatefulWidget {
  const _ExportSheet({required this.doc, required this.name});
  final Sketch doc;
  final String name;
  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  late final doc = widget.doc;
  late final page = doc.page;
  late final count = doc.frameCount;
  late int cellWidth = page.displayWidth;
  late int cellHeight = page.displayHeight;
  late int columns = math
      .sqrt(count * cellHeight / cellWidth)
      .round()
      .clamp(1, count);
  int padding = 0;
  late String name = exportBaseName(widget.name);
  bool includeTiming = false, saving = false;
  int loaded = 0, request = 0;
  String? error;
  Timer? debounce;
  SpriteGrid? layout;
  Uint8List? png;
  List<Uint8List>? frames;
  bool encoding = false;

  @override
  void initState() {
    super.initState();
    _change(initial: true);
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  void _change({bool initial = false}) {
    request++;
    debounce?.cancel();
    png = null;
    error = null;
    layout = null;
    try {
      final grid = SpriteGrid(
        cellWidth: cellWidth,
        cellHeight: cellHeight,
        frameWidth: page.displayWidth,
        frameHeight: page.displayHeight,
        columns: columns,
        count: count,
        padding: padding,
      );
      grid.validate();
      layout = grid;
      debounce = Timer(
        initial ? Duration.zero : const Duration(milliseconds: 180),
        _preview,
      );
    } on FormatException catch (e) {
      error = e.message;
    }
  }

  // Only one raster pass and one PNG encoder can be in flight. A change of
  // columns while the first frame is loading never starts another render.
  Future<void> _preview() async {
    if (encoding || !mounted) return;
    final grid = layout;
    if (grid == null) return;
    final token = request;
    encoding = true;
    try {
      frames ??= await renderSpriteFrames(
        doc,
        grid,
        active: () => mounted,
        progress: (n) {
          if (n == count || n == 1 || n % 8 == 0) setState(() => loaded = n);
        },
      );
      if (!mounted || token != request || frames == null) return;
      final bytes = await compute(_sheetPng, (grid, frames!));
      if (mounted && token == request) setState(() => png = bytes);
    } catch (e) {
      if (mounted && token == request) setState(() => error = e.toString());
    } finally {
      encoding = false;
      if (mounted &&
          token != request &&
          layout != null &&
          debounce?.isActive != true) {
        unawaited(_preview());
      }
    }
  }

  Future<void> _save({bool share = false}) async {
    final grid = layout;
    final image = png;
    if (saving || image == null || grid == null) return;
    final title = exportBaseName(name);
    final filename = '$title.${includeTiming ? 'zip' : 'png'}';
    final mime = includeTiming ? 'application/zip' : 'image/png';
    setState(() {
      saving = true;
      error = null;
    });
    Directory? temp;
    try {
      final target = share
          ? ExportDestination.share
          : await chooseExportDestination(
              context,
              mime,
              offerVerifiedDownload: true,
            );
      if (!mounted || target == null) return;
      final bytes = includeTiming
          ? await compute(_sheetBundle, (
              image,
              grid,
              spriteTimingFor(doc, title),
            ))
          : image;
      temp = await Directory.systemTemp.createTemp('tipstroke-sheet-');
      final file = await File('${temp.path}/$filename')
          .writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      int? conflict;
      final bool saved;
      if (target == ExportDestination.downloads) {
        await saveVerifiedDownload(file, filename, mime, bytes.length);
        saved = true;
      } else {
        saved = await deliverExportFile(
          context,
          target,
          file,
          filename,
          mime,
          verifyAndroidBytes: bytes.length,
          onSizeConflict: (reported) => conflict = reported,
        );
      }
      if (!mounted) return;
      if (conflict != null) {
        setState(
          () => error =
              'All ${bytes.length} bytes matched, but Files reports $conflict bytes. Check the file or share a separate copy.',
        );
      } else if (saved) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted)
        setState(() => error = 'Could not save the sprite sheet. $e');
    } finally {
      if (temp != null) {
        try {
          await temp.delete(recursive: true);
        } on FileSystemException {
          /* OS temp cleanup */
        }
      }
      if (mounted) setState(() => saving = false);
    }
  }

  Widget _number(String label, int initial, ValueChanged<int> change) {
    return TextFormField(
      key: ValueKey('sheet-$label'),
      enabled: !saving,
      initialValue: '$initial',
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(5),
      ],
      onChanged: (s) => setState(() {
        change(int.tryParse(s) ?? -1);
        _change();
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final grid = layout;
    final ready = !saving && png != null;
    final fields = [
      _number('Columns', columns, (n) => columns = n),
      _number('Gap (px)', padding, (n) => padding = n),
      _number('Cell width', cellWidth, (n) => cellWidth = n),
      _number('Cell height', cellHeight, (n) => cellHeight = n),
    ];
    return PopScope(
      canPop: !saving,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        title: const Text('Sprite sheet'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (grid != null) ...[
                  if (png != null)
                    SpriteSheetPreview(
                      png: png!,
                      width: grid.width,
                      height: grid.height,
                      grid: grid,
                      maxHeight: 164,
                    )
                  else if (error == null)
                    LinearProgressIndicator(
                      value: loaded == count ? null : loaded / count,
                    ),
                  const SizedBox(height: 8),
                  Text(
                    '${grid.width} × ${grid.height} px  ·  ${grid.columns} × ${grid.rows} grid',
                  ),
                ],
                if (error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                Text(
                  '$count frames at ${page.displayWidth} × ${page.displayHeight} px. Visible layers on transparency, centered without scaling. No audio.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (context, box) {
                    final two =
                        box.maxWidth >=
                        MediaQuery.textScalerOf(context).scale(226);
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final field in fields)
                          SizedBox(
                            width: two ? (box.maxWidth - 12) / 2 : box.maxWidth,
                            child: field,
                          ),
                      ],
                    );
                  },
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Include timing JSON'),
                  subtitle: Text(
                    includeTiming
                        ? 'ZIP with sheet.png and timing.json. Keeps holds, repeats and playback mode.'
                        : 'PNG only. One cell per drawing, without timing.',
                  ),
                  value: includeTiming,
                  onChanged: saving
                      ? null
                      : (v) => setState(() => includeTiming = v!),
                ),
                TextFormField(
                  enabled: !saving,
                  initialValue: name,
                  decoration: InputDecoration(
                    labelText: 'Filename',
                    suffixText: includeTiming ? '.zip' : '.png',
                  ),
                  onChanged: (s) => name = s,
                ),
                if (saving) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: ready ? () => _save(share: true) : null,
            child: const Text('Share'),
          ),
          FilledButton(
            onPressed: ready ? _save : null,
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
