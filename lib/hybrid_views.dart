part of 'hybrid_editor.dart';

/// The gallery keeps its original project ID and first world. Mount just
/// the active page in the existing editor, including its own camera and undo.
class HybridPageHost extends StatefulWidget {
  const HybridPageHost({
    super.key,
    required this.directory,
    required this.title,
    required this.adaptive,
    required this.brushDirectory,
    required this.onReady,
  });
  final Directory directory, brushDirectory;
  final String title;
  final bool adaptive;
  final VoidCallback onReady;
  @override
  State<HybridPageHost> createState() => _HybridPageHostState();
}

class _HybridPageHostState extends State<HybridPageHost> {
  PrototypeProject? board;
  bool loading = false, failed = false;
  @override
  void initState() {
    super.initState();
    if (WorldPages.index(widget.directory).existsSync()) {
      loading = true;
      _openPages();
    }
  }

  Future<void> _openPages() async {
    try {
      final b = await WorldPages.read(widget.directory, widget.adaptive);
      if (b == null) throw const FormatException('Missing index.');
      await _checkWorld(b.worldDirectory(b.selectedWorld), widget.adaptive);
      board = b;
    } catch (_) {
      failed = true;
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    if (loading || failed)
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Center(
          child: failed
              ? const Text(
                  'Cannot open this page index or its artwork. No new canvas was created.',
                )
              : const CircularProgressIndicator(),
        ),
      );
    final b = board;
    final id = b?.selectedWorld ?? PrototypeProject.anchor;
    return HybridEditor(
      key: ValueKey(id),
      directory: b?.worldDirectory(id) ?? widget.directory,
      adaptive: widget.adaptive,
      brushDirectory: widget.brushDirectory,
      onReady: widget.onReady,
      title: widget.title,
      views: b,
      onViews: (value) {
        if (mounted) setState(() => board = value);
      },
    );
  }
}

Future<void> _checkWorld(Directory dir, bool adaptive) async {
  final store = Directory(
    '${dir.path}/${adaptive ? 'tip-world-adaptive-1' : 'tip-world-lab-1'}',
  );
  if (await FileSystemEntity.type(dir.path, followLinks: false) !=
          FileSystemEntityType.directory ||
      await FileSystemEntity.type(store.path, followLinks: false) !=
          FileSystemEntityType.directory ||
      !(await File('${store.path}/head-0.json').exists() ||
          await File('${store.path}/head-1.json').exists()))
    throw const FormatException('Missing Hybrid checkpoint.');
}

extension _HybridViews on _HybridEditorState {
  Widget _pageStrip(PrototypeProject b) {
    final i = b.pages.indexWhere((p) => p.id == b.selectedWorld);
    final vertical = b.direction == PageLayout.down,
        rtl = b.direction == PageLayout.left;
    final prev = IconButton(
      tooltip: 'Previous page',
      onPressed: i == 0 ? null : () => _views('page:${b.pages[i - 1].id}'),
      icon: Icon(
        vertical
            ? Icons.keyboard_arrow_up
            : rtl
            ? Icons.chevron_right
            : Icons.chevron_left,
      ),
    );
    final next = IconButton(
      tooltip: 'Next page',
      onPressed: i + 1 == b.pages.length
          ? null
          : () => _views('page:${b.pages[i + 1].id}'),
      icon: Icon(
        vertical
            ? Icons.keyboard_arrow_down
            : rtl
            ? Icons.chevron_left
            : Icons.chevron_right,
      ),
    );
    return ChromeIsland(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          rtl ? next : prev,
          TextButton(
            onPressed: () => _views(),
            child: Text(
              '${switch (b.mode) {
                ProjectMode.animation => 'Animation',
                ProjectMode.comic => 'Comic',
                ProjectMode.prototype => 'Prototype',
                null => 'Pages',
              }} · ${i + 1}/${b.pages.length}',
            ),
          ),
          rtl ? prev : next,
        ],
      ),
    );
  }

  Future<String?> _viewChoices(PrototypeProject? b) =>
      showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (ctx) {
          Widget item(String label, String value, {bool selected = false}) =>
              ListTile(
                title: Text(label),
                selected: selected,
                onTap: () => Navigator.pop(ctx, value),
              );
          return FractionallySizedBox(
            heightFactor: .84,
            child: ListView(
              children: [
                ListTile(
                  title: const Text('Canvas view'),
                  subtitle: Text(
                    b == null
                        ? 'The current window sets the shared playback frame. Your full artwork stays editable. Older versions show only page one.'
                        : 'Shared Hybrid pages · Playback uses the original view frame. PNG exports the visible canvas only.',
                  ),
                ),
                for (final entry in const [
                  ('Drawing / Pages', 'drawing'),
                  ('Comic', 'comic'),
                  ('Prototype', 'prototype'),
                  ('Animation', 'animation'),
                ])
                  item(
                    entry.$1,
                    entry.$2,
                    selected: (b?.mode?.name ?? 'drawing') == entry.$2,
                  ),
                if (b?.mode == ProjectMode.prototype) ...[
                  item('Edit links', 'links'),
                  item('Play prototype', 'play'),
                ],
                if (b?.mode == ProjectMode.comic) item('Read comic', 'play'),
                if (b?.mode == ProjectMode.animation) ...[
                  item('Preview animation', 'play'),
                  item(
                    'Frame duration · ${b!.duration(b.selectedWorld)} ms',
                    'duration',
                  ),
                ],
                const Divider(),
                item('Add page', 'add'),
                if (b != null)
                  for (final (index, p) in b.pages.indexed)
                    ListTile(
                      title: Text(p.title),
                      selected: p.id == b.selectedWorld,
                      onTap: () => Navigator.pop(ctx, 'page:${p.id}'),
                      trailing: PopupMenuButton<String>(
                        tooltip: 'Options for ${p.title}',
                        onSelected: (value) =>
                            Navigator.pop(ctx, '$value:${p.id}'),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'rename',
                            child: Text('Rename page'),
                          ),
                          if (index > 0)
                            const PopupMenuItem(
                              value: 'earlier',
                              child: Text('Move earlier'),
                            ),
                          if (index + 1 < b.pages.length)
                            const PopupMenuItem(
                              value: 'later',
                              child: Text('Move later'),
                            ),
                          if (b.mode == ProjectMode.prototype &&
                              p.id != b.start)
                            const PopupMenuItem(
                              value: 'start',
                              child: Text('Set as start page'),
                            ),
                        ],
                      ),
                    ),
                const Divider(),
                const ListTile(title: Text('Page direction')),
                for (final d in PageLayout.values)
                  item(
                    d.label,
                    'dir:${d.name}',
                    selected: d == (b?.direction ?? PageLayout.right),
                  ),
              ],
            ),
          );
        },
      );

  void _views([String? choice]) => _run((book, pad) async {
    final command = choice ?? await _viewChoices(widget.views);
    if (!mounted || command == null) return;
    final area = pad.visibleArea;
    final b =
        widget.views ??
        await WorldPages.startAt(
          widget.directory,
          widget.adaptive,
          widget.title,
          area.size * pad.zoom,
          area.center,
          pad.zoom,
        );
    if (!mounted) return;
    widget.onViews!(b);
    final parts = command.split(':'), id = parts.last;
    final current = b.selectedWorld;
    switch (parts.first) {
      case 'page':
      case 'add':
        if (id == current) return;
        await Future.wait([_rememberView(), _colors.flush(), _cover()]);
        if (!mounted) return;
        if (command == 'add') {
          await b.addWorld((dir) async {
            final fresh = await WorldBook.open(dir, adaptive: widget.adaptive);
            await fresh.close();
            await File('${dir.path}/view.json').writeAsString(
              await _file('view.json').readAsString(),
              flush: true,
            );
          });
        } else {
          await _checkWorld(b.worldDirectory(id), widget.adaptive);
          await b.selectWorld(id);
        }
        await book.close();
      case 'earlier':
      case 'later':
        await b.reorder(
          id,
          b.pages.indexWhere((p) => p.id == id) +
              (parts.first == 'later' ? 1 : -1),
        );
      case 'start':
        await b.setStart(id);
      case 'dir':
        await b.setDirection(PageLayout.values.byName(id));
      case 'rename':
      case 'duration':
        final timing = command == 'duration';
        var value = timing ? b.duration(current).toString() : b.page(id).title;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(timing ? 'Frame duration in ms' : 'Rename page'),
            content: TextFormField(
              initialValue: value,
              maxLength: timing ? 5 : 120,
              keyboardType: timing ? TextInputType.number : TextInputType.text,
              onChanged: (v) => value = v.trim(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save'),
              ),
            ],
          ),
        );
        if (ok == true) {
          if (timing) {
            final ms = int.tryParse(value);
            if (ms == null || ms < 1 || ms > 60000)
              throw const FormatException('Enter 1 to 60000 ms.');
            await b.setDuration(current, ms);
          } else {
            await b.renameWorld(id, value);
          }
        }
      case 'links':
      case 'play':
        await _previewPages(b, book, command == 'play');
      default:
        await b.activate(
          command == 'drawing' ? null : ProjectMode.values.byName(command),
        );
    }
    if (mounted) widget.onViews!(b);
  });

  Future<void> _previewPages(
    PrototypeProject b,
    WorldBook current,
    bool play,
  ) async {
    Future<void> pending = Future.value();
    Future<ui.Image> load(String id) {
      final result = pending.then((_) async {
        final dir = b.worldDirectory(id);
        await _checkWorld(dir, widget.adaptive);
        final source = id == b.selectedWorld
            ? current
            : await WorldBook.open(
                dir,
                adaptive: widget.adaptive,
                tileCapacity: 4,
              );
        try {
          final rect = b.frame;
          final scale =
              math.min(1024.0, math.max(b.width, b.height).toDouble()) /
              rect.longestSide;
          final picture = await source.view(rect, scale);
          try {
            return await picture.toImage(
              (rect.width * scale).round().clamp(1, 1024),
              (rect.height * scale).round().clamp(1, 1024),
            );
          } finally {
            picture.dispose();
          }
        } finally {
          if (!identical(source, current)) await source.close();
        }
      });
      pending = result.then<void>((_) {}, onError: (Object _) {});
      return result;
    }

    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => b.mode == ProjectMode.prototype
            ? PrototypeLinks(
                project: b,
                pageId: play ? b.start : b.selectedWorld,
                play: play,
                worldImage: load,
              )
            : _WorldReader(b, load),
      ),
    );
    await pending;
  }
}

/// One displayed frame and one outstanding read. Hold the frame if rendering
/// takes longer than its exposure. Never skip an authored page to catch up.
class _WorldReader extends StatefulWidget {
  const _WorldReader(this.board, this.load);
  final PrototypeProject board;
  final Future<ui.Image> Function(String) load;
  @override
  State<_WorldReader> createState() => _WorldReaderState();
}

class _WorldReaderState extends State<_WorldReader> {
  PrototypeProject get b => widget.board;
  bool get animation => b.mode == ProjectMode.animation;
  int at = 0;
  bool busy = false, failed = false;
  ui.Image? image;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    _read(0);
  }

  @override
  void dispose() {
    timer?.cancel();
    queued?.dispose();
    image?.dispose();
    super.dispose();
  }

  Future<void> _read(int index) async {
    if (busy || index < 0 || index >= b.pages.length) return;
    final exposure = animation && index > 0
        ? b.duration(b.pages[index - 1].id)
        : 0;
    final elapsed = Stopwatch()..start();
    setState(() => busy = true);
    try {
      final next = await widget.load(b.pages[index].id);
      if (!mounted) {
        next.dispose();
        return;
      }
      final remaining = exposure - elapsed.elapsedMilliseconds;
      if (remaining > 0) {
        queued = next;
        timer = Timer(Duration(milliseconds: remaining), () {
          queued = null;
          _present(index, next);
        });
        return;
      }
      _present(index, next);
    } catch (_) {
      if (mounted)
        setState(() {
          busy = false;
          failed = true;
        });
    }
  }

  ui.Image? queued;
  void _present(int index, ui.Image next) {
    image?.dispose();
    setState(() {
      image = next;
      at = index;
      busy = false;
    });
    if (animation) {
      if (index + 1 < b.pages.length) {
        _read(index + 1);
      } else {
        timer = Timer(Duration(milliseconds: b.duration(b.pages[at].id)), () {
          if (mounted) setState(() => timer = null);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vertical = b.direction == PageLayout.down,
        rtl = b.direction == PageLayout.left;
    final prev = IconButton(
      tooltip: 'Previous page',
      onPressed: !busy && at > 0 ? () => _read(at - 1) : null,
      icon: Icon(
        vertical
            ? Icons.arrow_upward
            : rtl
            ? Icons.arrow_forward
            : Icons.arrow_back,
      ),
    );
    final next = IconButton(
      tooltip: 'Next page',
      onPressed: !busy && at + 1 < b.pages.length ? () => _read(at + 1) : null,
      icon: Icon(
        vertical
            ? Icons.arrow_downward
            : rtl
            ? Icons.arrow_back
            : Icons.arrow_forward,
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${animation ? 'Animation preview' : 'Comic'} · ${at + 1}/${b.pages.length}',
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: failed
                    ? const Text('Could not open this page.')
                    : image == null
                    ? const CircularProgressIndicator()
                    : AspectRatio(
                        aspectRatio: b.width / b.height,
                        child: ColoredBox(
                          color: Colors.white,
                          child: RawImage(image: image, fit: BoxFit.contain),
                        ),
                      ),
              ),
            ),
            if (!failed)
              if (animation)
                TextButton(
                  onPressed: busy || timer != null ? null : () => _read(0),
                  child: Text(busy || timer != null ? 'Playing…' : 'Replay'),
                )
              else
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    rtl ? next : prev,
                    Flexible(
                      child: Text(
                        b.pages[at].title,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    rtl ? prev : next,
                  ],
                ),
          ],
        ),
      ),
    );
  }
}
