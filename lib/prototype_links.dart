import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import 'editor_chrome.dart';
import 'gallery_thumbnail.dart';
import 'prototype_project.dart';
import 'tip_icon.dart';

/// The same oriented artwork bounds are used for editing and playing links.
class PrototypeLinks extends StatefulWidget {
  const PrototypeLinks({
    super.key,
    required this.project,
    required this.pageId,
    this.play = false,
    this.alternate = false,
    this.turnedEditor = false,
    this.worldImage,
  });

  final Future<ui.Image> Function(String id)? worldImage;
  final PrototypeProject project;
  final String pageId;
  final bool play;
  final bool alternate;
  final bool turnedEditor;

  @override
  State<PrototypeLinks> createState() => _PrototypeLinksState();
}

enum _Drag { create, move, resize }

class _PrototypeLinksState extends State<PrototypeLinks> {
  late String _id = widget.pageId;
  late bool _alternate = widget.alternate;
  final _history = <({String id, bool alternate})>[];
  ui.Image? _image;
  bool _loading = false, _failed = false, _busy = false;
  String? _selected;
  Rect? _draft;
  _Drag? _drag;
  Offset _start = Offset.zero;

  PrototypePage get _page => widget.project.page(_id);
  bool get _missingLayout => _alternate && !widget.project.hasAlternate(_id);
  bool get _rotated => widget.play && _missingLayout;
  // A rotated preview still reads the original drawing and its original links.
  ({String id, bool alternate}) get _source =>
      (id: _id, alternate: _alternate && !_rotated);
  List<PrototypeLink> get _links =>
      widget.project.linksFor(_id, alternate: _source.alternate);
  PrototypeLink? get _link =>
      _links.where((link) => link.id == _selected).firstOrNull;

  @override
  void initState() {
    super.initState();
    if (widget.play || !_missingLayout) _load();
  }

  Orientation? _window;
  late bool _turnedEditor = widget.turnedEditor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.project.width == widget.project.height) return;
    // Honour the board's explicit selection at launch. A subsequent turn
    // follows the new window orientation even after manual preview rotation.
    final next = MediaQuery.orientationOf(context);
    final last = _window;
    _window = next;
    if (last == null || next == last) return;
    final alternate =
        (next == Orientation.landscape) !=
        (widget.project.width > widget.project.height);
    if (!widget.play) {
      // Keep the destination of an in-flight edit stable. Rotate the entire
      // editor for a missing variant so resize handles and ink stay together.
      if (_busy || _drag != null || _missingLayout) return;
      _selected = null;
      if (!widget.project.hasAlternate(_id)) {
        _turnedEditor = alternate;
        return;
      }
    }
    // Back should stay on the device's current axis after a physical turn.
    for (var i = 0; i < _history.length; i++) {
      _history[i] = (id: _history[i].id, alternate: alternate);
    }
    if (_alternate != alternate) _show(_id, alternate);
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  // Coalesce rapid Back presses. Keep no page images in the navigation stack
  // or the global image cache, and never run two artwork reads in parallel.
  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    while (mounted) {
      final source = _source;
      try {
        final ui.Image image;
        if (widget.worldImage case final render?) {
          image = await render(source.id);
        } else {
          final file = widget.project.artwork(
            source.id,
            alternate: source.alternate,
          );
          // A missing manifest is an empty new sketch to the regular editor.
          // Here it means an existing screen is unavailable.
          if (!await file.exists() &&
              !await File('${file.path}.previous').exists()) {
            throw const FormatException('Screen artwork is missing.');
          }
          if (!mounted || source != _source) continue;
          final bytes = await galleryArtworkFile(file, 2048);
          if (!mounted || source != _source) continue;
          image = await decodeImageFromList(bytes);
        }
        if (!mounted || source != _source) {
          image.dispose();
          continue;
        }
        setState(() => _image = image);
      } catch (_) {
        if (!mounted || source != _source) continue;
        setState(() => _failed = true);
      }
      break;
    }
    _loading = false;
  }

  void _show(String id, bool alternate) {
    final previous = _source;
    setState(() {
      _id = id;
      _alternate = alternate;
      _failed = false;
      if (_source != previous) {
        _image?.dispose();
        _image = null;
      }
    });
    // A preview-only rotation changes layout without decoding a second image.
    if (_image == null) _load();
  }

  void _back() {
    if (_history.isEmpty) return;
    final previous = _history.removeLast();
    _show(previous.id, previous.alternate);
  }

  void _tap(Offset point) {
    if (!widget.play) {
      setState(() => _selected = _hit(point)?.id);
      return;
    }
    // Inverse of RotatedBox's clockwise quarter turn in normalized space.
    final target = widget.project.targetAt(
      _id,
      _rotated ? Offset(point.dy, 1 - point.dx) : point,
      alternate: _source.alternate,
    );
    if (target == null || target == _id) return;
    if (_history.length == 64) _history.removeAt(0);
    _history.add((id: _id, alternate: _alternate));
    _show(target, _alternate);
  }

  PrototypeLink? _hit(Offset point) =>
      _links.reversed.where((l) => l.rect.contains(point)).firstOrNull;

  void _begin(Offset point, Size size) {
    final link = _link;
    final handle = link?.rect.bottomRight;
    final resize =
        handle != null &&
        (handle.scale(size.width, size.height) - point).distance < 16;
    _start = _unit(point, size);
    final hit = resize ? link : _hit(_start);
    setState(() {
      _selected = hit?.id;
      _drag = resize
          ? _Drag.resize
          : hit == null
          ? _Drag.create
          : _Drag.move;
      _draft = hit?.rect;
    });
  }

  static Offset _unit(Offset point, Size size) => Offset(
    (point.dx / size.width).clamp(0.0, 1.0),
    (point.dy / size.height).clamp(0.0, 1.0),
  );

  void _update(Offset point) {
    final delta = point - _start;
    final old = _link?.rect;
    setState(() {
      _draft = switch (_drag) {
        _Drag.create => Rect.fromPoints(_start, point),
        _Drag.move => old!.shift(
          Offset(
            delta.dx.clamp(-old.left, 1 - old.right),
            delta.dy.clamp(-old.top, 1 - old.bottom),
          ),
        ),
        _Drag.resize => Rect.fromLTRB(
          old!.left,
          old.top,
          (old.right + delta.dx).clamp(old.left, 1.0),
          (old.bottom + delta.dy).clamp(old.top, 1.0),
        ),
        null => null,
      };
    });
  }

  void _reset() => setState(() {
    _draft = null;
    _drag = null;
    _busy = false;
  });

  void _end(Size size) {
    final rect = _draft;
    if (rect == null ||
        rect == _link?.rect ||
        rect.isEmpty ||
        (_drag != _Drag.move &&
            (rect.width * size.width < 6 || rect.height * size.height < 6))) {
      _reset();
      return;
    }
    _edit(rect, choose: _drag == _Drag.create);
  }

  Future<String?> _destination(String? current) {
    final pages = widget.project.pages.where((p) => p.id != _id).toList();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Link to screen'),
        content: SizedBox(
          width: 360,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: pages.length,
            itemBuilder: (context, index) {
              final page = pages[index];
              return ListTile(
                key: ValueKey('prototype-target:${page.id}'),
                title: Text(
                  page.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: page.id == current
                    ? const TipIcon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, page.id),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<void> _edit(
    Rect rect, {
    bool choose = false,
    bool delete = false,
  }) async {
    if (_busy) return;
    final link = _link;
    setState(() => _busy = true);
    try {
      if (delete) {
        await widget.project.removeLink(_id, link!.id, alternate: _alternate);
        _selected = null;
      } else {
        final target = choose ? await _destination(link?.target) : link?.target;
        if (!mounted || target == null) return;
        if (link?.target == target && link?.rect == rect) return;
        await widget.project.putLink(
          _id,
          target,
          rect,
          linkId: link?.id,
          alternate: _alternate,
        );
        _selected = link?.id ?? _links.last.id;
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Could not save the link.'),
          action: SnackBarAction(
            label: 'Retry',
            onPressed: () {
              if (mounted && _selected == link?.id)
                _edit(rect, choose: choose, delete: delete);
            },
          ),
        ),
      );
    } finally {
      if (mounted) _reset();
    }
  }

  Widget _box(Rect rect, Size size, {PrototypeLink? link}) {
    final active = link == null || link.id == _selected;
    final width = rect.width * size.width;
    final height = rect.height * size.height;
    return Positioned(
      left: rect.left * size.width,
      top: rect.top * size.height,
      width: width,
      height: height,
      child: DecoratedBox(
        key: ValueKey('prototype-hotspot:${link?.id ?? 'new'}'),
        decoration: BoxDecoration(
          color: canvasAccent.withValues(alpha: active ? .28 : .12),
          border: Border.all(color: canvasAccent, width: active ? 2 : 1),
        ),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            if (link != null && width > 32 && height > 23)
              Positioned(
                left: 0,
                top: 0,
                child: Container(
                  constraints: BoxConstraints(maxWidth: width),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  color: canvasDesk,
                  child: Text(
                    widget.project.page(link.target).title,
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
              ),
            if (active)
              const Positioned(
                right: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: canvasAccent,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox.square(dimension: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _artwork(ui.Image image) => Center(
    child: AspectRatio(
      aspectRatio: _rotated
          ? image.height / image.width
          : image.width / image.height,
      child: LayoutBuilder(
        // Retire any held gesture when the same pixels turn under a finger.
        key: ValueKey((_id, _alternate, _turnedEditor)),
        builder: (context, constraints) {
          final size = constraints.biggest;
          final alternate = _alternate;
          final edit =
              !widget.play && !_busy && widget.project.pages.length > 1;
          return GestureDetector(
            key: const ValueKey('prototype-artwork'),
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onTapUp: _busy
                ? null
                : (e) {
                    if (_image == image && alternate == _alternate) {
                      _tap(_unit(e.localPosition, size));
                    }
                  },
            onPanStart: edit ? (e) => _begin(e.localPosition, size) : null,
            onPanUpdate: edit
                ? (e) => _update(_unit(e.localPosition, size))
                : null,
            onPanEnd: edit ? (_) => _end(size) : null,
            onPanCancel: edit ? _reset : null,
            child: Listener(
              // A pointer cancel can end an already accepted pan. Drop its
              // draft before the drag recognizer gets the end event.
              onPointerCancel: edit ? (_) => _reset() : null,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: RotatedBox(
                      quarterTurns: _rotated ? 1 : 0,
                      child: ColoredBox(
                        color: widget.worldImage == null ? Colors.transparent : Colors.white,
                        child: RawImage(image: image, fit: BoxFit.contain),
                      ),
                    ),
                  ),
                  if (!widget.play) ...[
                    for (final link in _links)
                      _box(
                        link.id == _selected ? _draft ?? link.rect : link.rect,
                        size,
                        link: link,
                      ),
                    if (_draft != null && _selected == null)
                      _box(_draft!, size),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _tools() {
    if (_missingLayout) return const SizedBox.shrink();
    final link = _link;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: ChromeIsland(
        child: SizedBox(
          height: 56,
          child: link == null
              ? Center(
                  child: Text(
                    widget.project.pages.length < 2
                        ? 'Add another screen to create links.'
                        : 'Drag a rectangle to link a screen.',
                    textAlign: TextAlign.center,
                  ),
                )
              : Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        key: const ValueKey('prototype-change-target'),
                        onPressed: _busy
                            ? null
                            : () => _edit(link.rect, choose: true),
                        icon: const TipIcon(Icons.link),
                        label: Text(
                          'Change link · ${widget.project.page(link.target).title}',
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('prototype-delete-link'),
                      tooltip: 'Delete link',
                      onPressed: _busy
                          ? null
                          : () => _edit(link.rect, delete: true),
                      icon: const TipIcon(Icons.delete_outline),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && _history.isEmpty,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && !_busy) _back();
    },
    child: Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: widget.play
            ? IconButton(
                key: const ValueKey('prototype-play-back'),
                tooltip: 'Previous screen',
                onPressed: _history.isEmpty ? null : _back,
                icon: const TipIcon(Icons.arrow_back),
              )
            : null,
        title: Text(
          widget.play ? _page.title : 'Links · ${_page.title}',
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (widget.play)
            IconButton(
              key: const ValueKey('prototype-play-rotate'),
              tooltip: _alternate
                  ? 'Show original layout'
                  : widget.project.hasAlternate(_id)
                  ? 'Show alternate layout'
                  : 'Rotate preview',
              onPressed: () => _show(_id, !_alternate),
              icon: TipIcon(
                _alternate ? Icons.rotate_left : Icons.rotate_right,
              ),
            ),
          IconButton(
            key: const ValueKey('prototype-close'),
            tooltip: 'Close',
            onPressed: _busy ? null : () => Navigator.pop(context),
            icon: const TipIcon(Icons.close),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_rotated)
              const Text(
                'Rotated preview',
                style: TextStyle(color: canvasAccent),
              ),
            if (!widget.play && _turnedEditor)
              const Text(
                'Rotated view · editing original',
                style: TextStyle(color: canvasAccent),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: !widget.play && _missingLayout
                    ? const Center(
                        child: Text('Create this layout on the board first.'),
                      )
                    : _failed
                    ? Center(
                        child: TextButton.icon(
                          onPressed: () => _show(_id, _alternate),
                          icon: const TipIcon(Icons.refresh),
                          label: const Text('Could not open screen. Retry'),
                        ),
                      )
                    : _image == null
                    ? const Center(child: CircularProgressIndicator())
                    : RotatedBox(
                        // Rotate both the drawing and the complete gesture surface.
                        quarterTurns: !widget.play && _turnedEditor ? 1 : 0,
                        child: _artwork(_image!),
                      ),
              ),
            ),
            if (!widget.play) _tools(),
          ],
        ),
      ),
    ),
  );
}
