import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'editor_chrome.dart' show canvasAccent;
import 'layer_preview_options.dart';
import 'layer_thumbnail.dart' show LayerPreviewBackdrop;
import 'sprite_sheet.dart';

/// Decode only for this modal. Avoid adding every change in padding or cell
/// width to Flutter's global image cache, especially for private drawings.
class SpriteSheetPreview extends StatefulWidget {
  const SpriteSheetPreview({
    super.key,
    required this.png,
    required this.width,
    required this.height,
    required this.grid,
    this.maxHeight = 220,
  });

  final Uint8List png;
  final int width, height;
  final SpriteGrid? grid;
  final double maxHeight;

  @override
  State<SpriteSheetPreview> createState() => _SpriteSheetPreviewState();
}

class _SpriteSheetPreviewState extends State<SpriteSheetPreview> {
  ui.Image? _image;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void didUpdateWidget(SpriteSheetPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.png != oldWidget.png) {
      _image?.dispose();
      _image = null;
      _failed = false;
      _decode();
    }
  }

  Future<void> _decode() async {
    final bytes = widget.png;
    ui.Codec? codec;
    try {
      final scale = math.min(1.0, 1024 / math.max(widget.width, widget.height));
      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: math.max(1, (widget.width * scale).round()),
        targetHeight: math.max(1, (widget.height * scale).round()),
      );
      final ready = (await codec.getNextFrame()).image;
      if (!mounted || widget.png != bytes) {
        ready.dispose();
        return;
      }
      setState(() => _image = ready);
    } catch (_) {
      if (mounted && widget.png == bytes) setState(() => _failed = true);
    } finally {
      codec?.dispose();
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final grid = widget.grid;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = math.min(
          constraints.maxWidth / widget.width,
          widget.maxHeight / widget.height,
        );
        return Center(
          child: _failed
              ? const Text('Could not display the sheet preview.')
              : SizedBox(
                  width: widget.width * scale,
                  height: widget.height * scale,
                  child: RepaintBoundary(
                    child: LayerPreviewBackdrop(
                      background: LayerPreviewBackground.checkerboard,
                      canvasColor: Colors.transparent,
                      child: CustomPaint(
                        foregroundPainter: grid == null
                            ? null
                            : _SheetGuides(grid),
                        child: RawImage(
                          image: _image,
                          filterQuality: FilterQuality.none,
                          fit: BoxFit.fill,
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class _SheetGuides extends CustomPainter {
  const _SheetGuides(this.grid);
  final SpriteGrid grid;
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / grid.width;
    final dx = scale * (grid.cellWidth + grid.padding);
    final dy = scale * (grid.cellHeight + grid.padding);
    final paint = Paint()
      ..color = canvasAccent.withValues(alpha: .83)
      ..strokeWidth = 1;
    // A grid line through each gutter. Suppress dense subpixel moiré.
    final halfGap = scale * grid.padding * .5;
    if (dx >= 4) {
      for (var i = 1; i < grid.columns; i++) {
        final x = i * dx - halfGap;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      }
    }
    if (dy >= 4) {
      for (var i = 1; i < grid.rows; i++) {
        final y = i * dy - halfGap;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      }
    }
    final used = grid.count % grid.columns;
    if (used != 0) {
      paint.color = const Color(0x99000000);
      canvas.drawRect(
        Rect.fromLTRB(
          used * dx - halfGap,
          (grid.rows - 1) * dy,
          size.width,
          size.height,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SheetGuides old) => old.grid != grid;
}
