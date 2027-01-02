part of 'world_pad.dart';

/// Pixel owns the window gestures. This adapter supplies only world content.
class WorldPreview extends StatefulWidget {
  const WorldPreview({
    super.key,
    required this.pad,
    required this.ink,
    required this.onRemove,
  });
  final WorldPadState pad;
  final Color ink;
  final VoidCallback onRemove;

  @override
  State<WorldPreview> createState() => _WorldPreviewState();
}

class _WorldPreviewState extends State<WorldPreview> {
  late final pad = widget.pad;
  late final book = pad.widget.book;
  late final changes = Listenable.merge([book, pad._scene, pad._ink]);
  final repaint = ValueNotifier(0);
  ui.Image? image;
  Rect? area;
  int published = -1;
  bool tucked = false, opening = false, rendering = false;
  bool get hidden => tucked && !opening;

  @override
  void initState() {
    super.initState();
    changes.addListener(changed);
    changed();
  }

  void changed() {
    if (hidden || !pad.mounted || book.isClosed) return;
    repaint.value++;
    if (!rendering &&
        !pad.pending &&
        !book.busy &&
        published != book.revision) {
      unawaited(refresh());
    }
  }

  Future<void> refresh() async {
    rendering = true;
    final revision = book.revision;
    void check() {
      if (!mounted ||
          hidden ||
          !pad.mounted ||
          book.isClosed ||
          book.busy ||
          pad.pending ||
          revision != book.revision) {
        throw _ViewSuperseded();
      }
    }

    ui.Image? next;
    try {
      final bounds = book.contentBounds;
      if (bounds != null && !bounds.isEmpty) {
        final d = 256 / bounds.longestSide;
        final picture = await book.previewPicture(bounds, d, check);
        try {
          check();
          next = await picture.toImage(
            (bounds.width * d).ceil().clamp(1, 256),
            (bounds.height * d).ceil().clamp(1, 256),
          );
        } finally {
          picture.dispose();
        }
      }
      check();
      image?.dispose();
      image = next;
      next = null;
      area = bounds;
      published = revision;
      repaint.value++;
    } on _ViewSuperseded {
      // The next idle notification publishes the current revision.
    } catch (error) {
      if (mounted && !book.isClosed && revision == book.revision) {
        debugPrint('Preview unavailable: $error');
      }
    } finally {
      next?.dispose();
      rendering = false;
      if (mounted && !book.isClosed && revision != book.revision) changed();
    }
  }

  bool get current => published == book.revision && !rendering && !pad.pending;

  @override
  void dispose() {
    changes.removeListener(changed);
    image?.dispose();
    repaint.dispose();
    super.dispose();
  }

  void paint(Canvas canvas, Size size) {
    if (!pad.mounted || book.isClosed || size.isEmpty || pad._size.isEmpty)
      return;
    final view = pad.visibleArea;
    final live = pad.pending || published != book.revision;
    final base = book.contentBounds;
    final frame = base == null
        ? view
        : live
        ? base.expandToInclude(view)
        : base;
    final scale =
        .92 * math.min(size.width / frame.width, size.height / frame.height);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    canvas.translate(-frame.center.dx, -frame.center.dy);
    if (image case final saved?) {
      final src = Rect.fromLTWH(
        0,
        0,
        saved.width.toDouble(),
        saved.height.toDouble(),
      );
      canvas.drawImageRect(
        saved,
        src,
        area!,
        Paint()..filterQuality = FilterQuality.low,
      );
    }
    if (live) {
      // Replace the viewport, never add semi-transparent paint a second time.
      canvas.clipRect(view, doAntiAlias: false);
      canvas.drawColor(const Color(0xffffffff), BlendMode.srcOver);
      canvas.translate(view.left, view.top);
      canvas.scale(1 / pad.zoom);
      for (final paths in [false, true]) {
        final alpha = (paths ? book.layers.paths : book.layers.pigment).alpha;
        if (alpha == 0) continue;
        if (alpha < 1)
          canvas.saveLayer(
            Offset.zero & pad._size,
            Paint()..color = Color.fromRGBO(255, 255, 255, alpha),
          );
        pad._drawEdges(canvas, pad._size, paths);
        pad._drawPlane(canvas, pad._size, paths ? pad._lines : pad._pigment);
        pad._contacts(canvas, pad._size, wet: !paths, report: false);
        if (alpha < 1) canvas.restore();
      }
    }
    canvas.restore();
  }

  @override
  Widget build(BuildContext context) => PreviewWindow(
    aspectRatio: 1,
    ink: widget.ink,
    paper: const Color(0xffffffff),
    onRemove: widget.onRemove,
    onTucked: (value) {
      tucked = value;
      opening = false;
      changed();
    },
    onOpening: (value) {
      opening = value;
      changed();
    },
    artwork: RepaintBoundary(
      key: const ValueKey('world-preview-content'),
      child: ColoredBox(
        color: const Color(0xffffffff),
        child: CustomPaint(painter: _Painter(repaint, paint, book)),
      ),
    ),
  );
}
