import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'world/world_book.dart';

String _duration(int seconds) {
  if (seconds < 60) return '${seconds}s';
  return '${seconds ~/ 60}m ${seconds % 60}s';
}

String estimateLabel((int, int)? range) {
  if (range == null) return 'Time unknown until a similar export finishes';
  final low = range.$1 ~/ 1000, high = (range.$2 / 1000).ceil();
  if (low == 0) return 'PNG estimate · under ${_duration(high)}';
  return 'PNG estimate · about ${_duration(low)}–${_duration(high)}';
}

/// Only this dialog section updates. Never retain a full render tile or
/// allow asynchronous image uploads to accumulate on a slow device.
class HybridExportPreview extends StatefulWidget {
  const HybridExportPreview(this.job, {super.key});
  final WorldExportProgress job;

  @override
  State<HybridExportPreview> createState() => _HybridExportPreviewState();
}

class _HybridExportPreviewState extends State<HybridExportPreview> {
  late final Timer _timer;
  bool _loading = false;
  int _last = 0;
  (WorldExportPhase, int, int, int)? _shown;
  ui.Image? _image;
  Rect _band = Rect.zero;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 150), (_) {
      if (!mounted) return;
      final job = widget.job;
      if (!_loading && _last != job.completed) unawaited(_publish(job));
      final next = (
        job.phase,
        job.remixed,
        job.completed,
        job.elapsedMs ~/ 1000,
      );
      if (_shown != next) setState(() => _shown = next);
    });
  }

  Future<void> _publish(WorldExportProgress job) async {
    _loading = true;
    _last = job.completed;
    final band = Rect.fromLTRB(
      0,
      job.top / job.height,
      job.right / job.width,
      job.bottom / job.height,
    );
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(
        Uint8List.fromList(job.rgba),
      );
      if (!mounted) return;
      descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: job.previewWidth,
        height: job.previewHeight,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      codec = await descriptor.instantiateCodec();
      final image = (await codec.getNextFrame()).image;
      if (!mounted) {
        image.dispose();
        return;
      }
      _image?.dispose();
      setState(() {
        _image = image;
        _band = band;
      });
    } catch (_) {
      // A display resource failure must not abort the verified file writer.
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
      _loading = false;
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.job;
    final rendering = p.phase == WorldExportPhase.tiles;
    final remaining = p.remainingTileMs();
    final label = switch (p.phase) {
      WorldExportPhase.preparing => 'Preparing canvas…',
      WorldExportPhase.remix =>
        'Rebuilding watercolor · ${p.remixed}/${p.commands} steps',
      WorldExportPhase.tiles => 'Rendering · ${p.completed}/${p.total} tiles',
      WorldExportPhase.encoding => 'Finishing PNG…',
      WorldExportPhase.verifying => 'Verifying PNG…',
      WorldExportPhase.saving => 'Saving to destination…',
    };
    final factor = math.min(238 / p.width, 148 / p.height);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: RepaintBoundary(
              child: CustomPaint(
                key: const ValueKey('hybrid-export-progress-image'),
                size: Size(p.width * factor, p.height * factor),
                painter: _PreviewPainter(_image, _band),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(label),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          semanticsLabel: label,
          value: rendering ? p.completed / p.total : null,
        ),
        const SizedBox(height: 6),
        Text(
          '${_duration(p.elapsedMs ~/ 1000)} elapsed'
          '${remaining == null ? '' : ' · ~${_duration((remaining / 1000).ceil())} left for tiles'}',
        ),
      ],
    );
  }
}

class _PreviewPainter extends CustomPainter {
  const _PreviewPainter(this.image, this.band);
  final ui.Image? image;
  final Rect band;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xffbebec2);
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, paint);
    paint.color = const Color(0xff99999e);
    for (int y = 0; y < size.height; y += 8) {
      for (int x = y % 16 == 0 ? 0 : 8; x < size.width; x += 16) {
        canvas.drawRect(
          Rect.fromLTWH(x.toDouble(), y.toDouble(), 8, 8).intersect(bounds),
          paint,
        );
      }
    }
    final ready = image;
    if (ready != null) {
      canvas.drawImageRect(
        ready,
        Rect.fromLTWH(0, 0, ready.width.toDouble(), ready.height.toDouble()),
        bounds,
        Paint()..filterQuality = FilterQuality.low,
      );
    }
    // Transparent completed tiles reveal the checkerboard. Pending tiles
    // are dim until their matching image is ready.
    paint.color = const Color(0xb2212227);
    final end = size.height * band.bottom;
    canvas.drawRect(Rect.fromLTRB(0, end, size.width, size.height), paint);
    canvas.drawRect(
      Rect.fromLTRB(
        size.width * band.right,
        size.height * band.top,
        size.width,
        end,
      ),
      paint,
    );
  }

  @override
  bool shouldRepaint(_PreviewPainter old) =>
      image != old.image || band != old.band;
}
