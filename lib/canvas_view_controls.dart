import 'dart:io';

import 'package:flutter/material.dart';

import 'editor_chrome.dart';
import 'gallery_manifest.dart';
import 'gallery_store.dart' show ProjectMode;
import 'gallery_thumbnail.dart';
import 'page_book.dart';
import 'page_browser.dart';
import 'prototype_project.dart';

Future<String?> chooseCanvasMode(
  BuildContext context,
  ProjectMode? mode,
  String note,
) => showModalBottomSheet<String>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (ctx) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      children: [
        ListTile(title: const Text('Canvas view'), subtitle: Text(note)),
        for (final (id, name, icon) in const [
          ('drawing', 'Drawing', Icons.layers_outlined),
          ('comic', 'Comic', Icons.menu_book_outlined),
          ('prototype', 'Prototype', Icons.account_tree_outlined),
          ('animation', 'Animation', Icons.movie_outlined),
        ])
          ListTile(
            leading: Icon(icon),
            title: Text(name),
            selected: id == (mode?.name ?? 'drawing'),
            onTap: () => Navigator.pop(ctx, id),
          ),
      ],
    ),
  ),
);

/// The mode chooser never edits content. Commands here target a stable page ID.
class CanvasViewControls extends StatelessWidget {
  const CanvasViewControls({
    super.key,
    required this.board,
    required this.id,
    required this.command,
    this.book,
    this.desk,
  });
  final PrototypeProject board;
  final String id;
  final PageBook? book;
  final GlobalKey<PageDeskState>? desk;
  final ValueChanged<String> command;
  ProjectMode get mode => board.mode!;
  bool get world => book == null;
  bool get links => mode == ProjectMode.prototype;
  bool get comic => mode == ProjectMode.comic;
  String get noun => links
      ? 'screen'
      : comic
      ? 'page'
      : 'frame';
  String get title => links
      ? 'Storyboard'
      : comic
      ? 'Pages'
      : 'Frames';
  int get index => book?.selected ?? board.pages.indexWhere((p) => p.id == id);
  PageLayout get layout => book?.layout ?? board.direction;

  Future<void> manage(BuildContext context) async {
    final snapshot = mode;
    final items = board.pages;
    final byId = {for (final p in items) p.id: p};
    final ordered = book == null
        ? items
        : [for (int i = 0; i < book!.count; i++) byId[await book!.idAt(i)]!];
    if (!context.mounted || snapshot != board.mode) return;
    final result = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) {
        void choose(String value) => Navigator.pop(ctx, value);
        return SafeArea(
          child: FractionallySizedBox(
            heightFactor: .8,
            child: Column(
              children: [
                ListTile(
                  title: Text(title),
                  trailing: IconButton(
                    tooltip: 'Add $noun',
                    icon: const Icon(Icons.add),
                    onPressed: () => choose('add'),
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      if (comic) ...[
                        if (world)
                          ListTile(
                            title: const Text('Read comic'),
                            onTap: () => choose('play'),
                          ),
                        if (!world)
                          ListTile(
                            title: const Text('Arrange pages'),
                            onTap: () => choose('arrange'),
                          ),
                        const ListTile(title: Text('Page direction')),
                        for (final d in PageLayout.values)
                          ListTile(
                            title: Text(d.label),
                            selected: d == layout,
                            onTap: () => choose('dir:${d.name}'),
                          ),
                      ],
                      if (links) ...[
                        ListTile(
                          title: const Text('Edit links'),
                          subtitle: Text(byId[id]!.title),
                          onTap: () => choose('links'),
                        ),
                        ListTile(
                          title: const Text('Play prototype'),
                          onTap: () => choose('play'),
                        ),
                      ],
                      if (mode == ProjectMode.animation && world) ...[
                        ListTile(
                          title: const Text('Preview animation'),
                          onTap: () => choose('play'),
                        ),
                        ListTile(
                          title: Text(
                            'Frame duration · ${board.duration(id)} ms',
                          ),
                          onTap: () => choose('duration'),
                        ),
                      ],
                      for (final (i, p) in ordered.indexed)
                        ListTile(
                          key: ValueKey('view-item:${p.id}'),
                          leading: SizedBox(
                            width: 42,
                            height: 52,
                            child: _Mini(board, p.id, world, i),
                          ),
                          title: Text(p.title),
                          selected: id == p.id,
                          subtitle: Text(
                            links
                                ? [
                                    if (p.id == board.start) 'Start',
                                    if (p.links.isEmpty) 'No links',
                                    for (final target
                                        in p.links.map((v) => v.target).toSet())
                                      '→ ${byId[target]?.title ?? "?"}',
                                  ].join('  ')
                                : mode == ProjectMode.animation && world
                                ? '${board.duration(p.id)} ms'
                                : 'Position ${i + 1} of ${ordered.length}',
                          ),
                          onTap: () => choose('page:${p.id}'),
                          trailing: PopupMenuButton<String>(
                            tooltip: 'Options for ${p.title}',
                            onSelected: (a) => choose('$a:${p.id}'),
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'rename',
                                child: Text('Rename $noun'),
                              ),
                              if (i > 0)
                                const PopupMenuItem(
                                  value: 'earlier',
                                  child: Text('Move earlier'),
                                ),
                              if (i + 1 < ordered.length)
                                const PopupMenuItem(
                                  value: 'later',
                                  child: Text('Move later'),
                                ),
                              if (links && p.id != board.start)
                                const PopupMenuItem(
                                  value: 'start',
                                  child: Text('Set as start page'),
                                ),
                              if (!world &&
                                  p.id != PrototypeProject.anchor &&
                                  p.id != id)
                                PopupMenuItem(
                                  value: 'remove',
                                  child: Text('Remove $noun'),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (context.mounted && result != null && snapshot == board.mode)
      command(result);
  }

  @override
  Widget build(BuildContext context) {
    final i = index;
    Widget button(String label, IconData icon, String action) => IconButton(
      tooltip: label,
      onPressed: () => command(action),
      icon: Icon(icon, size: 21),
    );
    if (comic && !world) {
      return PageControls(
        book: book!,
        desk: desk!,
        turn: (j) => command('index:$j'),
        manage: () => manage(context),
        add: () => command('add'),
        sharedComic: true,
      );
    }
    if (world && !links) {
      return ChromeIsland(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SizedBox(
            height: 58,
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('manage-view'),
                  tooltip: title,
                  icon: Icon(
                    comic ? Icons.menu_book_outlined : Icons.movie_outlined,
                  ),
                  onPressed: () => manage(context),
                ),
                Expanded(
                  child: _Rail(
                    key: ValueKey((mode, id, layout, i)),
                    controls: this,
                  ),
                ),
                button(
                  comic ? 'Read comic' : 'Preview animation',
                  Icons.play_arrow,
                  'play',
                ),
                button('Add $noun', Icons.add, 'add'),
              ],
            ),
          ),
        ),
      );
    }
    return ChromeIsland(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: TextButton(
              key: const ValueKey('manage-view'),
              onPressed: () => manage(context),
              child: Text(
                '$title · ${i + 1}/${board.pages.length}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),

          if (links) button('Edit links', Icons.link, 'links'),
          if (links || world && !comic)
            button(
              links ? 'Play prototype' : 'Preview animation',
              Icons.play_arrow,
              'play',
            ),
          button('Add $noun', Icons.add, 'add'),
        ],
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini(this.b, this.id, this.world, this.i);
  final PrototypeProject b;
  final String id;
  final bool world;
  final int i;
  @override
  Widget build(BuildContext context) {
    final fallback = Center(child: Text('${i + 1}'));
    if (world)
      return Image.file(
        File('${b.worldDirectory(id).path}/cover.png'),
        cacheWidth: 96,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => fallback,
      );
    final file = b.artwork(id);
    return FutureBuilder(
      future: galleryManifest(file)
          .then((m) => cachedGalleryCover(file, m.revision, null)),
      builder: (_, s) => s.data == null
          ? fallback
          : Image.memory(
              s.data!,
              cacheWidth: 96,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => fallback,
            ),
    );
  }
}

class _Rail extends StatefulWidget {
  const _Rail({super.key, required this.controls});
  final CanvasViewControls controls;
  @override
  State<_Rail> createState() => _RailState();
}

class _RailState extends State<_Rail> {
  late final scroll = ScrollController(
    initialScrollOffset: widget.controls.index * 68.0,
    keepScrollOffset: false,
  );
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controls;
    return ListView.builder(
      controller: scroll,
      scrollDirection: Axis.horizontal,
      reverse: c.comic && c.layout == PageLayout.left,
      itemExtent: 68,
      itemCount: c.board.pages.length,
      itemBuilder: (context, i) {
        final p = c.board.pages[i];
        final active = p.id == c.id;
        return Semantics(
          selected: active,
          label: p.title,
          child: InkWell(
            onTap: active ? null : () => c.command('page:${p.id}'),
            child: Container(
              margin: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: active
                      ? Theme.of(context).colorScheme.primary
                      : Colors.white24,
                ),
              ),
              child: Column(
                children: [
                  Expanded(child: _Mini(c.board, p.id, true, i)),
                  Text(
                    c.comic
                        ? '${i + 1}'
                        : '${i + 1} · ${c.board.duration(p.id)}ms',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
