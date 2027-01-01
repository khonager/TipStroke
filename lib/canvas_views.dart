part of 'main.dart';

Widget galleryEditor(GalleryProject project) {
  if (project.book case final book?)
    return BookEditor(book: book, title: project.name);
  if (project.mode == null &&
      project.preferencesRoot == null &&
      !SampleEdit.isViewing(project.directory)) {
    return CanvasEditor(project: project);
  }
  return DrawingPage(
    sketchFile: project.sketchFile,
    mode: project.mode,
    title: project.name,
    brushDirectory: project.preferencesRoot ?? project.directory.parent.parent,
  );
}

/// An ordinary drawing remains at sketch.bin. The optional page index is
/// local to this gallery record, including when the record moves or is copied.
class CanvasEditor extends StatefulWidget {
  const CanvasEditor({super.key, required this.project});
  final GalleryProject project;
  @override
  State<CanvasEditor> createState() => _CanvasEditorState();
}

class _CanvasEditorState extends State<CanvasEditor> {
  PrototypeProject? board;
  PageBook? pages;
  final history = PageHistory();
  final cameras = <String, _PageCamera>{};
  int generation = 0;
  bool opening = false, failed = false;
  GalleryProject get project => widget.project;
  @override
  void initState() {
    super.initState();
    if (PrototypeProject.views(project.directory).existsSync()) {
      opening = true;
      _restore();
    }
  }

  Future<void> _restore() async {
    try {
      final b = await PrototypeProject.open(
        PrototypeProject.views(project.directory),
        canvas: true,
      );
      pages = await b.comic();
      board = b;
    } catch (_) {
      failed = true;
    }
    if (mounted) setState(() => opening = false);
  }

  Future<void> enable(Sketch doc) async {
    if (board != null) return;
    final b = await PrototypeProject.attach(
      project.directory,
      project.name,
      doc.width,
      doc.height,
    );
    pages = await b.comic();
    board = b;
    history.switched(pages!.currentId, doc);
  }

  void refresh({bool changePage = false}) {
    if (mounted)
      setState(() {
        if (changePage) generation++;
      });
  }

  @override
  Widget build(BuildContext context) {
    if (opening || failed)
      return Scaffold(
        appBar: AppBar(title: Text(project.name)),
        body: Center(
          child: failed
              ? const Text(
                  'Cannot open the page index. Your drawings have been preserved.',
                )
              : const CircularProgressIndicator(),
        ),
      );
    final p = pages;
    return DrawingPage(
      key: ValueKey(generation),
      canvasSession: this,
      sketchFile: p == null ? project.sketchFile : p.artwork(p.currentId),
      title: p == null
          ? project.name
          : '${project.name} · ${board!.page(p.currentId).title}',
      book: p,
      mode: board?.mode,
      pageHistory: p == null ? null : history,
      pageCameras: p == null ? null : cameras,
      onPageChange: () => refresh(changePage: true),
      brushDirectory:
          project.preferencesRoot ?? project.directory.parent.parent,
    );
  }
}

extension _CanvasViews on _DrawingPageState {
  Future<void> _chooseView() async {
    final session = widget.canvasSession!;
    if (!ready ||
        store == null ||
        turningPage ||
        filling ||
        committingLayer ||
        _replacing ||
        _transformingPhoto ||
        doc.hasFloatingMove ||
        exiting ||
        animationPlaying ||
        _canvasContacts.isNotEmpty)
      return;
    final b = session.board;
    final book = session.pages;
    final active = b?.mode ?? (timelineVisible ? ProjectMode.animation : null);
    final id = book?.currentId;
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: .82,
        child: ListView(
          children: [
            const ListTile(
              title: Text('Canvas view'),
              subtitle: Text(
                'Views share the same pages and layers. Export an editable project to keep every page and link. Multi-view files require a current TipStroke version.',
              ),
            ),
            for (final row in const [
              ('drawing', 'Drawing / Pages', Icons.layers_outlined),
              ('comic', 'Comic', Icons.menu_book_outlined),
              ('prototype', 'Prototype', Icons.account_tree_outlined),
              ('animation', 'Animation', Icons.movie_outlined),
            ])
              ListTile(
                leading: Icon(row.$3),
                title: Text(row.$2),
                selected: row.$1 == (active?.name ?? 'drawing'),
                onTap: () => Navigator.pop(ctx, row.$1),
              ),
            const Divider(),
            if (active == ProjectMode.prototype) ...[
              ListTile(
                title: const Text('Edit links'),
                onTap: () => Navigator.pop(ctx, 'links'),
              ),
              ListTile(
                title: const Text('Play prototype'),
                onTap: () => Navigator.pop(ctx, 'play'),
              ),
            ],
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Add page'),
              onTap: () => Navigator.pop(ctx, 'add'),
            ),
            if (b != null)
              for (final p in b.pages)
                ListTile(
                  title: Text(p.title),
                  selected: p.id == id,
                  onTap: () => Navigator.pop(ctx, 'page:${p.id}'),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Options for ${p.title}',
                    onSelected: (action) =>
                        Navigator.pop(ctx, '$action:${p.id}'),
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'rename',
                        child: Text('Rename page'),
                      ),
                      if (p.id != b.start)
                        const PopupMenuItem(
                          value: 'start',
                          child: Text('Set as start page'),
                        ),
                      if (p.id != PrototypeProject.anchor && p.id != id)
                        const PopupMenuItem(
                          value: 'remove',
                          child: Text('Remove page'),
                        ),
                    ],
                  ),
                ),
            const Divider(),
            const ListTile(title: Text('Page direction')),
            for (final direction in PageLayout.values)
              ListTile(
                title: Text(direction.label),
                selected: (book?.layout ?? PageLayout.right) == direction,
                onTap: () => Navigator.pop(ctx, 'direction:${direction.name}'),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted || exiting) return;
    final key = choice.split(':').last;
    try {
      if (choice.startsWith('page:')) {
        for (int i = 0; i < book!.count; i++) {
          if (await book.idAt(i) == key) {
            if (i != book.selected && mounted) await _turnPage(i);
            return;
          }
        }
        return;
      }
      if (choice.startsWith('rename:')) {
        var value = b!.page(key).title;
        final name = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Rename page'),
            content: TextFormField(
              initialValue: value,
              maxLength: 120,
              onChanged: (v) => value = v.trim(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (value.isNotEmpty) Navigator.pop(ctx, value);
                },
                child: const Text('Save'),
              ),
            ],
          ),
        );
        if (name != null) await b.rename(key, name);
        session.refresh();
        return;
      }
      if (choice.startsWith('remove:')) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Remove page?'),
            content: Text(
              'Remove “${b!.page(key).title}” and its links from all views? This cannot be undone.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Remove'),
              ),
            ],
          ),
        );
        if (yes != true || !mounted) return;
      }
      if (!mounted || turningPage || exiting || _canvasContacts.isNotEmpty)
        return;
      setState(() => turningPage = true);
      surface.currentState?.finishPenContact();
      _timelineKey.currentState?.finishMotion();
      if (doc.stopLiveRecording()) _changed();
      await _saveBeforeExit();
      if (!mounted || _awaitingInk || _saveFailed) return;
      await session.enable(doc);
      final board = session.board!;
      final pages = session.pages!;
      if (b == null &&
          active == ProjectMode.animation &&
          (choice == 'add' || choice.startsWith('direction:'))) {
        await board.activate(ProjectMode.animation);
      }
      if (choice == 'add' || choice.startsWith('remove:')) {
        if (choice == 'add') {
          final count = board.pages.length;
          await board.add(
            'Page ${count + 1}',
            Offset((count % 6) * 280.0, (count ~/ 6) * 460.0),
          );
        } else {
          await board.remove(key);
          session.history.forget(key);
        }
        session.pages = await board.comic();
        if (session.pages!.selected != pages.selected)
          _pages = GlobalKey<PageDeskState>();
        session.refresh();
        if (choice == 'add' && mounted) {
          await WidgetsBinding.instance.endOfFrame;
          if (mounted) {
            setState(() => turningPage = false);
            await _turnPage(session.pages!.count - 1);
          }
        }
        return;
      }
      if (choice.startsWith('direction:')) {
        final before = pages.layout;
        pages.layout = PageLayout.values.byName(key);
        try {
          await pages.save();
        } catch (_) {
          pages.layout = before;
          rethrow;
        }
      } else if (choice.startsWith('start:')) {
        await board.setStart(key);
      } else if (choice == 'links' || choice == 'play') {
        if (mounted)
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => PrototypeLinks(
                project: board,
                pageId: choice == 'play' ? board.start : pages.currentId,
                play: choice == 'play',
              ),
            ),
          );
      } else {
        final mode = choice == 'drawing'
            ? null
            : ProjectMode.values.byName(choice);
        await board.activate(mode);
        timelinePreference = mode == ProjectMode.animation;
        doc.setOnionPreview(timelinePreference!);
      }
      session.refresh();
    } catch (e) {
      session.refresh();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Canvas view could not be changed. $e')),
        );
    } finally {
      if (mounted && turningPage) setState(() => turningPage = false);
    }
  }
}
