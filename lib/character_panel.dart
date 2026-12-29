import 'package:flutter/material.dart';

import 'layer_thumbnail.dart';
import 'sketch.dart';

class CharacterPanel extends StatefulWidget {
  const CharacterPanel({
    super.key,
    required this.doc,
    required this.changed,
    this.cache,
  });
  final Sketch doc;
  final VoidCallback changed;
  final LayerThumbnailCache? cache;
  @override
  State<CharacterPanel> createState() => _CharacterPanelState();
}

class _CharacterPanelState extends State<CharacterPanel> {
  Sketch get doc => widget.doc;
  late String? name =
      doc.characterPart(doc.activeLayer)?.character ??
      doc.characters.firstOrNull;
  String? error;
  static const defaults = ['Head', 'Eyes', 'Mouth', 'Hair', 'Torso', 'Outfit'];
  Iterable<int> get layers => Iterable.generate(doc.layerCount);
  CharacterPart? part(int i) => doc.characterPart(i);
  Set<String> get slots => {
    ...defaults,
    for (final i in layers)
      if (part(i)?.character == name && part(i) != null) part(i)!.slot,
  };

  void refresh() {
    if (!doc.characters.contains(name)) name = doc.characters.firstOrNull;
    setState(() => error = null);
    widget.changed();
  }

  Future<void> add({String? slot, bool copy = false}) async {
    final create = slot == null;
    final available = layers.where(doc.canAssignPart).toList();
    final result = await showDialog<({CharacterPart part, int? source})>(
      context: context,
      builder: (_) => _PartDialog(
        doc: doc,
        existing: create ? null : name,
        slot: slot ?? 'Head',
        copy: copy,
        available: available,
      ),
    );
    if (!mounted || result == null) return;
    final p = result.part;
    final source = result.source;
    final done = copy
        ? doc.copyCharacter(name!, p.character)
        : source == null
        ? doc.drawPart(p)
        : doc.assignPart(source, p);
    if (!done) {
      setState(
        () => error = copy
            ? 'Check the layer limit and remove clips or references before copying.'
            : 'Choose an unlocked paint layer or free a layer.',
      );
      return;
    }
    name = p.character;
    if (source != null && !copy) doc.selectLayer(source);
    if (!copy && source == null) doc.tool = DrawingTool.pen;
    refresh();
    if (!copy && source == null) Navigator.pop(context);
  }

  void pose(Set<String>? group) {
    final hidden = doc.prepareCharacterPose(name!, slots: group);
    if (hidden == null) {
      setState(
        () => error = 'Show a painted choice and unlock all its layers, including hidden choices and alpha locks.',
      );
      return;
    }
    Navigator.pop(context, hidden);
  }

  String? managing;

  void manage(int index, {required bool detach}) {
    if (doc.isLayerLocked(index)) {
      setState(() => error = 'Unlock this layer in Layers first.');
      return;
    }
    if (detach) {
      doc.assignPart(index, null);
      refresh();
    } else {
      final p = part(index)!;
      doc.choosePart(p.character, p.slot, p.choice);
      doc.selectLayer(index);
      doc.tool = DrawingTool.pen;
      refresh();
      Navigator.pop(context);
    }
  }

  Widget choice(String slot, String? label, List<int> indices) {
    final selected = label == null
        ? indices.every((i) => !doc.isLayerVisible(i))
        : indices.every(doc.isLayerVisible);
    return ChoiceChip(
      selected: selected,
      showCheckmark: true,
      selectedColor: Theme.of(context).colorScheme.primaryContainer,
      side: selected
          ? BorderSide(color: Theme.of(context).colorScheme.primary, width: 1.5)
          : null,
      avatar: label == null
          ? null
          : LayerArtworkThumbnail(
              doc: doc,
              index: indices.last,
              size: 24,
              cache: widget.cache,
            ),
      label: Text(label ?? 'None', overflow: TextOverflow.ellipsis),
      onSelected: (_) {
        if (doc.choosePart(name!, slot, label)) refresh();
      },
    );
  }

  Widget row(String slot) {
    final ids = layers
        .where((i) => part(i)?.character == name && part(i)?.slot == slot)
        .toList();
    final options = {for (final i in ids) part(i)!.choice};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                slot,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ),
            if (ids.isNotEmpty)
              IconButton(
                tooltip: managing == slot
                    ? 'Done managing $slot'
                    : 'Manage $slot',
                icon: Icon(managing == slot ? Icons.check : Icons.more_horiz),
                onPressed: () => setState(() {
                  managing = managing == slot ? null : slot;
                }),
              ),
            IconButton(
              tooltip: 'Add $slot',
              icon: const Icon(Icons.add),
              onPressed: () => add(slot: slot),
            ),
          ],
        ),
        if (ids.isNotEmpty && managing == slot) ...[
          TextButton.icon(
            onPressed: () => pose({slot}),
            icon: const Icon(Icons.open_with),
            label: Text('Position all $slot choices'),
          ),
          for (final i in ids)
            Row(
              children: [
                LayerArtworkThumbnail(
                  doc: doc,
                  index: i,
                  size: 32,
                  cache: widget.cache,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${part(i)!.choice} · ${doc.layerName(i)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'Draw on this layer',
                  onPressed: () => manage(i, detach: false),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: 'Detach and keep layer',
                  onPressed: () => manage(i, detach: true),
                  icon: const Icon(Icons.link_off),
                ),
              ],
            ),
        ] else if (ids.isNotEmpty)
          Wrap(
            spacing: 6,
            children: [
              choice(slot, null, ids),
              for (final opt in options)
                choice(
                  slot,
                  opt,
                  ids.where((i) => part(i)!.choice == opt).toList(),
                ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 14),
        child: Row(
          children: [
            Expanded(
              child: name == null
                  ? const Text(
                      'Character creator',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    )
                  : DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: name,
                        isExpanded: true,
                        items: [
                          for (final n in doc.characters)
                            DropdownMenuItem(
                              value: n,
                              child: Text(n, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) => setState(() {
                          name = v;
                          managing = null;
                          error = null;
                        }),
                      ),
                    ),
            ),
            if (name != null) ...[
              IconButton(
                tooltip: 'New character',
                onPressed: () => add(),
                icon: const Icon(Icons.person_add_alt),
              ),
              IconButton(
                tooltip: 'Copy character',
                onPressed: () => add(copy: true),
                icon: const Icon(Icons.copy),
              ),
            ],
            IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
      const Divider(height: 1),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 10, 12),
          children: [
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (name == null) ...[
              const SizedBox(height: 12),
              const Icon(Icons.face_outlined, size: 42),
              const SizedBox(height: 16),
              const Text(
                'Draw a head or use a paint layer you already have. Add eyes, mouths and outfits on separate layers, right where they belong.',
                style: TextStyle(height: 1.5),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => add(),
                icon: const Icon(Icons.add),
                label: const Text('New character'),
              ),
            ] else ...[
              Wrap(
                spacing: 6,
                children: [
                  TextButton.icon(
                    onPressed: () => pose(null),
                    icon: const Icon(Icons.open_with),
                    label: const Text('Pose all'),
                  ),
                  TextButton(
                    onPressed: () => pose({'Head', 'Eyes', 'Mouth', 'Hair'}),
                    child: const Text('Pose head'),
                  ),
                  TextButton(
                    onPressed: () => pose({'Torso', 'Outfit'}),
                    child: const Text('Pose body'),
                  ),
                ],
              ),
              for (final slot in slots) row(slot),
              TextButton.icon(
                onPressed: () => add(slot: ''),
                icon: const Icon(Icons.add),
                label: const Text('Custom slot'),
              ),
              const Text(
                'Pose moves hidden choices too. Use Layers to change the stacking order.',
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

class _PartDialog extends StatefulWidget {
  const _PartDialog({
    required this.doc,
    required this.existing,
    required this.slot,
    required this.available,
    required this.copy,
  });
  final Sketch doc;
  final String? existing;
  final String slot;
  final List<int> available;
  final bool copy;
  @override
  State<_PartDialog> createState() => _PartDialogState();
}

class _PartDialogState extends State<_PartDialog> {
  late String name = widget.existing ?? '', slot = widget.slot;
  late String label = widget.existing == null ? 'Base' : '';
  late int source =
      widget.existing == null &&
          widget.available.contains(widget.doc.activeLayer)
      ? widget.doc.activeLayer
      : -1;
  @override
  Widget build(BuildContext context) {
    final duplicate =
        widget.existing == null && widget.doc.characters.contains(name);
    final valid =
        name.isNotEmpty && !duplicate && slot.isNotEmpty && label.isNotEmpty;
    final grouped =
        widget.existing != null &&
        List.generate(
          widget.doc.layerCount,
          widget.doc.characterPart,
        ).contains((character: name, slot: slot, choice: label));
    return AlertDialog(
      title: Text(
        widget.copy
            ? 'Copy character'
            : widget.existing == null
            ? 'New character'
            : widget.slot.isEmpty
            ? 'New slot'
            : 'Add ${widget.slot}',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.existing == null)
              TextField(
                autofocus: true,
                maxLength: 80,
                decoration: InputDecoration(
                  labelText: 'Character name',
                  errorText: duplicate ? 'Name already in use' : null,
                ),
                onChanged: (v) => setState(() => name = v.trim()),
              ),
            if (!widget.copy) ...[
              if (widget.slot.isEmpty)
                TextField(
                  maxLength: 80,
                  decoration: const InputDecoration(labelText: 'Slot name'),
                  onChanged: (v) => setState(() => slot = v.trim()),
                ),
              DropdownButtonFormField<int>(
                initialValue: source,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: widget.existing == null ? 'Head' : 'Artwork',
                ),
                items: [
                  const DropdownMenuItem(
                    value: -1,
                    child: Text('Draw on a new layer'),
                  ),
                  for (final i in widget.available)
                    DropdownMenuItem(
                      value: i,
                      child: Text(
                        '${i + 1} · ${widget.doc.layerName(i)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => source = v!),
              ),
              if (widget.existing != null)
                TextField(
                  maxLength: 80,
                  autofocus: widget.slot.isNotEmpty,
                  decoration: const InputDecoration(
                    labelText: 'Choice name',
                    hintText: 'Open, closed, smile…',
                  ),
                  onChanged: (v) => setState(() => label = v.trim()),
                ),
              if (grouped)
                const Text(
                  'This layer will switch together with the existing choice.',
                ),
            ] else
              const Text(
                'The copy starts in the same position. Use Pose all to move it.',
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: valid
              ? () => Navigator.pop(context, (
                  part: (character: name, slot: slot, choice: label),
                  source: source < 0 ? null : source as int?,
                ))
              : null,
          child: Text(
            widget.copy
                ? 'Copy'
                : source < 0
                ? 'Draw'
                : 'Assign',
          ),
        ),
      ],
    );
  }
}
