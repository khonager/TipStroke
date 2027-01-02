import 'display_rotation.dart' show DrawingRoute;
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show PointerScrollEvent, GestureBinding, DragStartBehavior;
import 'package:flutter/material.dart';

import 'prototype_route.dart';
import 'editor_chrome.dart' show canvasDesk;
import 'gallery_manifest.dart';
import 'gallery_thumbnail.dart';
import 'gallery_store.dart';
import 'new_drawing_dialog.dart';
import 'prototype_links.dart';
import 'prototype_project.dart';
import 'tip_icon.dart';

// The active predicate lets a queued thumbnail skip off-screen pages.
// Link editing and playback request the full preview without a predicate.
typedef BoardImage = Future<ui.Image> Function(String id, {bool Function()? active});

typedef _Editor = Widget Function(GalleryProject project);

void _error(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        error is FormatException ? error.message : 'Could not open or save the prototype. Check available storage and try again.',
      ),
    ),
  );
}

/// The Prototypes group uses the existing board directories. A board never
/// enters the gallery's drawing-only operations (export, stacks or the vault).
class PrototypeShelf extends StatefulWidget {
  const PrototypeShelf({
    super.key,
    required this.root,
    required this.editor,
    this.initial,
  });
  final Directory root;
  final _Editor editor;
  final PrototypeProject? initial;
  @override
  State<PrototypeShelf> createState() => _ShelfState();
}

class _ShelfState extends State<PrototypeShelf> {
  List<PrototypeSummary>? _items;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.initial case final project?) {
        _open(project: project);
      } else {
        _load();
      }
    });
  }

  Future<void> _load() async {
    try {
      final items = await PrototypeProject.catalog(widget.root);
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) _error(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open({PrototypeProject? project, Directory? saved}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (saved != null) project = await PrototypeProject.open(saved);
      if (project == null) {
        final size = await showNewDrawingDialog(
          context,
          widget.root.parent,
          prototypeOnly: true,
        );
        if (size == null || !mounted) return;
        project = await PrototypeProject.create(
          widget.root,
          size.name,
          width: size.width,
          height: size.height,
        );
      }
      if (!mounted) return;
      final selected = project;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => PrototypeBoard(
            project: selected,
            editor: widget.editor,
            preferencesRoot: widget.root.parent,
          ),
        ),
      );
    } catch (e) {
      if (mounted) _error(context, e);
    } finally {
      if (mounted) await _load();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Prototypes'),
      actions: [
        IconButton.filled(
          tooltip: 'New prototype',
          onPressed: _busy ? null : _open,
          icon: const TipIcon(Icons.add),
        ),
        const SizedBox(width: 12),
      ],
    ),
    body: SafeArea(
      child: switch (_items) {
        null => Center(
          child: _busy
              ? const CircularProgressIndicator()
              : TextButton(
                  onPressed: _load,
                  child: const Text('Reload prototypes'),
                ),
        ),
        [] => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const TipIcon(Icons.account_tree_outlined, size: 38),
                const SizedBox(height: 12),
                const Text(
                  'Sketch screens, link their buttons and try the flow.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _open,
                  child: const Text('New prototype'),
                ),
              ],
            ),
          ),
        ),
        final items => ListView.builder(
          itemCount: items.length,
          itemBuilder: (_, i) {
            final item = items[i];
            return ListTile(
              leading: const TipIcon(Icons.account_tree_outlined),
              title: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${item.pageCount}  ·  ${item.width} × ${item.height}',
              ),
              trailing: const TipIcon(Icons.chevron_right),
              onTap: _busy ? null : () => _open(saved: item.directory),
            );
          },
        ),
      },
    ),
  );
}

class PrototypeBoard extends StatefulWidget {
  const PrototypeBoard({
    super.key,
    required this.project,
    required this.editor,
    required this.preferencesRoot,
  }) : selected = null,
       order = null,
       reorder = null,
       palette = null,
       loadWorld = null;
  const PrototypeBoard.shared({
    super.key,
    required this.project,
    required String current,
    required this.order,
    required this.reorder,
    this.palette,
    this.loadWorld,
  }) : selected = current,
       editor = null,
       preferencesRoot = null;
  final String? selected, palette;
  final List<String>? order;
  final Future<void> Function(int, int)? reorder;
  final BoardImage? loadWorld;
  final PrototypeProject project;
  final _Editor? editor;
  final Directory? preferencesRoot;
  @override
  State<PrototypeBoard> createState() => _BoardState();
}

enum _Action { rename, start, copy, earlier, later, delete, title }

class _BoardState extends State<PrototypeBoard> {
  PrototypeProject get _book => widget.project;
  @override
  void initState() {
    super.initState();
    if (widget.selected != null) {
      _layout.addAll(_book.resolvedOrigins);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        recordGalleryOpen(_book.directory);
      }
    });
  }

  final _layout = <String, Offset>{};
  late String _id = widget.selected ?? _book.start;
  PrototypePage get _page => _book.page(_id);
  int get _index => _book.pages.indexOf(_page);
  bool _saving = false;
  // Layout choices belong to this view. Turning a card doesn't move its
  // saved anchor or affect the layouts displayed by neighboring pages.
  final _alternates = <String>{};
  bool get _alternate => _alternates.contains(_id);
  // A device turn never creates another drawing. In its absence the card
  // shows a quarter turn of the original page, including its link regions.
  final _turned = <String>{};
  Orientation? _window;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = MediaQuery.orientationOf(context);
    final previous = _window;
    _window = next;
    if (widget.selected == null && previous != null &&
        previous != next &&
        !_saving &&
        _moving == null &&
        _book.width != _book.height &&
        ModalRoute.isCurrentOf(context) == true) {
      _showLayout(
        _id,
        (next == Orientation.landscape) != (_book.width > _book.height),
      );
    }
  }

  String _orientation(bool alt) => _book.width == _book.height
      ? (alt ? 'Alternate' : 'Original')
      : ((_book.width > _book.height) != alt ? 'Landscape' : 'Portrait');

  Future<void> _switchLayout() async {
    if (_saving) return;
    final id = _id;
    if (_book.hasAlternate(id)) {
      setState(() => _showLayout(id, !_alternate));
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add ${_orientation(true).toLowerCase()} layout?'),
        content: Text(
          'Create a blank ${_book.height} × ${_book.width} canvas for “${_page.title}” with its own artwork and links. The existing layout stays available.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Add layout'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await _save(() async {
      await _book.addAlternate(id);
      _showLayout(id, true);
    });
  }

  void _showLayout(String id, bool alternate) {
    _turned.remove(id);
    if (alternate && !_book.hasAlternate(id)) {
      _turned.add(id);
      _alternates.remove(id);
    } else if (alternate) {
      _alternates.add(id);
    } else {
      _alternates.remove(id);
    }
    if (_viewport.isEmpty) return;
    final card = _rect(_book.page(id));
    final area = Offset.zero & _viewport;
    if (card.intersect(area) != card) _fit(selected: true);
  }

  // Logical board coordinates. Pan and zoom never affect the saved artwork.
  Offset _origin = Offset.zero, _anchor = Offset.zero;
  double _scale = 1, _startScale = 1;
  Size _viewport = Size.zero;
  static const _longSide = 200.0;
  static const _titleHeight = 36.0;

  Size _paper(bool alternate) {
    final original = Size(_book.width.toDouble(), _book.height.toDouble());
    final layout = alternate ? original.flipped : original;
    return layout * (_longSide / layout.longestSide);
  }

  Size _cardSize(bool alternate) {
    final paper = _paper(alternate);
    // Leave space for a readable title even on very tall phone screens.
    return Size(math.max(140, paper.width), paper.height + _titleHeight);
  }

  Size _card(String id) =>
      _cardSize(_alternates.contains(id) || _turned.contains(id));

  // Positions on disk are the top left of the original layout. Rotate around
  // the same center so panning, drawing transitions and drags stay aligned.
  Offset get _center => _cardSize(false).center(Offset.zero);

  Rect _logicalRect(PrototypePage page) {
    final size = _card(page.id);
    return (_pos(page) + _center - size.center(Offset.zero)) & size;
  }

  Offset? _moving;
  String? _zoomTarget;
  bool _abortPan = false;
  bool _pinch = false;

  String? _at(Offset point) {
    for (final page in _book.pages.reversed) {
      if (_rect(page).contains(point)) return page.id;
    }
    return null;
  }

  bool _zoomIn(String? target) {
    if (target == null || _saving) return false;
    final card = _card(target);
    final threshold = math.max(
      1.32,
      math.min(_viewport.width / card.width, _viewport.height / card.height) *
          .88,
    );
    if (_scale < threshold) return false;
    _id = target;
    _draw(fromZoom: true);
    return true;
  }

  final _revision = <String, int>{};
  Offset _pos(PrototypePage page) =>
      page.id == _id && _moving != null ? _moving! : _layout[page.id] ?? page.position;
  Rect _rect(PrototypePage page) {
    final logical = _logicalRect(page);
    return (_origin + logical.topLeft * _scale) & (logical.size * _scale);
  }

  void _fit({bool selected = false}) {
    Rect bounds = _logicalRect(_page);
    if (!selected) {
      for (final page in _book.pages) {
        bounds = bounds.expandToInclude(_logicalRect(page));
      }
    }
    _scale = math
        .min(
          (_viewport.width - 36) / bounds.width,
          (_viewport.height - 36) / bounds.height,
        )
        .clamp(.000001, selected && widget.selected != null ? 3.0 : 1.2);
    _origin = _viewport.center(Offset.zero) - bounds.center * _scale;
  }

  void _zoom(Offset anchor, Offset focal, double scale) {
    setState(() {
      _scale = scale.clamp(.000001, math.max(4.0, _viewport.longestSide / 100));
      _origin = focal - anchor * _scale;
    });
  }

  Future<void> _save(Future<void> Function() operation) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await operation();
    } catch (e) {
      if (mounted) _error(context, e);
    } finally {
      if (mounted)
        setState(() {
          _moving = null;
          _saving = false;
        });
    }
  }

  Future<void> _draw({bool fromZoom = false}) async {
    if (_saving) return;
    if (widget.selected != null) {
      if (ModalRoute.isCurrentOf(context) != true) return;
      Navigator.pop(context, 'page:$_id');
      return;
    }
    final page = _page;
    var reopen = false;
    try {
      setState(() => _saving = true);
      final file = await _book.drawing(page.id, alternate: _alternate);
      if (!mounted) return;
      final drawing = GalleryProject(
        file.directory,
        page.title,
        file.modified,
        mode: _book.mode,
        preferencesRoot: widget.preferencesRoot!,
        artworkRevision: file.artworkRevision,
        aspectRatio: file.aspectRatio,
      );
      final center = _rect(page).center;
      final route = PrototypeDrawingRoute(
        landscape: _book.width == _book.height
            ? null
            : (_book.width > _book.height) != _alternate,
        hasOtherLayout: _book.hasAlternate(page.id),
        startRotated: _turned.contains(page.id),
        anchor: Alignment(
          (2 * center.dx / _viewport.width - 1).clamp(-1, 1),
          (2 * center.dy / _viewport.height - 1).clamp(-1, 1),
        ),
        builder: (_) => widget.editor!(drawing),
      );
      await Navigator.of(context).push<void>(route);
      if (!mounted) return;
      setState(() {
        _revision[page.id] = (_revision[page.id] ?? 0) + 1;
        if (fromZoom) {
          final card = _card(page.id);
          _scale = math.min(
            1,
            math.min(
                  _viewport.width / card.width,
                  _viewport.height / card.height,
                ) *
                .6,
          );
          _origin =
              _viewport.center(Offset.zero) -
              (page.position + _center) * _scale;
        }
      });
      await route.completed;
      await _book.noteArtworkEdit(file);
      if (mounted && _id == page.id && route.reopenFor != null) {
        final alternate =
            (route.reopenFor == Orientation.landscape) !=
            (_book.width > _book.height);
        _showLayout(page.id, alternate);
        reopen = route.hasOtherLayout;
      }
    } catch (e) {
      if (mounted) _error(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    // Wait for disposal and the index checkpoint before opening a second
    // canvas. Do not retain an async call chain across repeated rotations.
    if (reopen && mounted && ModalRoute.isCurrentOf(context) == true) _draw();
  }

  Future<void> _links({bool play = false}) async {
    if (_saving || _moving != null) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => PrototypeLinks(
          worldImage: widget.loadWorld,
          project: _book,
          pageId: play ? _book.start : _id,
          play: play,
          alternate: _alternate || (play && _turned.contains(_id)),
          turnedEditor: !play && _turned.contains(_id),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _add({bool copy = false}) => _save(() async {
    // Reserve either orientation around every anchor, including duplicates
    // reopened later in their original layout.
    const step = _longSide + 76;
    const row = _longSide + _titleHeight + 58;
    const slot = Size(_longSide, _longSide + _titleHeight);
    final wrap = !copy && _book.pages.length % 4 == 0;
    var at = wrap
        ? _book.pages.first.position +
              Offset(0, row * (_book.pages.length ~/ 4))
        : _page.position + Offset(step, 0);
    while (_book.pages.any((p) => (at & slot).overlaps(p.position & slot))) {
      at += Offset(step, 0);
    }
    final page = copy
        ? await _book.duplicate(_id, at)
        : await _book.add('Page ${_book.pages.length + 1}', at);
    if (copy && _alternate) _alternates.add(page.id);
    _id = page.id;
    _fit();
    if (_scale < .46) _fit(selected: true);
  });

  Future<void> _pages() async {
    final id = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => ListView.builder(
        shrinkWrap: true,
        itemCount: _book.pages.length,
        itemBuilder: (_, i) {
          final page = _book.pages[i];
          return ListTile(
            selected: page.id == _id,
            leading: Text('${i + 1}'),
            title: Text(
              page.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: page.id == _book.start
                ? const TipIcon(
                    Icons.flag_outlined,
                    semanticLabel: 'Start page',
                  )
                : null,
            onTap: () => Navigator.pop(ctx, page.id),
          );
        },
      ),
    );
    if (id != null && mounted)
      setState(() {
        _id = id;
        _fit(selected: true);
      });
  }

  Future<void> _action(_Action action) async {
    switch (action) {
      case _Action.title:
      case _Action.rename:
        final project = action == _Action.title;
        var name = project ? _book.title : _page.title;
        final next = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(project ? 'Rename prototype' : 'Rename page'),
            content: TextFormField(
              initialValue: name,
              autofocus: true,
              maxLength: 120,
              onChanged: (s) => name = s.trim(),
              onFieldSubmitted: (s) {
                if (s.trim().isNotEmpty) Navigator.pop(ctx, s.trim());
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (name.isNotEmpty) Navigator.pop(ctx, name);
                },
                child: const Text('Save'),
              ),
            ],
          ),
        );
        if (next != null && mounted)
          await _save(
            () => project ? _book.renameProject(next) : _book.rename(_id, next),
          );
      case _Action.start:
        await _save(() => _book.setStart(_id));
      case _Action.copy:
        await _add(copy: true);
      case _Action.earlier:
      case _Action.later:
        await _save(
          () =>
              _book.reorder(_id, _index + (action == _Action.earlier ? -1 : 1)),
        );
      case _Action.delete:
        final answer = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Delete page?'),
            content: Text(
              'Remove “${_page.title}” and its incoming and outgoing links? This cannot be undone.' +
                  (_book.mode == null ? '' : ' This removes the page from all modes, including its animation and alternate layout.') +
                  (_book.start == _id
                      ? ' The first remaining page will be the start.'
                      : ''),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (answer == true && mounted)
          await _save(() async {
            final removed = _id;
            _id = _book.pages.firstWhere((p) => p.id != removed).id;
            try {
              await _book.remove(removed);
              _alternates.remove(removed);
              _turned.remove(removed);
              _revision.remove(removed);
              _id = _book.start;
              _fit();
            } catch (_) {
              if (_book.pages.any((p) => p.id == removed)) _id = removed;
              rethrow;
            }
          });
    }
  }

  Widget _menu([PrototypePage? target]) {
    final page = target ?? _page;
    final index = _book.pages.indexOf(page);
    final allowOrder = _book.mode != ProjectMode.comic;
    return PopupMenuButton<_Action>(
    enabled: !_saving,
    tooltip: target == null ? 'Page options' : 'Options for ${page.title}',
    onSelected: (action) async {
      if (_saving || !mounted) return;
      _id = page.id;
      await _action(action);
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: _Action.rename, child: Text('Rename page')),
      if (target == null && page.id != _book.start)
        const PopupMenuItem(
          value: _Action.start,
          child: Text('Set as start page'),
        ),
      const PopupMenuItem(value: _Action.copy, child: Text('Duplicate page')),
      if (allowOrder && index > 0)
        const PopupMenuItem(
          value: _Action.earlier,
          child: Text('Move earlier'),
        ),
      if (allowOrder && index + 1 < _book.pages.length)
        const PopupMenuItem(value: _Action.later, child: Text('Move later')),
      if (_book.pages.length > 1)
        const PopupMenuItem(value: _Action.delete, child: Text('Delete page')),
      if (target == null) ...[
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: _Action.title,
          child: Text('Rename prototype'),
        ),
      ],
    ],
  );
  }

  Widget _tile(PrototypePage p, Rect rect, Color accent) {
    final chosen = p.id == _id;
    final rev = _revision[p.id] ?? 0;
    final alternate = _alternates.contains(p.id);
    final links = _book.linksFor(p.id, alternate: alternate);
    return Positioned.fromRect(
      key: ValueKey('prototype-page:${p.id}'),
      rect: rect,
      child: GestureDetector(
        key: widget.selected == null ? null : ValueKey('view-item:${p.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => chosen
            ? _draw()
            : setState(() {
                _id = p.id;
              }),
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.fromSize(
            size: _card(p.id),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: _titleHeight,
                  child: Row(
                    children: [
                      if (widget.order case final order?)
                        Text('${order.indexOf(p.id)+1}  ',style:TextStyle(color:accent,fontWeight:FontWeight.bold)),
                      if (_book.start == p.id)
                        TipIcon(Icons.flag, size: 16, color: accent)
                      else
                        const TipIcon(Icons.drag_indicator, size: 16),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          p.title,
                          style: TextStyle(
                            color: chosen ? accent : null,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (_book.hasAlternate(p.id))
                        TipIcon(
                          (_book.width > _book.height) != alternate
                              ? Icons.stay_current_landscape
                              : Icons.stay_current_portrait,
                          size: 15,
                          semanticLabel: _orientation(alternate),
                        ),
                      if (links.isNotEmpty) ...[
                        const TipIcon(Icons.link, size: 14),
                        Text(
                          '${links.length}',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: SizedBox.fromSize(
                      size: _paper(alternate || _turned.contains(p.id)),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: RotatedBox(
                            quarterTurns: _turned.contains(p.id) ? 1 : 0,
                            child: widget.loadWorld != null
                                ? _WorldCard(key: ValueKey(p.id), load: (active) => widget.loadWorld!(p.id,active:active))
                                : PrototypeThumbnail(
                              palette: widget.palette,
                              key: ValueKey((p.id, rev, alternate)),
                              artwork: _book.artwork(
                                p.id,
                                alternate: alternate,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _board(BuildContext context, BoxConstraints box) {
    final viewport = box.biggest;
    if (_viewport != viewport) {
      final old = _viewport;
      _viewport = viewport;
      if (old.isEmpty) {
        _fit();
      } else {
        _origin += viewport.center(Offset.zero) - old.center(Offset.zero);
      }
    }
    final accent = Theme.of(context).colorScheme.primary;
    final area = Offset.zero & viewport;
    final positions = {for (final p in _book.pages) p.id: _rect(p)};
    final visible = _book.pages
        .where((p) => positions[p.id]!.overlaps(area))
        .toList();
    // At overview scale, paint lightweight wireframes instead of starting
    // hundreds of thumbnail decodes. Zooming in or choosing a page reveals it.
    final detail = visible.length <= 36 && _scale >= .065;
    return Listener(
      onPointerCancel: (_) => _abortPan = true,
      onPointerSignal: (event) {
        if (event is PointerScrollEvent)
          GestureBinding.instance.pointerSignalResolver.register(event, (_) {
            if (!mounted || _moving != null) return;
            final focus = event.localPosition;
            final target = _at(focus);
            _zoom(
              (focus - _origin) / _scale,
              focus,
              _scale * math.exp(-event.scrollDelta.dy * .0015),
            );
            if (event.scrollDelta.dy < 0) _zoomIn(target);
          });
      },
      child: GestureDetector(
        key: const ValueKey('prototype-board'),
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onScaleStart: (d) {
          if (_saving) return;
          _abortPan = false;
          _anchor = (d.localFocalPoint - _origin) / _scale;
          _startScale = _scale;
          _pinch = d.pointerCount >= 2;
          _zoomTarget = _at(d.localFocalPoint);
          if (!_pinch && detail && _zoomTarget != null) {
            setState(() {
              _id = _zoomTarget!;
              _moving = _layout[_id] ?? _page.position;
            });
          }
        },
        onScaleUpdate: (d) {
          if (_saving) return;
          if (!_pinch && d.pointerCount >= 2) {
            _pinch = true;
            _moving = null;
            _anchor = (d.localFocalPoint - _origin) / _scale;
            _startScale = _scale;
            _zoomTarget = _at(d.localFocalPoint);
          }
          if (_moving != null) {
            setState(() => _moving = _moving! + d.focalPointDelta / _scale);
          } else {
            _zoom(_anchor, d.localFocalPoint, _startScale * d.scale);
          }
        },
        onScaleEnd: (d) {
          if (_saving) return;
          final at = _moving;
          if (_abortPan) {
            setState(() => _moving = null);
            return;
          }
          if (at != null) {
            final id = _id;
            _save(() async {
              await _book.move(id, at, resolved: _layout);
              _layout.clear();
            });
          } else if (_pinch && _scale > _startScale * 1.04) {
            _zoomIn(_zoomTarget);
          }
        },
        onTapUp: detail
            ? null
            : (d) {
                for (final p in visible.reversed) {
                  if (positions[p.id]!.contains(d.localPosition)) {
                    setState(() {
                      _id = p.id;
                      _fit(selected: true);
                    });
                    break;
                  }
                }
              },
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(
              painter: _Plan(
                _book,
                {
                  for (final e in positions.entries)
                    e.key: Rect.fromCenter(
                      center:
                          e.value.center + Offset(0, _titleHeight * _scale / 2),
                      width:
                          _paper(
                            _alternates.contains(e.key) ||
                                _turned.contains(e.key),
                          ).width *
                          _scale,
                      height: e.value.height - _titleHeight * _scale,
                    ),
                },
                _id,
                accent,
                _origin,
                _scale,
                detail,
                _alternates,
              ),
            ),
            if (detail)
              for (final page in visible)
                _tile(page, positions[page.id]!, accent),
          ],
        ),
      ),
    );
  }

  Widget _switcher() => PopupMenuButton<ProjectMode>(
    tooltip: 'Project mode',
    enabled: !_saving,
    initialValue: _book.mode ?? ProjectMode.prototype,
    onSelected: (mode) => _save(() async {
      if (mode == ProjectMode.comic) await _book.comic();
      await _book.activate(mode);
    }),
    icon: const TipIcon(Icons.dashboard_customize_outlined),
    itemBuilder: (_) => const [
      PopupMenuItem(value: ProjectMode.animation, child: Text('Animation')),
      PopupMenuItem(value: ProjectMode.prototype, child: Text('Prototype')),
      PopupMenuItem(value: ProjectMode.comic, child: Text('Comic')),
    ],
  );

  Future<void> _openShared(PrototypePage? page) => _save(() async {
    final comic = page == null ? await _book.comic() : null;
    final data = await _book.drawing(page?.id ?? comic!.currentId);
    if (!mounted) return;
    final project = GalleryProject(data.directory, page?.title ?? _book.title, data.modified,
      book: comic, mode: _book.mode, preferencesRoot: widget.preferencesRoot!);
    await Navigator.of(context).push<void>(DrawingRoute(builder: (_) => widget.editor!(project)));
    for (final p in _book.pages) {
      _revision[p.id] = (_revision[p.id] ?? 0) + 1;
    }
    await _book.noteArtworkEdit(data);
  });

  Widget _desk(bool comic) => Scaffold(
    appBar: AppBar(
      title: Text('${comic ? "Comic" : "Animation"} · ${_book.title}', overflow: TextOverflow.ellipsis),
      actions: [
        IconButton(tooltip: 'Add shared page', icon: const TipIcon(Icons.add),
          onPressed: _saving ? null : () => _add()),
        _switcher(),
      ],
    ),
    body: SafeArea(child: ListView.builder(
      itemCount: _book.pages.length + (comic ? 1 : 0),
      itemBuilder: (_, i) {
        if (comic && i == 0) {
          return ListTile(
            enabled: !_saving,
            title: const Text('Open comic'),
            subtitle: const Text('Arrange reading order and share colors here. Shared pages below follow storyboard order.'),
            trailing: const TipIcon(Icons.chevron_right),
            onTap: () => _openShared(null),
          );
        }
        final page = _book.pages[comic ? i - 1 : i];
        return ListTile(
          key: ValueKey((page.id, _revision[page.id])),
          enabled: !_saving,
          leading: SizedBox(width: 56, height: 56, child: PrototypeThumbnail(artwork: _book.artwork(page.id))),
          title: Text(page.title),
          subtitle: comic ? null : const Text('Edit this page’s animation'),
          trailing: _menu(page),
          onTap: comic ? null : () => _openShared(page),
        );
      },
    )),
  );

  Widget _shared() {
    final order = widget.order!;
    final i = order.indexOf(_id);
    void exit(String action) {
      if (!_saving &&
          _moving == null &&
          ModalRoute.isCurrentOf(context) == true)
        Navigator.pop(context, action);
    }

    void shift(int delta) {
      if (_saving || _moving != null) return;
      _save(() async {
        await widget.reorder!(i, i + delta);
        order.insert(i + delta, order.removeAt(i));
      });
    }

    return Scaffold(
      backgroundColor: canvasDesk,
      appBar: AppBar(
        titleSpacing: 0,
        title: const Text(
          'Storyboard',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),

        actions: [
          IconButton(
            tooltip: 'Fit pages',
            onPressed: () => setState(_fit),
            icon: const TipIcon(Icons.fit_screen),
          ),
          IconButton(
            tooltip: 'Add screen',
            onPressed: () => exit('add'),
            icon: const TipIcon(Icons.add),
          ),
          IconButton(
            tooltip: 'Play prototype',
            onPressed: () => _links(play: true),
            icon: const TipIcon(Icons.play_arrow_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: AbsorbPointer(
                absorbing: _saving,
                child: LayoutBuilder(builder: _board),
              ),
            ),
            SizedBox(
              height: 2,
              child: _saving ? const LinearProgressIndicator() : null,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Focus screen',
                  onPressed: () => setState(() => _fit(selected: true)),
                  icon: const TipIcon(Icons.center_focus_strong),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Move earlier',
                  onPressed: i > 0 && !_saving ? () => shift(-1) : null,
                  icon: const TipIcon(Icons.arrow_back),
                ),
                Flexible(
                  child: Text(
                    'Order  ${i + 1} / ${order.length}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'Move later',
                  onPressed: i + 1 < order.length && !_saving
                      ? () => shift(1)
                      : null,
                  icon: const TipIcon(Icons.arrow_forward),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    key: const ValueKey('open-screen'),
                    onPressed: () => exit('page:$_id'),
                    icon: const TipIcon(Icons.edit_outlined),
                    label: Text(
                      _page.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _links(),
                  icon: const TipIcon(Icons.link),
                  label: const Text('Edit links'),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Options for ${_page.title}',
                  onSelected: (a) => exit('$a:$_id'),
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'rename',
                      child: Text('Rename screen'),
                    ),
                    if (_id != _book.start)
                      const PopupMenuItem(
                        value: 'start',
                        child: Text('Set as start page'),
                      ),
                    if (widget.loadWorld == null &&
                        _id != PrototypeProject.anchor &&
                        _id != widget.selected)
                      const PopupMenuItem(
                        value: 'remove',
                        child: Text('Remove screen'),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: widget.selected != null ? _shared() : _book.mode == ProjectMode.comic || _book.mode == ProjectMode.animation
        ? _desk(_book.mode == ProjectMode.comic)
        : Scaffold(
      backgroundColor: canvasDesk,
      appBar: AppBar(
        title: Text(_book.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          _switcher(),
          IconButton(
            tooltip: 'Fit pages',
            onPressed: () => setState(_fit),
            icon: const TipIcon(Icons.fit_screen),
          ),
          IconButton.filled(
            tooltip: 'Play prototype',
            onPressed: _saving ? null : () => _links(play: true),
            icon: const TipIcon(Icons.play_arrow_rounded),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: IgnorePointer(
                ignoring: _saving,
                child: LayoutBuilder(builder: _board),
              ),
            ),
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextButton.icon(
                            icon: const TipIcon(Icons.layers_outlined),
                            onPressed: _saving ? null : _pages,
                            label: Text(
                              '${_index + 1} / ${_book.pages.length}   ${_page.title}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('prototype-layout'),
                          tooltip: _book.hasAlternate(_id)
                              ? 'Use ${_orientation(!_alternate).toLowerCase()} layout'
                              : 'Add ${_orientation(true).toLowerCase()} layout',
                          onPressed: _saving ? null : _switchLayout,
                          icon: TipIcon(
                            Icons.screen_rotation_outlined,
                            color: _alternate
                                ? Theme.of(context).colorScheme.primary
                                : null,
                          ),
                        ),
                        _menu(),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _saving ? null : _draw,
                            icon: const TipIcon(Icons.edit_outlined),
                            label: const Text('Draw'),
                          ),
                        ),
                        Expanded(
                          child: TextButton.icon(
                            onPressed: _saving ? null : () => _links(),
                            icon: const TipIcon(Icons.link),
                            label: const Text('Links'),
                          ),
                        ),
                        Expanded(
                          child: TextButton.icon(
                            onPressed: _saving ? null : () => _add(),
                            icon: const TipIcon(Icons.add),
                            label: const Text('Page'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class PrototypeThumbnail extends StatefulWidget {
  const PrototypeThumbnail({super.key, required this.artwork, this.palette});
  final String? palette;
  final File artwork;
  @override
  State<PrototypeThumbnail> createState() => _PageImageState();
}

// Only read a saved thumbnail. The editor creates it during the checkpoint.
// Never fall back to decoding a whole inactive canvas to repair the board.
class _PageImageState extends State<PrototypeThumbnail> {
  ui.Image? _image;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final file = widget.artwork;
      final manifest = await galleryManifest(file);
      if (!mounted) return;
      final bytes = await cachedGalleryCover(file, manifest.revision, widget.palette)
          ?? (widget.palette == 'initial' ? await cachedGalleryCover(file, manifest.revision, null) : null);
      if (!mounted || bytes == null) return;
      final image = await decodeImageFromList(bytes);
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() => _image = image);
    } on Exception {
      // A fresh page has no thumbnail. Opening the page repairs a missing cover.
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RawImage(image: _image, fit: BoxFit.contain);
}

class _Plan extends CustomPainter {
  _Plan(
    this.book,
    this.positions,
    this.active,
    this.accent,
    this.origin,
    this.scale,
    this.detail,
    this.alternates,
  );
  final Set<String> alternates;
  final PrototypeProject book;
  final Map<String, Rect> positions;
  final String active;
  final Color accent;
  final Offset origin;
  final double scale;
  final bool detail;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()..color = Colors.white12;
    var gap = 24 * scale;
    while (gap < 16) {
      gap *= 4;
    }
    for (double x = origin.dx % gap; x < size.width; x += gap) {
      for (double y = origin.dy % gap; y < size.height; y += gap) {
        canvas.drawCircle(Offset(x, y), 1, paint);
      }
    }
    final line = Paint()
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    for (final page in book.pages) {
      final from = positions[page.id]!;
      for (final dest
          in book
              .linksFor(page.id, alternate: alternates.contains(page.id))
              .map((l) => l.target)
              .toSet()) {
        final to = positions[dest]!;
        if (!from.expandToInclude(to).inflate(70).overlaps(Offset.zero & size))
          continue;
        final d = to.center - from.center;
        final horizontal = d.dx.abs() >= d.dy.abs();
        final sign = (horizontal ? d.dx : d.dy) >= 0 ? 1.0 : -1.0;
        final unit = horizontal ? Offset(sign, 0) : Offset(0, sign);
        final normal = Offset(-unit.dy, unit.dx);
        final sourceEdge = (horizontal ? from.width : from.height) / 2;
        final targetEdge = (horizontal ? to.width : to.height) / 2;
        final shift =
            normal *
            (.065 *
                (horizontal
                    ? math.min(from.height, to.height)
                    : math.min(from.width, to.width)));
        final start = from.center + unit * sourceEdge + shift;
        final end = to.center - unit * (targetEdge + 5) + shift;
        final length = math.max(
          22.0,
          (horizontal ? d.dx : d.dy).abs() * .4 -
              (sourceEdge + targetEdge) * .3,
        );
        final color = (page.id == active || dest == active)
            ? accent
            : Colors.white54;
        line.color = color;
        if (dest == page.id) {
          final a = from.centerRight, b = from.topCenter;
          canvas.drawPath(
            Path()
              ..moveTo(a.dx, a.dy)
              ..cubicTo(a.dx + 60, a.dy, a.dx + 60, b.dy - 48, b.dx, b.dy - 10)
              ..lineTo(b.dx, b.dy - 4),
            line,
          );
          canvas.drawPath(
            Path()
              ..moveTo(b.dx - 5, b.dy - 11)
              ..lineTo(b.dx, b.dy - 4)
              ..lineTo(b.dx + 5, b.dy - 11),
            line,
          );
          continue;
        }
        final c1 = start + unit * length, c2 = end - unit * length;
        canvas.drawPath(
          Path()
            ..moveTo(start.dx, start.dy)
            ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy),
          line,
        );
        final a = end - unit * 8 - normal * 4, b = end - unit * 8 + normal * 4;
        canvas.drawPath(
          Path()
            ..moveTo(a.dx, a.dy)
            ..lineTo(end.dx, end.dy)
            ..lineTo(b.dx, b.dy),
          line,
        );
      }
    }
    for (final entry in positions.entries) {
      final r = entry.value;
      if (!r.overlaps(Offset.zero & size)) continue;
      if (!detail) {
        paint.color = entry.key == active ? accent : Colors.white60;
        canvas.drawRRect(
          RRect.fromRectAndRadius(r, const Radius.circular(3)),
          paint,
        );
      } else if (entry.key == active) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(r.inflate(2), Radius.circular(8 * scale + 1)),
          line..color = accent,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Plan old) => true;
}

class _WorldCard extends StatefulWidget {
  const _WorldCard({super.key, required this.load});
  final Future<ui.Image> Function(bool Function()) load;
  @override
  State<_WorldCard> createState() => _WorldCardState();
}

class _WorldCardState extends State<_WorldCard> {
  ui.Image? image;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    widget
        .load(() => mounted)
        .then(
          (value) {
            if (!mounted) {
              value.dispose();
              return;
            }
            setState(() => image = value);
          },
          onError: (Object e) {
            if (mounted) setState(() => failed = true);
          },
        );
  }

  @override
  void dispose() {
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => failed
      ? const Icon(Icons.broken_image_outlined, color: Colors.black54)
      : image == null
      ? const Icon(Icons.hourglass_empty, color: Colors.black38)
      : RawImage(image: image, fit: BoxFit.contain);
}
