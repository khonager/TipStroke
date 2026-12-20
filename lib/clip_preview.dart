part of 'motion_export.dart';

// Video placement frames belong to the caller. Drain the active read before
// encoding the same mutable clip, or returning control to the caller.
class _ClipPreviewController {
  Future<void> pending = Future.value();
  bool stopped = false;

  Future<void> stop() {
    stopped = true;
    return pending;
  }
}

class _ClipPreview extends StatefulWidget {
  const _ClipPreview({
    super.key,
    required this.source,
    required this.controller,
    required this.scale,
    required this.gif,
    required this.repeat,
    required this.duration,
  });

  final ClipSource source;
  final _ClipPreviewController controller;
  final double scale;
  final bool gif, repeat;
  final int duration;

  @override
  State<_ClipPreview> createState() => _ClipPreviewState();
}

class _ClipPreviewState extends State<_ClipPreview> {
  ui.Image? image;
  Timer? timer;
  int index = 0;
  bool playing = false, failed = false;

  @override
  void initState() {
    super.initState();
    load(0);
  }

  @override
  void dispose() {
    timer?.cancel();
    image?.dispose();
    super.dispose();
  }

  bool get active => mounted && !widget.controller.stopped;

  void load(int next) {
    final queue = widget.controller;
    queue.pending = queue.pending.then((_) async {
      if (!active) return;
      final source = widget.source;
      final (w, h) = _clipSize(
        source,
        0,
        math.min(widget.scale, 480 / math.max(source.width, source.height)),
      );
      try {
        final bytes = await _renderSourceFrame(source, next, w, h);
        if (!active) return;
        final ui.Image frame;
        if (widget.gif) {
          final data = await compute(_combineGif, (
            directory: null,
            preview: [(w: w, h: h, rgba: bytes)],
            ticks: [1],
            fps: source.fps,
            loop: true,
          ));
          final codec = await ui.instantiateImageCodec(data);
          try {
            frame = (await codec.getNextFrame()).image;
          } finally {
            codec.dispose();
          }
        } else {
          final ready = Completer<ui.Image>();
          ui.decodeImageFromPixels(
            bytes,
            w,
            h,
            ui.PixelFormat.rgba8888,
            ready.complete,
          );
          frame = await ready.future;
        }
        if (!active) {
          frame.dispose();
          return;
        }
        image?.dispose();
        setState(() {
          image = frame;
          index = next;
          failed = false;
        });
      } catch (_) {
        if (active)
          setState(() {
            failed = true;
            playing = false;
          });
      }
    });
  }

  void play() {
    timer?.cancel();
    setState(() => playing = !playing);
    if (!playing) return;
    final source = widget.source;
    final duration = widget.duration;
    var current = index == source.count - 1 ? 0 : index;
    final uniform = duration == source.count;
    var target = uniform ? current : 0;
    if (!uniform) {
      for (var i = 0; i < current; i++) {
        target += source.ticks(i);
      }
    }
    var end = target + source.ticks(current);
    if (current != index) load(current);
    // Keep at most one render in flight. Skip late samples rather than
    // accumulating a backlog when decoding a complex project.
    final pending = widget.controller.pending;
    bool ready = false;
    pending.then((_) => ready = true);
    final clock = Stopwatch()..start();
    timer = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      if (!active || !playing) {
        timer.cancel();
        return;
      }
      if (!ready) return;
      final now = target + clock.elapsedMicroseconds * source.fps ~/ 1000000;
      if (now < end) return;
      if (now >= duration && !widget.repeat) {
        timer.cancel();
        setState(() => playing = false);
        if (index != source.count - 1) load(source.count - 1);
        return;
      }
      if (uniform) {
        current = now % duration;
        end = now + 1;
      } else {
        end += (now - end) ~/ duration * duration;
      }
      while (now >= end) {
        current = (current + 1) % source.count;
        end += source.ticks(current);
      }
      if (current != index) {
        ready = false;
        load(current);
        widget.controller.pending.then((_) => ready = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ColoredBox(
          color: const Color(0xff17181d),
          child: SizedBox(
            width: double.infinity,
            height: MediaQuery.sizeOf(context).width >= 700 ? 288 : 160,
            child: Center(
              child: failed
                  ? TextButton(
                      onPressed: () => load(index),
                      child: const Text('Retry preview'),
                    )
                  : image == null
                  ? const Text(
                      'Preparing preview…',
                      style: TextStyle(color: Colors.white70),
                    )
                  : RawImage(
                      image: image,
                      fit: BoxFit.contain,
                      width: double.infinity,
                      height: double.infinity,
                      filterQuality: FilterQuality.none,
                    ),
            ),
          ),
        ),
      ),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
            tooltip: playing ? 'Pause preview' : 'Play preview',
            onPressed: failed || image == null ? null : play,
            icon: TipIcon(playing ? Icons.pause : Icons.play_arrow),
          ),
          IconButton(
            tooltip: 'Restart preview',
            onPressed: image == null
                ? null
                : () {
                    timer?.cancel();
                    setState(() => playing = false);
                    load(0);
                  },
            icon: const TipIcon(Icons.replay),
          ),
          Text('${index + 1} / ${widget.source.count}'),
        ],
      ),
    ],
  );
}
