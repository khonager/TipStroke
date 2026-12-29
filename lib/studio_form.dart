import 'package:flutter/material.dart';

import 'app_accents.dart';
import 'studio_controls.dart';
import 'tip_icon.dart';

class StudioField {
  const StudioField(
    this.id,
    this.label,
    this.content, {
    this.trailing,
    this.edited = false,
    this.section = '',
    this.group = '',
    this.value,
  });
  final String id, label, section, group;
  final Object? value;
  final Widget content;
  final Widget? trailing;
  final bool edited;
}

/// Expanding inserts controls into the same list. Keep the first visible
/// setting stationary when controls are inserted above it.
class StudioForm extends StatefulWidget {
  const StudioForm({
    super.key,
    required this.fields,
    required this.always,
    required this.onLayout,
    required this.leading,
    required this.footer,
  });
  final List<StudioField> fields;
  final List<Widget> leading, footer;
  final Set<String> always;
  final ValueChanged<Set<String>> onLayout;

  @override
  State<StudioForm> createState() => _StudioFormState();
}

class _StudioFormState extends State<StudioForm> {
  final scroll = _StudioScroll();
  final keys = <String, GlobalKey>{};
  final content = GlobalKey();
  bool advanced = false, only = false;
  Set<String>? layout;
  String? pressed, source;
  _ControlChanges? changes;

  // Measure relative to the settings column so this also works when the
  // tablet is rotated, or an entire section above the control disappears.
  double? top(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    final list = content.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || list == null)
      return null;
    return box.localToGlobal(Offset.zero, ancestor: list).dy;
  }

  void anchor(Iterable<String> ids) {
    if (!scroll.hasClients || !scroll.position.hasContentDimensions) return;
    for (final id in ids) {
      final key = keys[id];
      if (key == null) continue;
      final y = top(key);
      if (y == null) continue;
      final dy = y - scroll.offset;
      final height =
          (key.currentContext!.findRenderObject() as RenderBox).size.height;
      if (dy + height < 0 || dy >= scroll.position.viewportDimension) continue;
      scroll.anchor = () {
        final next = top(key);
        return next == null ? null : next - dy;
      };
      return;
    }
  }

  bool visible(StudioField f) => only
      ? !widget.always.contains(f.id)
      : advanced || widget.always.contains(f.id);

  @override
  void didUpdateWidget(StudioForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (layout != null) return;
    final old = {for (final f in oldWidget.fields.where(visible)) f.id: f};
    final next = {for (final f in widget.fields.where(visible)) f.id: f};
    final delta = _ControlChanges(old, next);
    if (delta.isEmpty) return;
    final trigger = delta.changed.containsKey(pressed)
        ? pressed
        : delta.changed.keys.firstOrNull;
    final structural =
        delta.added.isNotEmpty ||
        delta.hidden.isNotEmpty ||
        delta.changed.keys.any((id) => old[id]!.label != next[id]!.label);
    if (!structural && delta.changed.length == 1) {
      if (trigger == source) changes = null;
      return;
    }
    anchor([
      if (trigger != null) trigger,
      for (final id in old.keys)
        if (next.containsKey(id)) id,
    ]);
    if (structural || trigger == pressed) {
      source = trigger;
      delta.changed.remove(source);
      changes = delta.isEmpty || source == null ? null : delta;
    }
  }

  void toggle() {
    if (scroll.hasClients && scroll.offset > 0 && !only) {
      anchor(widget.fields.map((f) => f.id).where(widget.always.contains));
    } else if (scroll.hasClients) {
      scroll.jumpTo(0);
    }
    setState(() {
      advanced = !advanced;
      only = false;
      changes = null;
    });
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Widget badge(String label, Color c) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(5),
      color: c.withValues(alpha: .14),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      child: Text(
        label,
        style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 11),
      ),
    ),
  );
  Widget field(StudioField f, bool extra) {
    final scheme = Theme.of(context).colorScheme;
    final added = changes?.added.containsKey(f.id) == true;
    final changed = changes?.changed.containsKey(f.id) == true;
    final anchorKey = keys.putIfAbsent(f.id, GlobalKey.new);
    final isToggle = f.trailing is Switch;
    return Listener(
      key: ValueKey('field-${f.id}'),
      onPointerDown: (_) => pressed = f.id,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: added || changed
              ? AppAccents.moveBlue.withValues(alpha: .075)
              : null,
          border: extra
              ? const Border(
                  left: BorderSide(width: 3, color: AppAccents.moveBlue),
                )
              : null,
        ),
        padding: EdgeInsets.only(left: extra ? 9 : 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        f.label,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      if (extra) badge('Advanced', AppAccents.moveBlue),
                      if (added || changed)
                        badge(added ? 'Added' : 'Changed', AppAccents.moveBlue),
                      if (f.edited) badge('Edited', AppAccents.layerActive),
                    ],
                  ),
                ),
                if (f.trailing != null)
                  DefaultTextStyle.merge(
                    key: isToggle ? anchorKey : null,
                    style: TextStyle(
                      color: f.edited
                          ? AppAccents.layerActive
                          : scheme.onSurfaceVariant,
                    ),
                    child: f.trailing!,
                  ),
              ],
            ),
            KeyedSubtree(key: isToggle ? null : anchorKey, child: f.content),
            if (f.id == source && changes != null)
              _ChangeNotice(key: ObjectKey(changes), changes: changes!),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fields = widget.fields.where(visible).toList();
    final edit = layout;
    final theme = Theme.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: edit != null
              ? Row(
                  children: [
                    TextButton(
                      onPressed: () => setState(() => layout = null),
                      child: const Text('Cancel'),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: () =>
                            setState(() => layout = Set.of(studioDefaults)),
                        child: const Text('Defaults'),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        widget.onLayout(edit);
                        setState(() {
                          layout = null;
                          only = false;
                          if (edit.isEmpty) advanced = true;
                        });
                      },
                      child: const Text('Apply'),
                    ),
                  ],
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: InkWell(
                        onTap: toggle,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch(
                              key: const ValueKey('studio-advanced'),
                              activeTrackColor: AppAccents.moveBlue,
                              activeThumbColor: scheme.surface,
                              value: advanced,
                              onChanged: (_) => toggle(),
                            ),
                            const Flexible(
                              child: Text(
                                'Advanced',
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (advanced)
                      Flexible(
                        child: TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: only
                                ? scheme.surface
                                : AppAccents.moveBlue,
                            backgroundColor: only ? AppAccents.moveBlue : null,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            side: const BorderSide(color: AppAccents.moveBlue),
                            minimumSize: const Size(0, 34),
                          ),
                          onPressed: () {
                            setState(() {
                              only = !only;
                              changes = null;
                            });
                            if (scroll.hasClients) scroll.jumpTo(0);
                          },
                          child: Semantics(
                            selected: only,
                            child: const Text(
                              'Advanced only',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ),
                    if (!advanced &&
                        MediaQuery.textScalerOf(context).scale(14) <= 17 &&
                        MediaQuery.sizeOf(context).width >= 350)
                      TextButton.icon(
                        icon: const TipIcon(Icons.tune, size: 18),
                        onPressed: () =>
                            setState(() => layout = Set.of(widget.always)),
                        label: const Text('Edit controls'),
                      )
                    else
                      IconButton(
                        tooltip: 'Edit controls',
                        onPressed: () =>
                            setState(() => layout = Set.of(widget.always)),
                        icon: const TipIcon(Icons.tune),
                      ),
                  ],
                ),
        ),
        const Divider(height: 1),
        Expanded(
          child: edit != null
              ? ListView(
                  key: const ValueKey('layout'),
                  children: [
                    const Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        'Keep checked controls visible when Advanced is off.',
                      ),
                    ),
                    for (final f in widget.fields)
                      CheckboxListTile(
                        key: ValueKey('show-${f.id}'),
                        title: Text(f.label),
                        subtitle: f.group.isEmpty ? null : Text(f.group),
                        value: edit.contains(f.id),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            edit.add(f.id);
                          } else {
                            edit.remove(f.id);
                          }
                        }),
                      ),
                  ],
                )
              : ListView(
                  key: const PageStorageKey('studio-settings'),
                  controller: scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(6, 8, 16, 28),
                  // Keep all bounded setting rows laid out. A lazy list can
                  // evict the touched row before the offset can be corrected.
                  children: [
                    Column(
                      key: content,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!only)
                          for (final child in widget.leading)
                            Padding(
                              padding: const EdgeInsets.only(left: 12),
                              child: child,
                            ),
                        for (final (i, f) in fields.indexed) ...[
                          if (advanced &&
                              f.section.isNotEmpty &&
                              (i == 0 || fields[i - 1].section != f.section))
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 14, 0, 6),
                              child: Text(
                                f.section,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ),
                          if (advanced &&
                              f.group.isNotEmpty &&
                              (i == 0 || fields[i - 1].group != f.group))
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 8, 0, 2),
                              child: Row(
                                children: [
                                  const TipIcon(
                                    Icons.subdirectory_arrow_right,
                                    size: 15,
                                    color: AppAccents.moveBlue,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      f.group,
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            color: AppAccents.moveBlue,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          field(f, !widget.always.contains(f.id)),
                        ],
                        if (fields.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(18),
                            child: Text(
                              'No controls in this view. Use Edit controls to change the list.',
                            ),
                          ),
                        if (!only) ...widget.footer,
                      ],
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

// Resolve the anchor during viewport layout, before painting a frame at
// the previous offset. Post-frame jumpTo causes a visible one-frame flash.
class _StudioScroll extends ScrollController {
  double? Function()? anchor;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _SettingsPosition(
    this,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

class _SettingsPosition extends ScrollPositionWithSingleContext {
  _SettingsPosition(
    this.controller, {
    required super.physics,
    required super.context,
    super.oldPosition,
  });
  final _StudioScroll controller;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final next = controller.anchor?.call();
    controller.anchor = null;
    if (next != null) {
      final target = next.clamp(minScrollExtent, maxScrollExtent);
      if ((target - pixels).abs() > .01) {
        correctPixels(target);
        return false;
      }
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}

class _ControlChanges {
  // Keep the labels only. The previous fields include closures and images
  // which should be released when their controls leave the list.
  final added = <String, String>{},
      hidden = <String, String>{},
      changed = <String, String>{};
  _ControlChanges(Map<String, StudioField> old, Map<String, StudioField> next) {
    for (final field in next.values) {
      final before = old[field.id];
      if (before == null) {
        added[field.id] = field.label;
      } else if (before.label != field.label) {
        changed[field.id] = '${before.label} → ${field.label}';
      } else if (before.value != field.value) {
        changed[field.id] = field.label;
      }
    }
    for (final field in old.values) {
      if (!next.containsKey(field.id)) hidden[field.id] = field.label;
    }
  }
  bool get isEmpty => added.isEmpty && hidden.isEmpty && changed.isEmpty;
}

class _ChangeNotice extends StatefulWidget {
  const _ChangeNotice({super.key, required this.changes});
  final _ControlChanges changes;
  @override
  State<_ChangeNotice> createState() => _ChangeNoticeState();
}

class _ChangeNoticeState extends State<_ChangeNotice> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final diff = widget.changes;
    final names = <String, Iterable<String>>{
      if (diff.added.isNotEmpty) 'Added': diff.added.values,
      if (diff.hidden.isNotEmpty) 'Hidden': diff.hidden.values,
      if (diff.changed.isNotEmpty) 'Changed': diff.changed.values,
    };
    final counts = names.entries
        .map((e) => '${e.value.length} ${e.key.toLowerCase()}')
        .join(' · ');
    final theme = Theme.of(context).textTheme;
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      alignment: Alignment.topLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            expanded: expanded,
            child: TextButton(
              key: const ValueKey('studio-changes'),
              onPressed: () => setState(() => expanded = !expanded),
              style: TextButton.styleFrom(
                foregroundColor: AppAccents.moveBlue,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              child: Row(
                children: [
                  Flexible(child: Text(counts, textAlign: TextAlign.left)),
                  TipIcon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            for (final e in names.entries) ...[
              Text(
                e.key,
                style: theme.labelMedium?.copyWith(color: AppAccents.moveBlue),
              ),
              Text(e.value.join(' · '), style: theme.bodySmall),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }
}
