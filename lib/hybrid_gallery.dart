part of 'gallery_page.dart';

// The gallery and the Hybrid group share the same route. Validate the on-disk
// ID again at entry so a stale gallery card cannot resurrect a deleted canvas.
Future<void> _visitHybrid(
  BuildContext context,
  HybridProjects projects,
  String id,
) async {
  final project = await projects.open(id);
  if (!context.mounted) return;
  Future<void>? recorded;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => HybridPageHost(
        directory: project.canvas,
        onReady: () { recorded ??= recordGalleryOpen(project.canvas.parent); },
        brushDirectory: projects.brushDirectory,
        title: project.title,
        adaptive: project.adaptive,
      ),
    ),
  );
  await recorded;
  await FileImage(File('${project.canvas.path}/cover.png')).evict();
}

extension _HybridGroup on _GalleryPageState {
  Future<void> _refreshHybrids() async {
    try {
      _canvases = await _hybrids.list();
    } on FileSystemException catch (e) {
      // Keep all ordinary gallery actions available and retry in the group.
      debugPrint('Hybrid catalog: $e');
    }
  }

  Future<void> _createHybrid(String name) async {
    final created = await _hybrids.create(name, adaptive: true, publish: _publishNew);
    try {
      if (mounted) await _visitHybrid(context, _hybrids, created.id);
    } finally {
      if (mounted) await _refreshHybrids();
    }
  }

  void _newHybrid() => _perform(() async {
    final name = await _name(
      'New Hybrid',
      'Create',
      HybridProjects.nextTitle(_canvases, adaptive: true),
    );
    if (mounted && name != null) await _createHybrid(name);
  });

  void _openHybrid(HybridProject project) => _perform(() async {
    try {
      await _visitHybrid(context, _hybrids, project.id);
    } finally {
      if (mounted) await _refreshHybrids();
    }
  });

  void _openHybrids() => _perform(() async {
    final items = await _hybrids.list();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _HybridShelf(projects: _hybrids, initial: items),
      ),
    );
    if (mounted) await _refreshHybrids();
  });
}

class _HybridCover extends StatelessWidget {
  const _HybridCover(this.item);
  final HybridProject? item;

  @override
  Widget build(BuildContext context) {
    const fallback = Center(
      child: FittedBox(child: TipIcon(Icons.all_inclusive, size: 38)),
    );
    final project = item;
    final state = context.findAncestorStateOfType<_GalleryPageState>();
    final key = project?.coverKey;
    final ratio = state?._ratios[key];
    if (state != null && project != null && key != null && ratio == null &&
        state._checking.add(key)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        state._coverTail = state._coverTail.then((_) async {
          try {
            if (!context.mounted || !state.mounted) return;
            final fit = await WorldBook.inspectCover(project.canvas, project.adaptive, (book) async {
              final bounds = book.contentBounds;
              if (bounds == null || bounds.isEmpty || bounds.width == bounds.height) return null;
              final png = await WorldPadState.renderCover(book);
              if (png == null || !listEquals(png, await project.cover!.readAsBytes())) return null;
              return bounds.width / bounds.height;
            });
            if (!state.mounted) return;
            if (state._ratios.length >= 512) state._ratios.remove(state._ratios.keys.first);
            state._ratios[key] = fit ?? 1;
            if (fit != null) state._coverChanged();
          } catch (_) {
            // Missing, changed or unreadable sources retain the original.
            state._ratios[key] = 1;
          } finally {
            state._checking.remove(key);
          }
        });
      });
    }
    if (project != null && ratio != null && ratio != 1) {
      return FittedBox(
        key: ValueKey('fit-cover-${project.id}'),
        fit: BoxFit.contain,
        child: SizedBox(
          width: 240 * math.min(1.0, ratio),
          height: 240 * math.min(1.0, 1 / ratio),
          child: ClipRect(child: OverflowBox(
            minWidth: 240, maxWidth: 240, minHeight: 240, maxHeight: 240,
            child: Image.file(project.cover!, excludeFromSemantics: true, errorBuilder: (_, _, _) => fallback),
          )),
        ),
      );
    }
    return item?.cover == null
          ? fallback
          : Image.file(
              item!.cover!,
              key: ObjectKey(item),
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => fallback,
            );
  }
}

class _HybridShelf extends StatefulWidget {
  const _HybridShelf({required this.projects, required this.initial});
  final HybridProjects projects;
  final List<HybridProject> initial;
  @override
  State<_HybridShelf> createState() => _HybridShelfState();
}

class _HybridShelfState extends State<_HybridShelf> {
  late List<HybridProject> _items = widget.initial;
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      try {
        await action();
      } finally {
        _items = await widget.projects.list();
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is FormatException ? e.message : 'Could not update Hybrid. Check available storage and try again.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _create() => _run(() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        title: 'New Hybrid',
        action: 'Create',
        value: HybridProjects.nextTitle(_items, adaptive: true),
      ),
    );
    if (!mounted || name == null) return;
    final item = await widget.projects.create(name, adaptive: true);
    if (mounted) await _visitHybrid(context, widget.projects, item.id);
  });

  void _manage(HybridProject item, String action) => _run(() async {
    if (action == 'rename') {
      final name = await showDialog<String>(
        context: context,
        builder: (_) => _NameDialog(
          title: 'Rename Hybrid',
          action: 'Rename',
          value: item.title,
        ),
      );
      if (name != null && name != item.title)
        await widget.projects.rename(item.id, name);
    } else if (action == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Delete Hybrid canvas?'),
          content: Text(
            '“${item.title}” will be permanently deleted. This cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirmed == true) await widget.projects.delete(item.id);
    }
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Hybrid'),
        actions: [
          IconButton.filled(
            key: const ValueKey('gallery-new-hybrid'),
            tooltip: 'New Hybrid',
            icon: const TipIcon(Icons.add),
            onPressed: _busy ? null : _create,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: _items.isEmpty
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const TipIcon(Icons.all_inclusive, size: 38),
                      const SizedBox(height: 12),
                      const Text(
                        'Sketch with scalable lines and watercolor on an open canvas.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Experimental · Saved separately on this device.',
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _busy ? null : _create,
                        child: const Text('New Hybrid'),
                      ),
                    ],
                  ),
                ),
              )
            : ListView.builder(
                itemCount: _items.length,
                itemBuilder: (_, index) {
                  final item = _items[index];
                  return ListTile(
                    key: ValueKey('hybrid-project:${item.id}'),
                    leading: SizedBox(
                      width: 64,
                      height: 48,
                      child: _HybridCover(item),
                    ),
                    title: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: item.adaptive
                        ? const Text('Adaptive · experimental')
                        : null,
                    enabled: !_busy,
                    onTap: () => _run(
                      () => _visitHybrid(context, widget.projects, item.id),
                    ),
                    trailing: PopupMenuButton<String>(
                      key: ValueKey('hybrid-actions:${item.id}'),
                      tooltip: 'Hybrid options',
                      enabled: !_busy,
                      onSelected: (action) => _manage(item, action),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'rename', child: Text('Rename')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
                  );
                },
              ),
      ),
    ),
  );
}
