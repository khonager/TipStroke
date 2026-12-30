import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart' show PlatformException;
import 'package:file_picker/file_picker.dart';

import 'export_destination.dart';
import 'hybrid_export_preview.dart';
import 'world/world_book.dart';
import 'world/world_export_file.dart';

/// The chosen world rectangle is frozen before the sheet or picker can resize
/// the window. No thumbnail, temporary guide or low-detail display tile is read.
Future<void> exportHybridRegion(
  BuildContext context,
  WorldBook book,
  Rect bounds,
  bool Function() valid, {
  double viewportDensity = 1,
}) async {
  final result = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _RegionDialog(book, bounds, valid, viewportDensity),
  );
  if (context.mounted && result != null) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result)));
  }
}

class _RegionDialog extends StatefulWidget {
  const _RegionDialog(this.book, this.area, this.valid, this.viewportDensity);
  final bool Function() valid;
  final double viewportDensity;
  final WorldBook book;
  final Rect area;
  @override
  State<_RegionDialog> createState() => _RegionState();
}

class _Cancelled implements Exception {}

// Timing samples live only as long as the open drawing. No project writes.
final _samples = Expando<({double density, WorldExportTimings times})>();

class _RegionState extends State<_RegionDialog> {
  WorldExportProgress? _job;
  late final WorldExportTimings _times;
  int _scale = 1;
  bool _repaint = false;
  bool _busy = false, _cancel = false, _rendering = false;
  String? _error;
  int get _w => (widget.area.width * (_scale * widget.viewportDensity)).ceil();
  int get _h => (widget.area.height * (_scale * widget.viewportDensity)).ceil();
  // Keep the original crop key for regular Hybrid. Adaptive costs are
  // proportional to output pixels, not the span of the world rectangle.
  Rect get _timingArea => widget.viewportDensity == 1
      ? widget.area
      : Rect.fromLTWH(
          widget.area.left,
          widget.area.top,
          widget.area.width * widget.viewportDensity,
          widget.area.height * widget.viewportDensity,
        );
  bool get _newMix =>
      !widget.book.adaptive &&
      _scale != 1 &&
      _repaint &&
      widget.book.paintedCells > 0;
  Completer<void>? _waiting;

  @override
  void initState() {
    super.initState();
    final sample = _samples[widget.book];
    if (sample != null && sample.density == widget.viewportDensity) {
      _times = sample.times;
    } else {
      _times = WorldExportTimings();
      _samples[widget.book] = (density: widget.viewportDensity, times: _times);
    }
    if (widget.book.busy) {
      widget.book.settled.then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  void _stop() {
    if (_cancel) return;
    setState(() => _cancel = true);
    _waiting?.complete(); // Wake only this export. Never cancel the stroke.
  }

  void _check() {
    if (_cancel || !mounted) throw _Cancelled();
    if (!widget.valid()) {
      throw StateError(
        'A canvas operation failed. Check the drawing before exporting again.',
      );
    }
  }

  // Keep the finalized PNG alive during recovery. Never write the picker URI
  // twice. Downloads allocates and verifies a separate MediaStore item.
  Future<String?> _recoverAndroidFile(
    File stage,
    String name,
    int length,
    int? reported,
  ) async {
    final copy = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        constraints: const BoxConstraints(maxWidth: 440),
        scrollable: true,
        title: Text(
          reported == null ? 'Could not verify the PNG' : 'File size differs',
        ),
        content: Text(
          reported == null
              ? 'The selected file may be incomplete or unreadable. Save a new copy in Downloads/TipStroke?'
              : 'All $length bytes matched on three reads, but Files reports $reported bytes. You can save a separate copy in Downloads/TipStroke.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(reported == null ? 'Cancel' : 'Close'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Save to Downloads'),
          ),
        ],
      ),
    );
    if (copy != true || !mounted) return null;
    return _download(stage, name, length);
  }

  Future<String> _download(File stage, String name, int length) async {
    final saved = await saveVerifiedDownload(stage, name, 'image/png', length);
    return 'Saved to Downloads/TipStroke/${saved.name}';
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _error = null;
      _busy = true;
      _cancel = false;
    });
    String? receipt;
    File? stage;
    try {
      if (widget.book.busy) {
        final stop = _waiting = Completer<void>();
        await Future.any([widget.book.settled, stop.future]);
        _check();
        setState(() => _waiting = null);
      }
      _check();
      const mime = 'image/png';
      final desktop =
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux;
      final Directory folder;
      final ExportDestination destination;
      if (desktop) {
        final path = await FilePicker.pickDirectory(
          dialogTitle: 'Save visible canvas to folder',
        );
        if (path == null) return;
        folder = Directory.fromUri(path);
        destination = ExportDestination.files;
      } else {
        final choice = await chooseExportDestination(
          context,
          mime,
          offerVerifiedDownload: true,
        );
        if (choice == null) return;
        destination = choice;
        folder = Directory.systemTemp;
      }
      _check();
      final revision = widget.book.revision;
      final progress = WorldExportProgress(_w, _h);
      setState(() {
        _rendering = true;
        _job = progress;
      });
      stage = await widget.book.exportRegion(
        folder,
        widget.area,
        _scale,
        pixelDensity: widget.viewportDensity,
        mode: _newMix
            ? WorldExportMode.recomputeWatercolor
            : WorldExportMode.keepPigment,
        check: _check,
        progress: progress,
      );
      _check();
      _times.record(_timingArea, revision, _scale, _newMix, progress.elapsedMs);
      progress.phase = WorldExportPhase.saving;
      setState(() => _rendering = false);
      final name = 'TipStroke-${DateTime.now().microsecondsSinceEpoch}.png';
      if (desktop) {
        // Stage in the selected directory so the PNG can be published in one
        // rename. The desktop file picker otherwise requires all PNG bytes.
        final target = File.fromUri(folder.uri.resolve(name));
        if (FileSystemEntity.typeSync(target.path, followLinks: false) !=
            FileSystemEntityType.notFound) {
          throw FileSystemException('File already exists', name);
        }
        stage.renameSync(target.path);
        receipt = 'Saved $name';
      } else if (destination == ExportDestination.downloads) {
        receipt = await _download(stage, name, await stage.length());
      } else {
        final length = await stage.length();
        if (!mounted) return;
        int? reported;
        bool failedVerification = false;
        try {
          final delivered = await deliverExportFile(
            context,
            destination,
            stage,
            name,
            mime,
            verifyAndroidBytes: length,
            onSizeConflict: (size) => reported = size,
          );
          if (!delivered) return;
        } on PlatformException catch (e) {
          if (defaultTargetPlatform != TargetPlatform.android ||
              e.code != 'export_file')
            rethrow;
          failedVerification = true;
        }
        if (!mounted) return;
        if (reported != null || failedVerification) {
          receipt = await _recoverAndroidFile(stage, name, length, reported);
          if (receipt == null && failedVerification) return;
        } else if (destination == ExportDestination.files) {
          receipt = 'PNG saved';
        }
      }
      if (mounted) Navigator.pop(context, receipt);
    } on _Cancelled {
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _error = 'Could not save this PNG. $e';
    } finally {
      if (stage != null) {
        try {
          if (await stage.exists()) await stage.delete();
          await stage.parent.delete();
        } on FileSystemException {
          // Never recursively delete the chosen folder or unrelated files.
        }
      }
      if (mounted)
        setState(() {
          _busy = _rendering = false;
          _waiting = null;
          _job = null;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final huge = _w * _h > 64000000;
    return PopScope(
      canPop: !_busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && (_waiting != null || _rendering)) _stop();
      },
      child: AlertDialog(
        title: const Text('Export visible canvas'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$_w × $_h px · PNG'),
            if (_waiting != null) ...[
              const SizedBox(height: 12),
              const Text('Finishing strokes before export…'),
              const Text(
                'Cancel stops the export only. Your drawing will keep processing.',
              ),
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ] else if (_job case final job?) ...[
              const SizedBox(height: 10),
              HybridExportPreview(job, key: ObjectKey(job)),
            ] else ...[
              const Text(
                'Transparent background. Pen and shapes redraw at the selected size.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final scale in [1, 2, 4])
                    ChoiceChip(
                      label: Text('$scale×'),
                      selected: scale == _scale,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() {
                              _scale = scale;
                              _error = null;
                            }),
                    ),
                ],
              ),
              if (widget.book.adaptive)
                const Text(
                  '1× uses screen pixels. Watercolor and stamps keep their saved appearance. Larger exports scale the working pixels without adding detail.',
                )
              else if (_scale > 1 &&
                  (widget.book.paintedCells > 0 || widget.book.busy))
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Recompute watercolor'),
                  subtitle: Text(
                    _newMix
                        ? 'Remixes at export size. Grain, color and edges may change.'
                        : 'Keep the original wash at its saved resolution.',
                  ),
                  value: _repaint,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _repaint = value),
                ),
              const SizedBox(height: 8),
              Text(
                widget.book.busy
                    ? 'Strokes are still processing. Save will wait.'
                    : estimateLabel(
                        _times.estimate(
                          _timingArea,
                          widget.book.revision,
                          _scale,
                          _newMix,
                        ),
                      ),
                key: const ValueKey('hybrid-png-estimate'),
              ),
              if (huge)
                Text(
                  widget.book.adaptive
                      ? 'Large export. Choose a smaller multiplier or allow extra time and disk space.'
                      : 'Large export. Zoom in to capture a smaller area or allow extra time and disk space.',
                ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (_busy) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(
                  semanticsLabel: 'Choosing destination',
                ),
              ],
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: !_busy
                ? () => Navigator.pop(context)
                : (_rendering || _waiting != null) && !_cancel
                ? _stop
                : null,
            child: Text(_cancel ? 'Stopping…' : 'Cancel'),
          ),
          FilledButton(
            key: const ValueKey('hybrid-save-png'),
            onPressed: _busy ? null : _save,
            child: const Text('Save PNG'),
          ),
        ],
      ),
    );
  }
}
