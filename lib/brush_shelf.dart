import 'color_tools.dart';
import 'starter_tip_groups.dart';
import 'brush_configurations.dart';
import 'brush_lab.dart';
import 'brush_lab_render.dart';
import 'studio_activity.dart';
import 'arrange.dart';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'tip_icon.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'brush_catalog.dart';
import 'brush_performance.dart';
import 'brush_performance_dialog.dart';
import 'brush_shelf_layout.dart';
import 'brush_exchange.dart';
import 'brush_preferences.dart';
import 'brush_specimen.dart';
import 'pixel_tip_preview.dart';
import 'sketch.dart' show DrawingTool, InkNib, PixelTip;
import 'brush_library_panel.dart';
import 'export_destination.dart';

const penNibLabels = {
  InkNib.direct: 'Direct round',
  InkNib.stabilized: 'Stabilized round',
  InkNib.pressure: 'Pressure pen',
  InkNib.chisel: 'Chisel',
  InkNib.tiltShading: 'Tilt shader',
};

/// Owned by one drawing session. The drawing and eraser choosers have separate positions.
class TipChooserPosition {
  TipChooserPosition(this.section);
  String? section;
  String search = '';
  double offset = 0;
}

class BrushShelf extends StatefulWidget {
  const BrushShelf({
    super.key,
    required this.library,
    required this.active,
    this.erasing = false,
    this.forPin = false,
    this.expanded = false,
    this.centered = false,
    this.color = defaultSpecimenColor,
    this.onInkSelected,
    this.artistColors,
    this.pixelSettings = (size: 1.0, opacity: 1.0),
    this.initialCategory,
    this.position,
    this.builtIns = const {},
    this.selectedBuiltIn,
    this.onTipSaved,
    this.onPinsChanged,
  });
  final Map<Object, String> builtIns;
  final Object? selectedBuiltIn;
  final int color;
  final ValueChanged<int>? onInkSelected;
  final ArtistColors? artistColors;
  final ({double size, double opacity}) pixelSettings;
  final bool erasing;
  final bool forPin, expanded;
  final bool centered;
  final String? initialCategory;
  final TipChooserPosition? position;
  final ValueChanged<LibraryBrush>? onTipSaved;
  final VoidCallback? onPinsChanged;
  final BrushPreferences library;
  final LibraryBrush? active;
  @override
  State<BrushShelf> createState() => _BrushShelfState();
}

class _BrushShelfState extends State<BrushShelf> {
  late LibraryBrush current = widget.active ?? widget.library.brushes.first;
  late String? group = widget.initialCategory != null
      ? BrushPreferences.categorySection(widget.initialCategory!)
      : widget.forPin
      ? (shelf.favorites.isEmpty ? '/pins' : '/stars')
      : null;
  final _scroll = ScrollController();
  final _activeSection = GlobalKey();

  void _revealSection() {
    if (!_ranked && !widget.expanded) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _activeSection.currentContext;
      if (chip != null) {
        Scrollable.of(chip).position.ensureVisible(chip.findRenderObject()!, alignment: .5);
      }
    });
  }
  final _searchFocus = FocusNode();
  late final _search = TextEditingController(text: widget.position?.search);
  late final ScrollController _quickScroll = ScrollController(initialScrollOffset: widget.position?.offset ?? 0)
    ..addListener(() => widget.position?.offset = _quickScroll.offset);

  @override
  void initState() {
    super.initState();
    final position = widget.position;
    if (position != null) {
      final category = BrushPreferences.categoryName(position.section);
      if (category != null && !shelf.categories.containsKey(category)) {
        position.section = null;
        position.search = '';
        position.offset = 0;
      }
      group = position.section;
      _revealSection();
      query = position.search.trim().toLowerCase();
    }
  }

  void _quickQuery(String value) {
    widget.position?.search = value;
    if (_quickScroll.hasClients) _quickScroll.jumpTo(0);
    setState(() => query = value.trim().toLowerCase());
  }

  void _quickSection(String? section) {
    if (section == group) return;
    _arranging = false;
    group = section;
    widget.position?.section = section;
    _search.clear();
    _quickQuery('');
  }

  @override
  void dispose() {
    _quickScroll.dispose();
    _scroll.dispose();
    _searchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  int? _selectedInk;
  int get _ink => _selectedInk ?? widget.color;

  final _sampleRevisions = <LibraryBrush, int>{};
  final _samples = <LibraryBrush, Future<Uint8List>>{};
  Future<void> _sampleQueue = Future.value();

  @override
  void didUpdateWidget(BrushShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.color != oldWidget.color) {
      _selectedInk = null;
      _samples.clear();
    }
  }

  Future<Uint8List> _shelfSample(LibraryBrush brush) {
    final cached = _samples.remove(brush);
    if (cached != null) return _samples[brush] = cached;
    if (_samples.length >= 32) _samples.remove(_samples.keys.first);
    final result = _sampleQueue.then((_) async {
      if (!mounted || !_samples.containsKey(brush)) return Uint8List(0);
      return renderBrushSample(brush, color: _ink);
    });
    _samples[brush] = result;
    _sampleQueue = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  String? get selectedCategory => BrushPreferences.categoryName(group);
  String? error;
  String query = '';
  bool busy = false;
  LibraryBrush? _editedTip;
  BrushPreferences get shelf => widget.library;
  String authorOf(LibraryBrush brush) {
    final author = brush.source['author'] as String? ?? '';
    return author.isEmpty && !shelf.custom.contains(brush.id)
        ? 'TipStroke'
        : author;
  }

  Widget _pixelPreview(PixelTip tip, {double height = 28}) => PixelTipPreview(
    tip,
    settings: widget.pixelSettings,
    color: _ink,
    height: height,
    erasing: widget.erasing,
  );

  static const _formerNames = {
    'jetpack-round-v1': 'jetpack round',
    'jetpack-soft-v1': 'jetpack soft',
    'jetpack-stamp-v1': 'jetpack stamp',
    'jetpack-graphite-v1': 'jetpack graphite',
  };

  bool matches(LibraryBrush brush, String query) =>
      (_formerNames[brush.id]?.contains(query) ?? false) ||
      brush.name.toLowerCase().contains(query) ||
      authorOf(brush).toLowerCase().contains(query);

  bool favoritesFull(LibraryBrush brush) =>
      shelf.favorites.length >= 200 && !shelf.favorites.contains(brush.id);
  Future<String?> name(String title, String initial, int limit) async {
    String input = initial;
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextFormField(
          initialValue: initial,
          autofocus: true,
          maxLength: limit,
          onChanged: (v) => input = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (input.trim().isNotEmpty) Navigator.pop(ctx, input.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> action(Future<void> Function() run) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await run();
      await shelf.save();
      if (mounted && _editedTip != null) widget.onTipSaved?.call(_editedTip!);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      _editedTip = null;
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editMembership(LibraryBrush brush) async {
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, refresh) => AlertDialog(
          title: Text('Categories for ${brush.name}'),
          content: SizedBox(
            width: 360,
            child: ListView(
              shrinkWrap: true,
              children: [
                if (shelf.categories.isEmpty)
                  const Text(
                    'Create a group using Manage tip groups in the library.',
                  ),
                for (final entry in shelf.categories.entries)
                  CheckboxListTile(
                    title: Text(entry.key),
                    value: entry.value.contains(brush.id),
                    onChanged:
                        !entry.value.contains(brush.id) &&
                            entry.value.length >= maxBrushPackMembers
                        ? null
                        : (include) async {
                            refresh(() {
                              if (include == true) {
                                entry.value.add(brush.id);
                              } else {
                                entry.value.remove(brush.id);
                              }
                            });
                            setState(() {});
                            try {
                              await shelf.save();
                            } catch (e) {
                              if (mounted) setState(() => error = e.toString());
                            }
                          },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> editTip(
    LibraryBrush base, {
    required bool duplicate,
    bool blank = false,
  }) async {
    final copyName = base.name.length > 55
        ? base.name.substring(0, 55)
        : base.name;
    final brush = duplicate
        ? LibraryBrush.fromPackage({
            ...base.package(),
            'name': blank ? base.name : '$copyName copy',
          })
        : base;
    final accepted = await tuneLibraryBrush(
      context,
      brush,
      shelf.finger,
      (value) => shelf.finger = value,
      () {},
      editMetadata: true,
      artistColors: widget.artistColors,
      onInkSelected: widget.onInkSelected == null ? null : (ink) {
        if (!mounted) return;
        _selectedInk = ink;
        _samples.clear();
        widget.onInkSelected!(ink);
      },
      color: _ink,
      library: duplicate ? null : shelf,
      templates: duplicate ? shelf : null,
      canReplaceDefault: !duplicate && shelf.ownsDefault(brush),
    );
    if (!accepted || !mounted) return;
    if (duplicate) {
      current = shelf.create(brush.name, brush);
      if (selectedCategory case final category?
          when shelf.categories[category]!.length < maxBrushPackMembers)
        shelf.categories[category]!.add(current.id);
      group = '/custom';
    } else {
      current = brush;
      _samples.remove(brush);
      _sampleRevisions[brush] = (_sampleRevisions[brush] ?? 0) + 1;
    }
    _editedTip = current;
  }

  Future<void> createCategory({bool open = false}) async {
    final title = await name('New category', '', 80);
    if (title == null) return;
    if (shelf.hasCategory(title)) {
      throw const FormatException('A category already uses this name.');
    }
    shelf.category(title);
    if (open) group = BrushPreferences.categorySection(title);
  }

  bool _arranging = false;

  void arrangePins() {
    setState(() {
      quick = true;
      _quickSection('/pins');
      _arranging = !_arranging;
    });
  }

  void _moveTip(String from, String to) {
    if (busy || from == to) return;
    action(() async {
      if (shelf.moveInShelf(group, from, to) && group == '/pins') {
        widget.onPinsChanged?.call();
      }
    });
  }

  Widget _dragTile(Object brush, Widget tile) {
    final label = brush is LibraryBrush ? brush.name : widget.builtIns[brush]!;
    final id = brush is LibraryBrush ? brush.id : tipKey(brush,false);
    final feedback = Material(
      elevation: 5,
      borderRadius: BorderRadius.circular(12),
      child: Padding(padding: const EdgeInsets.all(12), child: Text(label)),
    );
    final faded = Opacity(opacity: .35, child: tile);
    return DragTarget<Object>(
      key: ValueKey('pin-$id'),
      onWillAcceptWithDetails: (d) => !busy && d.data != brush &&
          (d.data is LibraryBrush || widget.builtIns.containsKey(d.data)),
      onAcceptWithDetails: (d) {
        if (group == null) {
          final order = shelf.drawingOrder(widget.builtIns.keys);
          final from = order.indexOf(d.data), to = order.indexOf(brush);
          if (from < 0 || to < 0) return;
          order.insert(to, order.removeAt(from));
          action(() async => shelf.arrangeDrawingTips(widget.builtIns.keys,order));
        } else if (brush is LibraryBrush && d.data is LibraryBrush) {
          _moveTip((d.data as LibraryBrush).id, brush.id);
        }
      },
      builder: (context, candidates, _) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: candidates.isEmpty ? null :
              Border.all(color: Theme.of(context).colorScheme.primary, width: 2),
        ),
        child: _arranging
            ? Draggable<Object>(
                data: brush,
                feedback: feedback,
                childWhenDragging: faded,
                child: tile,
              )
            : LongPressDraggable<Object>(
                data: brush,
                feedback: feedback,
                childWhenDragging: faded,
                child: tile,
              ),
      ),
    );
  }

  final _arrange = GlobalKey<ArrangeHostState>();
  final _categoryArrange = GlobalKey<ArrangeHostState>();

  Future<void> arrangeCategories() async {
    final ordered = await (_categoryArrange.currentState ?? _arrange.currentState!).start<String>(
      title: 'Arrange categories',
      items: shelf.categories.keys.toList(),
      label: (name) => Text(name),
      leading: (_) => const TipIcon(Icons.folder_outlined),
    );
    if (!mounted || ordered == null) return;
    for (final (index, name) in ordered.indexed) {
      shelf.moveCategory(name, index - shelf.categories.keys.toList().indexOf(name));
    }
  }

  Future<void> addStarterGroup() async {
    final template = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Add a default group'),
        children: [
          for (final entry in starterTipGroups.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, entry.key),
              child: Text(shelf.hasCategory(entry.key)
                  ? '${entry.key} (copy)' : entry.key),
            ),
        ],
      ),
    );
    if (template != null) shelf.addStarterGroup(template);
  }

  Future<void> manageCategories() => showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        final names = shelf.categories.keys.toList();
        Future<void> change(Future<void> Function() operation) async {
          final saved = action(operation);
          update(() {});
          await saved;
          if (ctx.mounted) update(() {});
        }

        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 540),
            child: ArrangeHost(key: _categoryArrange, child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: const Text('Tip categories'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (names.length > 1)
                        IconButton(
                          tooltip: 'Arrange categories',
                          icon: const TipIcon(Icons.reorder),
                          onPressed: busy ? null : () => change(arrangeCategories),
                        ),
                      IconButton(
                        tooltip: 'Create category',
                        icon: const TipIcon(Icons.create_new_folder_outlined),
                        onPressed: busy || names.length >= 64
                            ? null
                            : () => change(() => createCategory()),
                      ),
                      IconButton(
                        tooltip: 'Done',
                        icon: const TipIcon(Icons.check),
                        onPressed: busy ? null : () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      icon: const TipIcon(Icons.add),
                      label: const Text('Add a default group'),
                      onPressed: busy || names.length >= 64
                          ? null : () => change(addStarterGroup),
                    ),
                    FilterChip(
                      label: const Text('Show pinned shortcuts'),
                      selected: shelf.showDockPins,
                      onSelected: busy ? null : (show) => change(() async {
                        shelf.showDockPins = show;
                      }),
                    ),
                  ],
                ),
                if (error != null) Text(error!),
                if (names.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No tip categories.'),
                  ),
                if (names.isNotEmpty)
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: names.length,
                      itemBuilder: (_, index) {
                        final category = names[index];
                        final visible = !shelf.hiddenDockCategories.contains(
                          category,
                        );
                        return ListTile(
                          key: ValueKey(category),
                          title: Text(category),
                          subtitle: Wrap(
                            children: [
                              for (final (key, label, icon, enabled) in [
                                (
                                  'members',
                                  'Choose tips in $category',
                                  Icons.checklist,
                                  true,
                                ),
                                (
                                  'rename',
                                  'Rename $category',
                                  Icons.edit_outlined,
                                  true,
                                ),
                                (
                                  'dock',
                                  visible
                                      ? 'Hide $category from dock'
                                      : 'Show $category in dock',
                                  visible
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  true,
                                ),
                                (
                                  'remove',
                                  'Remove $category',
                                  Icons.delete_outline,
                                  true,
                                ),
                              ])
                                IconButton(
                                  tooltip: label,
                                  icon: TipIcon(icon),
                                  onPressed: busy || !enabled
                                      ? null
                                      : () => change(
                                          () => editCategory(key, category),
                                        ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            )),
          ),
        );
      },
    ),
  );

  Future<void> editCategory(String command, String category) async {
    final members = shelf.categories[category]!;
    switch (command) {
      case 'dock':
        if (!shelf.hiddenDockCategories.remove(category))
          shelf.hiddenDockCategories.add(category);
      case 'rename':
        final next = await name('Rename category', category, 80);
        if (next != null) {
          shelf.renameCategory(category, next);
          if (selectedCategory == category)
            group = BrushPreferences.categorySection(next.trim());
        }
      case 'arrange':
        await arrangeCategories();
      case 'remove':
        final remove = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('Remove $category?'),
            content: const Text(
              'The tips in this category stay in your library.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Remove'),
              ),
            ],
          ),
        );
        if (remove == true) {
          shelf.categories.remove(category);
          shelf.categoryDefaults.remove(category);
          shelf.hiddenDockCategories.remove(category);
          if (selectedCategory == category) group = null;
        }
      case 'members':
        final draft = {...members};
        final brushes = shelf.brushesIn(null);
        var filter = '';
        final apply = await showDialog<bool>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
              title: Text('Tips in $category'),
              content: SizedBox(
                width: 360,
                height: 320,
                child: Column(
                  children: [
                    TextField(
                      decoration: const InputDecoration(
                        labelText: 'Search tips',
                        prefixIcon: TipIcon(Icons.search),
                      ),
                      onChanged: (value) =>
                          update(() => filter = value.trim().toLowerCase()),
                    ),
                    Expanded(
                      child: ListView(
                        children: [
                          for (final brush in brushes)
                            if (matches(brush, filter))
                              CheckboxListTile(
                                title: Text(brush.name),
                                value: draft.contains(brush.id),
                                onChanged:
                                    !draft.contains(brush.id) &&
                                        draft.length >= maxBrushPackMembers
                                    ? null
                                    : (on) => update(() {
                                        if (on == true) {
                                          draft.add(brush.id);
                                        } else {
                                          draft.remove(brush.id);
                                        }
                                      }),
                              ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
        );
        if (apply == true) {
          members
            ..clear()
            ..addAll(draft);
        }
    }
  }

  Future<void> delete(LibraryBrush brush) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${brush.name}?'),
        content: const Text(
          'Remove this tip from your library. Existing drawings keep their painted strokes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && shelf.deleteCustom(brush.id)) {
      if (current.id == brush.id) current = shelf.brushes.first;
    }
  }

  Future<void> load() async {
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null) return;
    if ((await file.length() ?? 0) > maxBrushFileBytes)
      throw const FormatException('Tip pack exceeds 32 MB.');
    final buffer = BytesBuilder(copy: false);
    await for (final part in file.readAsByteStream()) {
      if (buffer.length + part.length > maxBrushFileBytes)
        throw const FormatException('Tip pack exceeds 32 MB.');
      buffer.add(part);
    }
    final pack = await compute(decodeBrushFile, buffer.takeBytes());
    if (!mounted) return;
    current = shelf.installPack(pack).first;
    final category = pack.group?.trim();
    group = category != null
        ? BrushPreferences.categorySection(category)
        : shelf.pixelTool(current) == null
        ? '/custom'
        : null;
    query = '';
    _search.clear();
  }

  Future<void> export(
    List<LibraryBrush> list, {
    String? label,
    bool share = false,
  }) async {
    final base = (label ?? list.single.name).replaceAll(
      RegExp(r'[/\\\x00-\x1f]'),
      '_',
    );
    await deliverExport(
      context,
      share ? ExportDestination.share : ExportDestination.files,
      '$base.${label == null ? 'tipbrush' : 'tipbrushpack'}',
      encodeBrushFile(list, group: label),
      'application/json',
    );
  }

  late bool quick = !widget.expanded && (widget.position != null || widget.forPin || widget.erasing);

  Future<void> openLab([LibraryBrush? initial, LabMode? mode]) async {
    final defaults = await shelf.factoryShelf();
    if (!mounted) return;
    final soft = defaults.brushes.firstWhere((b) => b.id == 'jetpack-soft-v1');
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => BrushLab(
        soft: BrushProbe.library(soft, title: 'Soft · Original'),
        initial: initial?.id,
        experiment: mode,
        reviewActions: (tip) => _quickTipActions(tip.brush!, review: true),
        tips: [
          for (final b in shelf.brushes)
            BrushProbe.library(b, pixel: shelf.pixelTool(b)),
        ],
      ),
    ));
  }

  static const labItem = PopupMenuItem<String>(
    value: 'lab', child: Text('Tip Lab'),
  );

  Future<void> testDefaults() async {
    final defaults = await shelf.factoryShelf();
    if (!mounted) return;
    await showBrushPerformance(context, [
      for (final b in defaults.brushes)
        BrushProbe.library(b, pixel: defaults.pixelTool(b)),
    ], scope: 'Factory defaults');
  }

  Future<void> testBrush(LibraryBrush brush) => showBrushPerformance(
    context, [BrushProbe.library(brush, pixel: shelf.pixelTool(brush))],
  );

  static const performanceItem = PopupMenuItem<String>(
    value: 'performance',
    child: Text('Test tip performance'),
  );

  bool get _hidden => group == BrushPreferences.hiddenSection;
  PopupMenuItem<String> _visibilityItem(Object tip) => PopupMenuItem(
    value: '/visibility',
    child: Text(shelf.isHidden(tip) ? 'Show tip' : 'Hide tip'),
  );

  void _toggleVisibility(Object tip) {
    action(() async {
      shelf.setHidden(tip, !shelf.isHidden(tip));
      widget.onPinsChanged?.call();
      if (_hidden && !shelf.hasHidden) _quickSection(null);
    });
  }

  Widget _quickTipActions(LibraryBrush brush, {bool review = false}) {
    final pins = shelf.pinnedTips;
    final index = pins.indexWhere((tip) => tip.id == brush.id);
    return PopupMenuButton<String>(
      tooltip: 'Actions for ${brush.name}',
      enabled: !busy,
      icon: const TipIcon(Icons.more_horiz),
      onSelected: (choice) {
        if (choice == '/visibility') return _toggleVisibility(brush);
        if (choice == 'arrange') {
          arrangePins();
          return;
        }
        if (choice == 'lab') {
          openLab(brush);
          return;
        }
        if (choice == 'performance') {
          testBrush(brush);
          return;
        }
        if (choice == 'groups') {
          editMembership(brush);
          return;
        }
        action(() async {
          switch (choice) {
            case 'favorite':
              if (!shelf.favorites.remove(brush.id)) shelf.favorites.add(brush.id);
            case 'rename':
              final next = await name('Rename tip', brush.name, 60);
              if (next != null) brush.source['name'] = next;
          }
        });
      },
      itemBuilder: (_) => [
        if (!review) labItem,
        performanceItem,
        _visibilityItem(brush),
        PopupMenuItem(
          value: 'favorite',
          enabled: !favoritesFull(brush),
          child: Text(shelf.favorites.contains(brush.id) ? 'Remove from favorites' : 'Add to favorites'),
        ),
        if (index >= 0 && pins.length > 1)
          const PopupMenuItem(value: 'arrange', child: Text('Arrange pinned tips')),
        const PopupMenuItem(value: 'groups', child: Text('Edit groups')),
        if (!review && shelf.custom.contains(brush.id))
          const PopupMenuItem(value: 'rename', child: Text('Rename tip')),
      ],
    );
  }

  bool get _ranked => group == '/most' || group == '/recent';

  List<Widget> _rankedItems() {
    final counts = shelf.activity.totals();
    final tips = <String, (Object, String)>{
      for (final entry in widget.builtIns.entries)
        if (!shelf.isHidden(entry.key)) tipKey(entry.key, widget.erasing): (entry.key, entry.value),
      for (final b in [...shelf.brushes, if (widget.erasing) ...shelf.erasers])
        if (!shelf.isHidden(b) && (!widget.erasing || shelf.pixelTool(b) == null))
          tipKey(b, widget.erasing): (b, b.name),
    };
    final keys = counts.keys.toList().reversed.where(tips.containsKey).toList();
    final order = keys.asMap().map((i, k) => MapEntry(k, i));
    if (group == '/most')
      keys.sort((a, b) {
        final difference = counts[b]!.compareTo(counts[a]!);
        return difference != 0 ? difference : order[a]!.compareTo(order[b]!);
      });
    final rows = <Widget>[];
    for (final key in group == '/recent' ? keys.take(12) : keys) {
      final (tip, name) = tips[key]!;
      if (!name.toLowerCase().contains(query) &&
          !(tip is LibraryBrush && matches(tip, query))) continue;
      final n = counts[key]!;
      rows.add(
        ListTile(
          key: ValueKey(key),
          leading: SizedBox(
            width: 44,
            child: switch (tip) {
              LibraryBrush b =>
                shelf.pixelTool(b) != null
                    ? _pixelPreview(shelf.pixelTool(b)!)
                    : BrushSpecimen(
                        brush: b,
                        revision: _sampleRevisions[b] ?? 0,
                        color: _ink,
                        height: 28,
                        sample: b.pixelMode == null ? _shelfSample : null,
                      ),
              InkNib nib => PenNibSample(nib),
              PixelTip p => _pixelPreview(p),
              DrawingTool.pencil => const TipIcon(Icons.edit_outlined),
              _ => const TipIcon(Icons.circle_outlined),
            },
          ),
          title: Text(name),
          subtitle: Text(n == 1 ? '1 stroke' : '$n strokes'),
          selected: tip is LibraryBrush
              ? tip.id == widget.active?.id
              : tip == widget.selectedBuiltIn,
          onTap: busy ? null : () => Navigator.pop(context, tip),
        ),
      );
    }
    if (rows.isEmpty) {
      rows.add(
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            query.isEmpty
                ? 'Complete a stroke to see your tips here.'
                : 'No matching tips.',
          ),
        ),
      );
    }
    return rows;
  }

  Widget _tipChooser(List<LibraryBrush> visible) {
    final sections = <String?, String>{
      if (widget.erasing) BrushPreferences.eraserSection: 'Erasers',
      null: 'All',
      '/stars': 'Favorites',
      '/pins': 'Pinned',
      '/custom': 'Custom',
      if (shelf.hasExperimental) BrushPreferences.experimentalSection: shelf.experimentalLabel,
      if (shelf.hasHidden) BrushPreferences.hiddenSection: 'Hidden',
      '/recent': 'Recent',
      '/most': 'Most used',
      for (final name in shelf.categories.keys)
        BrushPreferences.categorySection(name): name,
    };
    final builtIns = _hidden || group == null || group == BrushPreferences.eraserSection
        ? widget.builtIns.entries.where((e) => shelf.isHidden(e.key) == _hidden && e.value.toLowerCase().contains(query)).toList()
        : <MapEntry<Object, String>>[];
    final mixed = group == null && !widget.erasing;
    final shown = <Object>{...builtIns.map((e) => e.key), ...visible};
    final items = mixed
        ? shelf.drawingOrder(widget.builtIns.keys).where(shown.contains).toList()
        : shown.toList();
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: .8,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.erasing
                          ? 'Choose eraser tip'
                          : 'Choose drawing tip',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (mixed && items.length > 1)
                    IconButton(
                      tooltip: 'Arrange drawing tips',
                      icon: const TipIcon(Icons.reorder),
                      onPressed: busy ? null : () async {
                        final order = await _arrange.currentState!.start<Object>(
                          title:'Arrange drawing tips', items:items,
                          label:(tip) => Text(tip is LibraryBrush ? tip.name : widget.builtIns[tip]!),
                        );
                        if (mounted && order != null) {
                          action(() async => shelf.arrangeDrawingTips(widget.builtIns.keys,order));
                        }
                      },
                    ),
                  if (group == '/pins' && shelf.pinnedTips.length > 1)
                    IconButton(
                      tooltip: _arranging ? 'Done arranging' : 'Arrange pinned tips',
                      icon: TipIcon(_arranging ? Icons.check : Icons.reorder),
                      onPressed: busy ? null : arrangePins,
                    ),
                  TextButton(
                    onPressed: () => setState(() {
                      if (group == BrushPreferences.eraserSection) group = null;
                      _arranging = false;
                      quick = false;
                      _revealSection();
                    }),
                    child: const Text('Library'),
                  ),
                  IconButton(
                    tooltip: 'Back to canvas',
                    icon: const TipIcon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final section in sections.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: ChoiceChip(
                          key: _ranked && group == section.key ? _activeSection : null,
                          label: Text(section.value),
                          selected: section.key == group,
                          onSelected: (_) => _quickSection(section.key),
                        ),
                      ),
                  ],
                ),
              ),
              TextField(
                controller: _search,
                focusNode: _searchFocus,
                decoration: const InputDecoration(
                  labelText: 'Search tips',
                  prefixIcon: TipIcon(Icons.search),
                ),
                onChanged: _quickQuery,
              ),
              if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              Expanded(
                child: _ranked ? ListView(controller: _quickScroll, children: _rankedItems())
                    : visible.isEmpty && builtIns.isEmpty
                    ? const Center(child: Text('No matching tips.'))
                    : LayoutBuilder(
                        builder: (context, bounds) {
                          final scale =
                              MediaQuery.textScalerOf(context).scale(14) / 14;
                          final columns = (bounds.maxWidth / (232 * scale))
                              .floor()
                              .clamp(1, 8);
                          return GridView.builder(
                            controller: _quickScroll,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  mainAxisExtent: 56 * scale.clamp(1, 3),
                                ),
                            itemCount: items.length,
                            itemBuilder: (_, i) {
                              final brush = items[i];
                              if (brush is! LibraryBrush) {
                                final entry = MapEntry(brush,widget.builtIns[brush]!);
                                final tile = ListTile(
                                  key: ValueKey(entry.key),
                                  dense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 5),
                                  leading: SizedBox(
                                    width: 42,
                                    child: switch (entry.key) {
                                      final InkNib nib => PenNibSample(nib),
                                      final PixelTip tip => _pixelPreview(tip),
                                      EraserMode.stroke => const TipIcon(Icons.gesture),
                                      DrawingTool.pencil => const TipIcon(Icons.edit_outlined),
                                      _ => const TipIcon(Icons.circle_outlined),
                                    },
                                  ),
                                  title: Text(entry.value, maxLines: 2, overflow: TextOverflow.ellipsis),
                                  selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
                                  selected: entry.key == widget.selectedBuiltIn,
                                  trailing: widget.erasing ? null : PopupMenuButton<String>(
                                    tooltip: 'Actions for ${entry.value}',
                                    icon: const TipIcon(Icons.more_horiz),
                                    itemBuilder: (_) => [_visibilityItem(entry.key)],
                                    onSelected: (_) => _toggleVisibility(entry.key),
                                  ),
                                  onTap: () => Navigator.pop(context, entry.key),
                                );
                                return mixed && !busy ? _dragTile(brush, tile) : tile;
                              }
                              final pixel = shelf.pixelTool(brush);
                              final tile = ListTile(
                                key: ValueKey(brush.id),
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                leading: SizedBox(
                                  width: 42,
                                  child: pixel == null
                                      ? BrushSpecimen(
                                          brush: brush,
                                          revision:
                                              _sampleRevisions[brush] ?? 0,
                                          color: _ink,
                                          height: 28,
                                          sample: brush.pixelMode == null ? _shelfSample : null,
                                        )
                                      : _pixelPreview(pixel),
                                ),
                                title: Text(
                                  brush.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: _arranging ? const TipIcon(Icons.drag_handle)
                                    : widget.erasing && shelf.erasers.contains(brush)
                                    ? null : _quickTipActions(brush),
                                selected: brush.id == widget.active?.id,
                                selectedTileColor: Theme.of(
                                  context,
                                ).colorScheme.secondaryContainer,
                                onTap: _arranging ? null : () => Navigator.pop(context, brush),
                              );
                              return !busy && !_hidden && !widget.erasing ? _dragTile(brush, tile) : tile;
                            },
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final erasers = widget.erasing && quick && group == BrushPreferences.eraserSection;
    final all = _ranked ? <LibraryBrush>[] : erasers || widget.erasing && quick && group == null
        ? [...shelf.erasers, if (!erasers || query.isNotEmpty) ...shelf.brushesIn(null)]
        : shelf.brushesIn(group);
    final members = widget.erasing
        ? all.where((brush) => shelf.pixelTool(brush) == null).toList()
        : all;
    final visible = query.isEmpty
        ? (group == null || group == BrushPreferences.experimentalSection
            ? familyShelf(members, shelf.custom) : members)
        : members.where((brush) => matches(brush, query)).toList();
    final content = ArrangeHost(key: _arrange, child: quick ? _tipChooser(visible) : _fullShelf(all, visible));
    if (widget.expanded && !quick) {
      return Material(color: const Color(0xf52c2d32), child: content);
    }
    if (!widget.centered) return content;
    return Dialog(
      constraints: BoxConstraints(maxWidth: quick ? 640 : 1200),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }

  Widget _fullShelf(List<LibraryBrush> all, List<LibraryBrush> visible) {
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: widget.expanded ? 1 : .8,
        child: Column(
          children: [
            Row(
              children: [
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.erasing ? 'Eraser tips' : 'Tip library',
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'Create tip',
                  icon: const TipIcon(Icons.add),
                  onPressed: busy ? null : () => action(() async {
                    final data = await rootBundle.loadString(
                      'assets/brushes/new_tip_templates.json',
                    );
                    if (!mounted) return;
                    final template = LibraryBrush.parse(data).singleWhere(
                      (brush) => brush.style == TipStyle.stamp,
                    );
                    await editTip(template, duplicate: true, blank: true);
                  }),
                ),
                IconButton(
                  tooltip: 'Find a tip',
                  icon: const TipIcon(Icons.search),
                  onPressed: () async {
                    await _scroll.animateTo(
                      0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOut,
                    );
                    if (mounted) _searchFocus.requestFocus();
                  },
                ),
                PopupMenuButton<String>(
                  enabled: !busy,
                  tooltip: 'Library actions',
                  onSelected: (key) => key == 'groups' ? manageCategories()
                      : key == 'lab' ? openLab() : key == 'defaults'
                      ? testDefaults()
                      : key == 'visible'
                      ? showBrushPerformance(context, [
                          for (final b in visible)
                            BrushProbe.library(b, pixel: shelf.pixelTool(b)),
                        ], scope: 'Visible tips')
                      : action(() async {
                        if (key == 'import') {
                          await load();
                        } else if (key == 'new') {
                          await editTip(current, duplicate: true);
                        } else if (key == 'category') {
                          await createCategory(open: true);
                        } else if (key == 'export') {
                          await export(
                            visible,
                            label: selectedCategory ?? 'Tip collection',
                          );
                        }
                      }),
                  itemBuilder: (_) => [
                    labItem,
                    const PopupMenuItem(
                      value: 'defaults',
                      child: Text('Test default tips'),
                    ),
                    PopupMenuItem(
                      enabled: visible.isNotEmpty,
                      value: 'visible',
                      child: const Text('Test visible tips'),
                    ),
                    const PopupMenuItem(
                      value: 'new',
                      child: Text('Create from selected tip'),
                    ),
                    const PopupMenuItem(
                      value: 'groups',
                      child: Text('Manage tip groups'),
                    ),
                    const PopupMenuItem(
                      value: 'category',
                      child: Text('Create category'),
                    ),
                    const PopupMenuItem(
                      value: 'import',
                      child: Text('Import tip or pack'),
                    ),
                    PopupMenuItem(
                      value: 'export',
                      enabled: visible.isNotEmpty,
                      child: const Text('Export visible tips'),
                    ),
                  ],
                ),
                IconButton(
                  tooltip: 'Back to canvas',
                  onPressed: busy ? null : () => Navigator.pop(context),
                  icon: const TipIcon(Icons.close),
                ),
              ],
            ),
            Expanded(
              child: BrushShelfLayout(
                rankedItems: _ranked ? _rankedItems() : null,
                nameAt: (i) => visible[i].name,
                scrollController: _scroll,
                header: Column(
                  children: [
                    Row(
                      children: [
                        if (selectedCategory case final category?)
                          IconButton(
                            tooltip: 'Export $category pack',
                            icon: const TipIcon(Icons.file_upload_outlined),
                            onPressed: busy || all.isEmpty
                                ? null
                                : () => action(
                                    () => export(all, label: category),
                                  ),
                          ),
                        if (selectedCategory case final category?)
                          PopupMenuButton<String>(
                            icon: const TipIcon(Icons.folder_outlined),
                            tooltip: 'Manage $category',
                            enabled: !busy,
                            onSelected: (key) =>
                                action(() => editCategory(key, category)),
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'dock',
                                child: Text(
                                  shelf.hiddenDockCategories.contains(category)
                                      ? 'Show in tip dock'
                                      : 'Hide from tip dock',
                                ),
                              ),
                              const PopupMenuItem(
                                value: 'members',
                                child: Text('Choose tips'),
                              ),
                              const PopupMenuItem(
                                value: 'rename',
                                child: Text('Rename category'),
                              ),
                              if (shelf.categories.length > 1)
                                const PopupMenuItem(
                                  value: 'arrange',
                                  child: Text('Arrange categories'),
                                ),
                              const PopupMenuItem(
                                value: 'remove',
                                child: Text('Remove category'),
                              ),
                            ],
                          ),
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                IconButton(
                                  tooltip: 'Import tip or pack',
                                  icon: const TipIcon(Icons.file_open_outlined),
                                  onPressed: busy ? null : () => action(load),
                                ),
                                IconButton(
                                  tooltip: 'Manage tip categories',
                                  icon: const TipIcon(Icons.folder_copy_outlined),
                                  onPressed: busy ? null : manageCategories,
                                ),
                                for (final e in <(String?, String)>[
                                  (null, 'All'),
                                  ('/stars', 'Favorites'),
                                  ('/pins', 'Pinned'),
                                  ('/custom', 'Custom'),
                                  if (shelf.hasExperimental)
                                    (BrushPreferences.experimentalSection, shelf.experimentalLabel),
                                  if (shelf.hasHidden) (BrushPreferences.hiddenSection, 'Hidden'),
                                  ('/recent', 'Recent'),
                                  ('/most', 'Most used'),
                                  ...shelf.categories.keys.map(
                                    (k) => (
                                      BrushPreferences.categorySection(k),
                                      k,
                                    ),
                                  ),
                                ])
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                    ),
                                    child: ChoiceChip(
                                      key: (widget.expanded || _ranked) && group == e.$1
                                          ? _activeSection
                                          : null,
                                      label: Text(e.$2),
                                      selected: group == e.$1,
                                      onSelected: (_) =>
                                          setState(() {
                                            group = e.$1;
                                            widget.position?.section = group;
                                          }),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 3,
                      ),
                      child: TextField(
                        controller: _search,
                        focusNode: _searchFocus,
                        decoration: const InputDecoration(
                          isDense: true,
                          labelText: 'Search tips',
                          prefixIcon: TipIcon(Icons.search),
                        ),
                        onChanged: (value) =>
                            setState(() => query = value.trim().toLowerCase()),
                      ),
                    ),
                    if (group == BrushPreferences.experimentalSection &&
                        !widget.erasing && query.isEmpty)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(spacing: 8, children: [
                          for (final mode in LabMode.values)
                            ActionChip(
                              label: Text('Soft Spray · ${mode.label}'),
                              tooltip: 'Try independently in Tip Lab',
                              onPressed: busy ? null : () => openLab(null, mode),
                            ),
                        ]),
                      ),
                    if (_hidden)
                      for (final entry in widget.builtIns.entries)
                        if (shelf.isHidden(entry.key) && entry.value.toLowerCase().contains(query))
                          ListTile(title: Text(entry.value), trailing: TextButton(
                            onPressed: busy ? null : () => _toggleVisibility(entry.key),
                            child: const Text('Show tip'),
                          )),
                    if (error != null) Text(error!),
                    if (busy) const LinearProgressIndicator(),
                  ],
                ),
                footer: visible.isEmpty && !(_hidden && widget.builtIns.keys.any(shelf.isHidden))
                    ? Center(
                        child: Text(
                          query.isNotEmpty
                              ? 'No matching tips.'
                              : 'No tips in this section.',
                        ),
                      )
                    : null,
                onReorderItem: (from, to) {
                  _moveTip(visible[from].id, visible[to].id);
                },
                itemCount: visible.length,
                itemBuilder: (context, index, wide) {
                  final b = visible[index];
                  final author = authorOf(b);
                  final pixel = shelf.pixelTool(b);
                  final specimen = pixel != null
                      ? _pixelPreview(pixel, height: wide ? 52 : 28)
                      : BrushSpecimen(
                          brush: b,
                          revision: _sampleRevisions[b] ?? 0,
                          color: _ink,
                          height: wide ? 52 : 28,
                          sample: b.pixelMode == null ? _shelfSample : null,
                        );
                  final inline = !wide && MediaQuery.textScalerOf(context).scale(14) <= 18;
                  final tile = ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    horizontalTitleGap: 6,
                    key: ValueKey(b.id),
                    title: LayoutBuilder(builder: (_, bounds) =>
                      inline && bounds.maxWidth >= 200
                        ? Row(children: [
                            Expanded(child: Text(b.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
                            const SizedBox(width: 8),
                            SizedBox(width: 104, child: specimen),
                          ])
                        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(b.name),
                            if (!wide) specimen,
                          ])),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (author.isNotEmpty)
                          Text(
                            author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                    selected: b.id == current.id,
                    onTap: busy ? null : () => Navigator.pop(context, b),
                    leading: IconButton(
                      tooltip: shelf.favorites.contains(b.id)
                          ? 'Remove favorite'
                          : favoritesFull(b)
                          ? 'Favorites full'
                          : 'Favorite tip',
                      icon: TipIcon(
                        shelf.favorites.contains(b.id)
                            ? Icons.star
                            : Icons.star_outline,
                      ),
                      onPressed: busy || favoritesFull(b)
                          ? null
                          : () => action(() async {
                              if (!shelf.favorites.remove(b.id))
                                shelf.favorites.add(b.id);
                            }),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Categories for ${b.name}',
                          icon: const TipIcon(Icons.folder_outlined),
                          onPressed: busy ? null : () => editMembership(b),
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'Options for ${b.name}',
                          enabled: !busy,
                          onSelected: (value) => value == '/visibility'
                              ? _toggleVisibility(b)
                              : value == '/arrange'
                              ? arrangePins()
                              : value == 'lab'
                              ? openLab(b)
                              : value == 'performance'
                              ? testBrush(b)
                              : action(() async {
                                if (value == '/new' || value == '/edit') {
                                  await editTip(b, duplicate: value == '/new');
                                } else if (value == '/delete') {
                                  await delete(b);
                                } else if (value == '/export' ||
                                    value == '/share') {
                                  await export([b], share: value == '/share');
                                }
                              }),
                          itemBuilder: (_) => [
                            labItem,
                            performanceItem,
                            _visibilityItem(b),
                            if (shelf.custom.contains(b.id))
                              const PopupMenuItem(
                                value: '/edit',
                                child: Text('Edit tip'),
                              ),
                            const PopupMenuItem(
                              value: '/new',
                              child: Text('Duplicate and edit'),
                            ),
                            const PopupMenuItem(
                              value: '/share',
                              child: Text('Share tip'),
                            ),
                            const PopupMenuItem(
                              value: '/export',
                              child: Text('Export tip'),
                            ),
                            if (shelf.custom.contains(b.id))
                              const PopupMenuItem(
                                value: '/delete',
                                child: Text('Delete tip'),
                              ),
                            if (shelf.pinnedTips.contains(b) && shelf.pinnedTips.length > 1)
                              const PopupMenuItem(
                                value: '/arrange',
                                child: Text('Arrange pinned tips'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                  if (!wide) return tile;
                  return Card(
                    child: Column(
                      children: [
                        tile,
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: InkWell(
                            onTap: busy
                                ? null
                                : () => Navigator.pop(context, b),
                            child: SizedBox(
                              height: 52,
                              width: double.infinity,
                              child: specimen,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
