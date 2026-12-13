import 'arrange.dart';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'display_rotation.dart';
import 'page_book.dart';
import 'editor_chrome.dart';
import 'gallery_thumbnail.dart';
import 'sketch.dart';
import 'sketch_store.dart';

typedef PageChoice = ({String action, int? index, List<int>? order});

/// A visible gallery card may need a new thumbnail after a project recolor.
/// Service one card at a time and recheck visibility before decoding artwork.
class _GalleryPreviews {
  Future<void> tail = Future.value();
  Future<File?> refresh(PageBook book, String id, bool Function() visible) {
    final work = tail.then((_) async {
      if (!visible()) return null;
      final doc = Sketch(), file = book.artwork(id);
      await SketchStore(file).readArtwork(doc);
      if (!visible()) return null;
      book.resolveColors(doc);
      final revision=book.paletteRevision;
      final bytes=await renderGalleryCover(doc,file.parent,144);
      if (!visible() || book.paletteRevision!=revision) return null;
      final out=File('${file.parent.path}/thumbnail.png');
      final temp=File('${out.path}.preview-tmp');
      await temp.writeAsBytes(bytes);
      await temp.rename(out.path);
      await File('${file.parent.path}/preview.palette').writeAsString(revision);
      await FileImage(out).evict();
      return out;
    });
    tail=work.then<void>((_) {},onError:(Object _) {});
    return work;
  }
}

class _Preview extends StatefulWidget {
  const _Preview(this.book, this.index, {super.key,this.gallery});
  final _GalleryPreviews? gallery;
  final PageBook book;
  final int index;
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  late Future<File?> preview;
  ScrollPosition? position;
  bool needsRefresh = false;
  bool get visible => mounted && position?.isScrollingNotifier.value == false;
  @override
  void initState() {super.initState();preview=_read();}
  @override
  void didChangeDependencies(){
    super.didChangeDependencies();
    final next=Scrollable.maybeOf(context)?.position;
    if(next==position)return;
    position?.isScrollingNotifier.removeListener(_settled);
    position=next;
    position?.isScrollingNotifier.addListener(_settled);
  }
  void _settled(){
    if(visible && needsRefresh && widget.gallery!=null) setState(()=>preview=_read());
  }
  @override
  void dispose(){position?.isScrollingNotifier.removeListener(_settled);super.dispose();}
  Future<File?> _read() async {
    final book=widget.book, gallery=widget.gallery;
    final id=await book.idAt(widget.index);
    final folder=book.folder(id);
    final marker=File('${folder.path}/preview.palette'),file=File('${folder.path}/thumbnail.png');
    if(await marker.exists() && await marker.readAsString()==book.paletteRevision && await file.exists()) {
      needsRefresh=false;
      return file;
    }
    needsRefresh=true;
    if(gallery!=null && visible){
      final fresh=await gallery.refresh(book,id,()=>visible);
      if(fresh!=null)needsRefresh=false;
      return fresh;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<File?>(
    future: preview,
    builder: (_, shot) {
      // The PNG already has this individual page's size and orientation.
      Widget placeholder() => Center(
        child: AspectRatio(
          aspectRatio: widget.book.width / widget.book.height,
          child: ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Center(child: Text('${widget.index + 1}')),
          ),
        ),
      );
      return shot.data == null
          ? placeholder()
          : Image.file(
              shot.data!,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => placeholder(),
            );
    },
  );
}

/// Only the active slot owns an editor. The surrounding slots load thumbnails.
/// Canvas drags stay with the drawing surface. Gutters and the page counter
/// explicitly feed drag events into the paged scroll position.
class PageDesk extends StatefulWidget {
  const PageDesk({
    super.key,
    required this.book,
    required this.paper,
    required this.onTurn,
  });
  final PageBook book;
  final Widget paper;
  final ValueChanged<int> onTurn;
  @override
  State<PageDesk> createState() => PageDeskState();
}

class PageDeskState extends State<PageDesk> {
  late final start = widget.book.selected;
  late final controller = PageController(
    initialPage: start,
    viewportFraction: .92,
    keepPage: false,
  );
  Drag? drag;
  void reset() {
    if (controller.hasClients) controller.jumpToPage(start);
  }

  void begin(DragStartDetails details) {
    drag?.cancel();
    if (controller.hasClients)
      drag = controller.position.drag(details, () => drag = null);
  }

  void update(DragUpdateDetails details) => drag?.update(details);
  void end(DragEndDetails details) => drag?.end(details);
  void cancel() => drag?.cancel();
  @override
  void dispose() {
    drag?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book, vertical = book.layout == PageLayout.down;
    return NotificationListener<ScrollEndNotification>(
      onNotification: (notice) {
        if (notice.depth == 0 && controller.hasClients) {
          final page = controller.page?.round() ?? start;
          if (page != start)
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && controller.page?.round() == page)
                widget.onTurn(page);
            });
        }
        return false;
      },
      child: PageView.builder(
        controller: controller,
        scrollDirection: vertical ? Axis.vertical : Axis.horizontal,
        reverse: book.layout == PageLayout.left,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: book.count,
        itemBuilder: (_, index) {
          if (index == start) return _KeepPaper(child: widget.paper);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onTurn(index),
            onHorizontalDragStart: vertical ? null : begin,
            onHorizontalDragUpdate: vertical ? null : update,
            onHorizontalDragEnd: vertical ? null : end,
            onHorizontalDragCancel: vertical ? null : cancel,
            onVerticalDragStart: vertical ? begin : null,
            onVerticalDragUpdate: vertical ? update : null,
            onVerticalDragEnd: vertical ? end : null,
            onVerticalDragCancel: vertical ? cancel : null,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: _Preview(
                book,
                index,
                key: ValueKey((index, book.paletteRevision)),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _KeepPaper extends StatefulWidget {
  const _KeepPaper({required this.child});
  final Widget child;
  @override
  State<_KeepPaper> createState() => _KeepPaperState();
}

class _KeepPaperState extends State<_KeepPaper>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class PageControls extends StatelessWidget {
  const PageControls({
    super.key,
    required this.book,
    required this.desk,
    required this.turn,
    required this.manage,
    required this.add,
  });
  final PageBook book;
  final GlobalKey<PageDeskState> desk;
  final ValueChanged<int> turn;
  final VoidCallback manage, add;
  @override
  Widget build(BuildContext context) {
    final vertical = book.layout == PageLayout.down,
        rtl = book.layout == PageLayout.left;
    final previous = IconButton(
      tooltip: 'Previous page',
      onPressed: book.selected == 0 ? null : () => turn(book.selected - 1),
      icon: UprightControl(child: Icon(
        vertical
            ? Icons.keyboard_arrow_up
            : rtl
            ? Icons.chevron_right
            : Icons.chevron_left,
      )),
    );
    final next = IconButton(
      tooltip: book.selected + 1 == book.count ? 'Add page' : 'Next page',
      onPressed: book.selected + 1 == book.count
          ? add
          : () => turn(book.selected + 1),
      icon: UprightControl(child: Icon(
        book.selected + 1 == book.count
            ? Icons.add
            : vertical
            ? Icons.keyboard_arrow_down
            : rtl
            ? Icons.chevron_left
            : Icons.chevron_right,
      )),
    );
    return ChromeIsland(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          rtl ? next : previous,
          GestureDetector(
            onHorizontalDragStart: vertical
                ? null
                : (d) => desk.currentState?.begin(d),
            onHorizontalDragUpdate: vertical
                ? null
                : (d) => desk.currentState?.update(d),
            onHorizontalDragEnd: vertical
                ? null
                : (d) => desk.currentState?.end(d),
            onHorizontalDragCancel: vertical
                ? null
                : () => desk.currentState?.cancel(),
            onVerticalDragStart: vertical
                ? (d) => desk.currentState?.begin(d)
                : null,
            onVerticalDragUpdate: vertical
                ? (d) => desk.currentState?.update(d)
                : null,
            onVerticalDragEnd: vertical
                ? (d) => desk.currentState?.end(d)
                : null,
            onVerticalDragCancel: vertical
                ? () => desk.currentState?.cancel()
                : null,
            child: TextButton(
              onPressed: manage,
              child: UprightControl(child: Text(
                '${book.selected + 1} / ${book.count}',
                semanticsLabel: 'Pages, ${book.selected + 1} of ${book.count}',
              )),
            ),
          ),
          rtl ? previous : next,
        ],
      ),
    );
  }
}

Future<PageChoice?> showPageBrowser(BuildContext context, PageBook book) =>
    showDialog<PageChoice>(context: context, builder: (_) => _Browser(book));

class _Browser extends StatefulWidget {
  const _Browser(this.book);
  final PageBook book;
  @override
  State<_Browser> createState() => _BrowserState();
}

class _BrowserState extends State<_Browser> {
  final gallery = _GalleryPreviews();
  final number = TextEditingController();
  String? error;

  late final scroll = ScrollController(
    initialScrollOffset: (widget.book.selected ~/ 3) * 124.0,
  );
  @override
  void dispose() {
    number.dispose();
    scroll.dispose();
    super.dispose();
  }

  void finish(String action, [int? index]) =>
      Navigator.pop<PageChoice>(context, (action: action, index: index, order: null));
  void submit() {
    final n = int.tryParse(number.text);
    if (n == null || n < 1 || n > widget.book.count) {
      setState(() => error = 'Enter 1–${widget.book.count}');
      return;
    }
    finish('select', n - 1);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.book;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 600),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Pages',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Add page',
                    icon: const Icon(Icons.note_add_outlined),
                    onPressed: () => finish('add'),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Page options',
                    onSelected: (action) async {
                      if (action == 'arrange') {
                        final order = await arrangeItems<int>(
                          context,
                          title: 'Arrange pages',
                          items: List.generate(b.count, (i) => i),
                          initialIndex: b.selected,
                          label: (i) => Text('Page ${i + 1}'),
                          leading: (i) => SizedBox.square(
                            dimension: 48,
                            child: _Preview(b, i, key: ValueKey(i), gallery: gallery),
                          ),
                        );
                        if (context.mounted && order != null &&
                            order.indexed.any((pair) => pair.$1 != pair.$2)) {
                          Navigator.pop<PageChoice>(context,
                              (action: 'arrange', index: null, order: order));
                        }
                        return;
                      }
                      if (action.startsWith('layout-')) {
                        finish('layout', int.parse(action.substring(7)));
                        return;
                      }
                      finish(action);
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'duplicate',
                        child: Text('Duplicate current page'),
                      ),
                      PopupMenuItem(
                        value: 'arrange',
                        enabled: b.count > 1,
                        child: const Text('Arrange pages'),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        enabled: b.count > 1,
                        child: const Text('Remove current page'),
                      ),
                      PopupMenuItem(
                        value: 'undo',
                        enabled: b.canUndoOrder,
                        child: const Text('Undo page operation'),
                      ),
                      const PopupMenuDivider(),
                      for (final direction in PageLayout.values)
                        CheckedPopupMenuItem(
                          value: 'layout-${direction.index}',
                          checked: b.layout == direction,
                          child: Text(direction.label),
                        ),
                    ],
                  ),
                  CloseButton(onPressed: () => Navigator.pop(context)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TextField(
                controller: number,
                decoration: InputDecoration(
                  labelText: 'Go to page',
                  errorText: error,
                  suffixIcon: IconButton(
                    tooltip: 'Go',
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: submit,
                  ),
                ),
                keyboardType: TextInputType.number,
                onSubmitted: (_) => submit(),
              ),
            ),
            Expanded(
              child: GridView.builder(
                controller: scroll,
                cacheExtent:0,
                padding: const EdgeInsets.all(8),
                itemCount: b.count,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisExtent: 124,
                ),
                itemBuilder: (_, index) => InkWell(
                  onTap: () => finish('select', index),
                  child: Container(
                    decoration: BoxDecoration(
                      border: index == b.selected
                          ? Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 2,
                            )
                          : null,
                    ),
                    padding: const EdgeInsets.all(4),
                    child: Column(
                      children: [
                        Expanded(
                          child: _Preview(b, index, key: ValueKey(index),gallery:gallery),
                        ),
                        Text('Page ${index + 1}'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
