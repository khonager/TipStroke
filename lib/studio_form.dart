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
  });
  final String id, label, section;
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
  final scroll = ScrollController();
  final keys = <String, GlobalKey>{};
  final viewport = GlobalKey();
  bool advanced = false, only = false;
  Set<String>? layout;
  double? top(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box
        .localToGlobal(
          Offset.zero,
          ancestor: viewport.currentContext!.findRenderObject(),
        )
        .dy;
  }

  void toggle() {
    GlobalKey? first;
    double? before;
    if (scroll.hasClients && scroll.offset > 0 && !only) {
      for (final f in widget.fields) {
        if (!widget.always.contains(f.id)) continue;
        final key = keys[f.id];
        if (key == null) continue;
        final y = top(key);
        if (y != null && y >= 0 && y < scroll.position.viewportDimension) {
          first = key;
          before = y;
          break;
        }
      }
    }
    setState(() {
      advanced = !advanced;
      only = false;
    });
    if (first != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !scroll.hasClients) return;
        final after = top(first!);
        if (after != null)
          scroll.jumpTo(
            (scroll.offset + after - before!).clamp(
              0,
              scroll.position.maxScrollExtent,
            ),
          );
      });
    } else if (scroll.hasClients) {
      scroll.jumpTo(0);
    }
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
    return Container(
      key: keys.putIfAbsent(f.id, GlobalKey.new),
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: extra
          ? const BoxDecoration(
              border: Border(
                left: BorderSide(width: 3, color: AppAccents.moveBlue),
              ),
            )
          : null,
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
                    if (f.edited) badge('Edited', AppAccents.layerActive),
                  ],
                ),
              ),
              if (f.trailing != null)
                DefaultTextStyle.merge(
                  style: TextStyle(
                    color: f.edited
                        ? AppAccents.layerActive
                        : scheme.onSurfaceVariant,
                  ),
                  child: f.trailing!,
                ),
            ],
          ),
          f.content,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fields = widget.fields
        .where(
          (f) => only
              ? !widget.always.contains(f.id)
              : advanced || widget.always.contains(f.id),
        )
        .toList();
    final edit = layout;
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
                            setState(() => only = !only);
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
          key: viewport,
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
        ),
      ],
    );
  }
}
