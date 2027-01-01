import 'arrange.dart';
import 'dart:typed_data';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'tip_icon.dart';
import 'display_rotation.dart';
import 'page_book.dart';
import 'editor_chrome.dart';
import 'gallery_thumbnail.dart';
import 'gallery_manifest.dart';

typedef PageChoice = ({String action, int? index, List<int>? order});

/// A visible gallery card may need a new thumbnail after a project recolor.
/// Service one card at a time and recheck visibility before decoding artwork.
class _GalleryPreviews {
  Future<void> tail = Future.value();
  Future<Uint8List?> refresh(PageBook book, String id, bool Function() visible) {
    final work = tail.then((_) async {
      if (!visible()) return null;
      final revision = book.paletteRevision;
      final bytes = await loadGalleryCover(book.artwork(id), book: book);
      return visible() && book.paletteRevision == revision ? bytes : null;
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
  late Future<Uint8List?> preview;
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
  Future<Uint8List?> _read() async {
    final book=widget.book, gallery=widget.gallery;
    final id=await book.idAt(widget.index);
    final file = book.artwork(id);
    final revision = (await galleryManifest(file)).revision;
    final bytes = await cachedGalleryCover(file, revision, book.paletteRevision);
    if (bytes != null) {
      needsRefresh = false;
      return bytes;
    }
    if (gallery == null) {
      return mounted && revision.isNotEmpty ? await loadGalleryCover(file, book: book) : null;
    }
    needsRefresh=true;
    if(visible){
      final fresh=await gallery.refresh(book,id,()=>visible);
      if(fresh!=null)needsRefresh=false;
      return fresh;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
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
          : Image.memory(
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
    this.viewIcon, this.chooseView, this.sharedComic = false,
  });
  final PageBook book;
  final GlobalKey<PageDeskState> desk;
  final ValueChanged<int> turn;
  final bool sharedComic;
  final IconData? viewIcon;
  final VoidCallback? chooseView;
  final VoidCallback manage, add;
  @override
  Widget build(BuildContext context) {
    final vertical = book.layout == PageLayout.down,
        rtl = book.layout == PageLayout.left;
    final previous = IconButton(
      tooltip: 'Previous page',
      onPressed: book.selected == 0 ? null : () => turn(book.selected - 1),
      icon: UprightControl(child: TipIcon(
        vertical
            ? Icons.keyboard_arrow_up
            : rtl
            ? Icons.chevron_right
            : Icons.chevron_left,
      )),
    );
    final next = IconButton(
      tooltip: book.selected + 1 == book.count && !book.sharedPages ? 'Add page' : 'Next page',
      onPressed: book.selected + 1 == book.count
          ? (book.sharedPages ? null : add)
          : () => turn(book.selected + 1),
      icon: UprightControl(child: TipIcon(
        book.selected + 1 == book.count
            ? (book.sharedPages ? Icons.last_page : Icons.add)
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
          if (viewIcon case final icon?)
            IconButton(tooltip: 'Switch canvas view', onPressed: chooseView,
              icon: UprightControl(child: TipIcon(icon))),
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
              key: sharedComic ? const ValueKey('manage-view') : null,
              onPressed: manage,
              child: UprightControl(child: Text(
                '${book.selected + 1} / ${book.count}',
                semanticsLabel: 'Pages, ${book.selected + 1} of ${book.count}',
              )),
            ),
          ),
          rtl ? previous : next,
          if (sharedComic)
            IconButton(tooltip: 'Add page', onPressed: add,
              icon: const UprightControl(child: TipIcon(Icons.add))),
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
  List<int>? draft;
  EdgeDraggingAutoScroller? edge;

  void stopDrag() {
    edge?.stopAutoScroll();
    edge = null;
  }

  void endArrange({required bool save}) {
    stopDrag();
    final order = draft!;
    if (save && order.indexed.any((pair) => pair.$1 != pair.$2)) {
      Navigator.pop<PageChoice>(context,
          (action: 'arrange', index: null, order: order));
    } else {
      setState(() => draft = null);
    }
  }

  Widget page(BuildContext context, int slot) {
    final book = widget.book;
    final order = draft;
    final index = order?[slot] ?? slot;
    final accent = Theme.of(context).colorScheme.primary;
    Widget card() => Container(
      decoration: BoxDecoration(
        border: index == book.selected ? Border.all(color: accent, width: 2) : null,
      ),
      padding: const EdgeInsets.all(4),
      child: Column(children: [
        Expanded(child: _Preview(book, index, key: ValueKey(index), gallery: gallery)),
        FittedBox(child: Text('Page ${index + 1}')),
      ]),
    );
    if (order == null) {
      return InkWell(onTap: () => finish('select', index), child: card());
    }
    return DragTarget<int>(
      onWillAcceptWithDetails: (d) => edge != null && d.data != index,
      onAcceptWithDetails: (d) {
        if (draft != order) return;
        setState(() => order.insert(slot, order.removeAt(order.indexOf(d.data))));
      },
      builder: (_, hovering, _) => DecoratedBox(
        decoration: BoxDecoration(
          color: hovering.isEmpty ? null : accent.withValues(alpha: .24),
        ),
        child: LongPressDraggable<int>(
          delay: const Duration(milliseconds: 150),
          data: index,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          onDragStarted: () => edge = EdgeDraggingAutoScroller(
            Scrollable.of(context), velocityScalar: 8,
          ),
          onDragUpdate: (d) => edge?.startAutoScrollIfNecessary(
            Rect.fromCenter(center: d.globalPosition, width: 1, height: 96),
          ),
          // The source tile can leave the grid before a long drag ends.
          onDragCompleted: stopDrag,
          onDraggableCanceled: (_, _) => stopDrag(),
          feedback: Transform.translate(
            offset: const Offset(-44, -80),
            child: Material(
              elevation: 5,
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(width: 88, height: 112, child: card()),
            ),
          ),
          childWhenDragging: Opacity(opacity: .25, child: card()),
          child: ArrangeWiggle(index: slot, child: card()),
        ),
      ),
    );
  }

  late final scroll = ScrollController(
    initialScrollOffset: (widget.book.selected ~/ 3) * 124.0,
  );
  @override
  void dispose() {
    stopDrag();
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
                  if (draft != null) ...[
                    IconButton(
                      tooltip: 'Cancel arranging pages',
                      icon: const TipIcon(Icons.close),
                      onPressed: () => endArrange(save: false),
                    ),
                    IconButton(
                      tooltip: 'Apply page order',
                      icon: const TipIcon(Icons.check),
                      onPressed: () => endArrange(save: true),
                    ),
                  ] else ...[
                    if (!b.sharedPages) IconButton(
                      tooltip: 'Add page',
                      icon: const TipIcon(Icons.note_add_outlined),
                      onPressed: () => finish('add'),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Page options',
                      onSelected: (action) {
                        if (action == 'arrange') {
                          FocusScope.of(context).unfocus();
                          setState(() => draft = List.generate(b.count, (i) => i));
                          return;
                        }
                        if (action.startsWith('layout-')) {
                          finish('layout', int.parse(action.substring(7)));
                          return;
                        }
                        finish(action);
                      },
                      itemBuilder: (_) => [
                        if (!b.sharedPages) const PopupMenuItem(
                          value: 'duplicate',
                          child: Text('Duplicate current page'),
                        ),
                        PopupMenuItem(
                          value: 'arrange',
                          enabled: b.count > 1,
                          child: const Text('Arrange pages'),
                        ),
                        if (!b.sharedPages) PopupMenuItem(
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
                          TrailingCheckedMenuItem(
                            value: 'layout-${direction.index}',
                            checked: b.layout == direction,
                            child: Text(direction.label),
                          ),
                      ],
                    ),
                    CloseButton(onPressed: () => Navigator.pop(context)),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TextField(
                enabled: draft == null,
                controller: number,
                decoration: InputDecoration(
                  labelText: 'Go to page',
                  errorText: error,
                  suffixIcon: IconButton(
                    tooltip: 'Go',
                    icon: const TipIcon(Icons.arrow_forward),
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
                itemBuilder: page,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
