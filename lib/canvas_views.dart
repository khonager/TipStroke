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
  Future<void> _chooseView([String? command]) async {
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
    final choice =
        command ??
        await chooseCanvasMode(
          context,
          active,
          'Views share the same artwork. Use an editable project to keep every page and link. Multi-view files require a current TipStroke version.',
        );
    if (choice == null ||
        !mounted ||
        exiting ||
        (choice != 'prototype' && choice == (active?.name ?? 'drawing')))
      return;
    String? follow;
    final key = choice.split(':').last;
    try {
      if (choice == 'arrange') return await _managePages();
      if (choice.startsWith('index:')) return await _turnPage(int.parse(key));
      if (choice.startsWith('earlier:') || choice.startsWith('later:')) {
        final current = book!;
        final order = List<int>.generate(current.count, (i) => i);
        final i = await current.indexOf(key);
        final to = i + (choice.startsWith('earlier:') ? -1 : 1);
        if (to >= 0 && to < current.count && mounted) {
          order.insert(to, order.removeAt(i));
          await _changePage(() => current.edit('arrange', order: order));
        }
        return;
      }
      if (choice.startsWith('page:')) {
        final i = await book!.indexOf(key);
        if (i != book.selected && mounted) await _turnPage(i);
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
          (choice == 'add' || choice.startsWith('dir:'))) {
        await board.activate(ProjectMode.animation);
      }
      if (choice == 'add' || choice.startsWith('remove:')) {
        if (choice == 'add') {
          final count = board.pages.length;
          await board.add('Page ${count + 1}', board.nextScreen);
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
      if (choice.startsWith('dir:')) {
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
      } else if (choice == 'storyboard' || choice == 'prototype') {
        if (board.mode != ProjectMode.prototype)
          await board.activate(ProjectMode.prototype);
        timelinePreference = false;
        doc.setOnionPreview(false);
        session.refresh();
        if (mounted)
          follow = await showCanvasBoard(
            context,
            board,
            pages.currentId,
            book: pages,
          );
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
    if (mounted && follow != null) await _chooseView(follow);
  }
}
