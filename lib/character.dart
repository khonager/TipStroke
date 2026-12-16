part of 'sketch.dart';

/// Parts share the canvas coordinate system. Layers with the same triple
/// form one choice, even when some sit behind and others above the body.
typedef CharacterPart = ({String character, String slot, String choice});

bool _validLabel(String s) => s.trim().isNotEmpty && s.length <= 80;

CharacterPart? _readPart(Object? raw) {
  if (raw == null) return null;
  if (raw case [String character, String slot, String choice]
      when [character, slot, choice].every(_validLabel)) {
    return (character: character, slot: slot, choice: choice);
  }
  throw const FormatException('Invalid character part');
}

extension CharacterEditor on Sketch {
  CharacterPart? characterPart(int index) => _layers[index].part;
  Set<String> get characters => {
    for (final l in _layers)
      if (l.part case final p?) p.character,
  };

  bool canAssignPart(int index) {
    final l = _layers[index];
    return !l.locked &&
        !l.reference &&
        l.photo == null &&
        l.filter == null &&
        l.colorize == null &&
        l.part == null;
  }

  bool assignPart(int index, CharacterPart? part) {
    if (!_validLayer(index) || _layers[index].locked) return false;
    final layer = _layers[index];
    if (part == null) {
      return _changeLayer<CharacterPart?>(
        index,
        null,
        (l) => l.part,
        (l, v) => l.part = v,
      );
    }
    if (!canAssignPart(index) ||
        ![part.character, part.slot, part.choice].every(_validLabel))
      return false;
    return _swapChoice(part.character, part.slot, part.choice, attach: layer);
  }

  bool choosePart(String character, String slot, String? choice) =>
      _swapChoice(character, slot, choice);

  bool _swapChoice(
    String character,
    String slot,
    String? choice, {
    _Layer? attach,
  }) {
    final members = _layers
        .where((l) => l.part?.character == character && l.part?.slot == slot)
        .toList();
    if (attach == null &&
        choice != null &&
        !members.any((l) => l.part!.choice == choice))
      return false;
    final changes = <_Layer, bool>{
      for (final l in members)
        if (l.visible != (l.part!.choice == choice))
          l: l.part!.choice == choice,
      if (attach != null) attach: true,
    };
    if (changes.isEmpty) return false;
    cancel();
    selection = null;
    CharacterPart? next = attach == null
        ? null
        : (character: character, slot: slot, choice: choice!);
    void swap() {
      if (attach != null) {
        final old = attach.part;
        attach.part = next;
        next = old;
      }
      for (final layer in changes.keys.toList()) {
        final old = layer.visible;
        layer.visible = changes[layer]!;
        changes[layer] = old;
        _touchLayerAppearance(layer);
      }
      final current = _layers[_active];
      if (!current.visible && changes.containsKey(current)) {
        final nextLayer =
            changes.keys.where((l) => l.visible).firstOrNull ??
            _layers
                .where((l) => l.part?.character == character && l.visible)
                .firstOrNull;
        if (nextLayer != null) {
          _active = _layers.indexOf(nextLayer);
          _additionalLayers.clear();
        }
      }
    }

    swap();
    _remember(1, swap);
    return true;
  }

  bool drawPart(CharacterPart part) {
    if (layerCount >= Sketch.maxLayers ||
        ![part.character, part.slot, part.choice].every(_validLabel))
      return false;
    final others = _layers
        .where(
          (l) =>
              l.part?.character == part.character && l.part?.slot == part.slot,
        )
        .toList();
    final toggle = others.where((l) => l.visible != (l.part == part)).toList();
    final layer = _Layer(name: '${part.slot} · ${part.choice}')..part = part;
    final anchor =
        others.lastOrNull ??
        _layers.lastWhere(
          (l) => l.part?.character == part.character,
          orElse: () => _layers[_active],
        );
    layer.groupId = anchor.groupId;
    return _insertLayers(
      [layer],
      _layers.indexOf(anchor) + 1,
      0,
      onToggle: (added) {
        for (final l in toggle) {
          l.visible = !l.visible;
          _touchLayerAppearance(l);
        }
      },
    );
  }

  /// Independent cast member. Committed tile buffers stay shared until edited.
  bool copyCharacter(String from, String name) {
    if (!_validLabel(name) || characters.contains(name)) return false;
    final originals = _layers.where((l) => l.part?.character == from).toList();
    if (originals.isEmpty ||
        originals.length + layerCount > Sketch.maxLayers ||
        originals.any(
          (l) =>
              l.photo != null ||
              l.filter != null ||
              l.colorize != null ||
              l.clipSourceId != null ||
              l.reference,
        ))
      return false;
    cancel();
    final copies = <_Layer>[];
    for (final source in originals) {
      final p = source.part!;
      final copy = _Layer()
        ..restoreMetadata(source.metadata())
        ..id = ''
        ..groupId = null
        ..part = (character: name, slot: p.slot, choice: p.choice);
      if (source.backgroundTiles case final tiles?)
        copy.backgroundTiles = CelTiles.snapshotOf(tiles);
      for (final e in source.cels.entries) {
        copy.cels[e.key] = CelTiles.snapshotOf(e.value);
      }
      copies.add(copy);
    }
    return _insertLayers(
      copies,
      layerCount,
      math.max(0, copies.indexWhere((l) => l.visible)),
      onToggle: (added) {
        if (added) _additionalLayers.clear();
      },
    );
  }

  /// Preview visible layers only. Include hidden alternatives in the bounds
  /// and in the final raster transform, never in ordinary paint operations.
  Set<String>? prepareCharacterPose(String name, {Set<String>? slots}) {
    final parts = _layers
        .where(
          (l) =>
              l.part?.character == name &&
              (slots == null || slots.contains(l.part!.slot)),
        )
        .toList();
    final primary = parts.where((l) => l.visible).firstOrNull;
    if (primary == null ||
        parts.any(
          (l) =>
              l.locked ||
              l.alphaLocked ||
              l.photo != null ||
              l.filter != null ||
              l.colorize != null ||
              (!mediaDrawingActive && l.backgroundTiles == null),
        ))
      return null;
    final old = _active, previous = _additionalLayers.toList();
    cancel();
    _active = _layers.indexOf(primary);
    _additionalLayers
      ..clear()
      ..addAll(parts.where((l) => l != primary));
    final bounds = paintedSelection();
    if (bounds == null) {
      _active = old;
      _additionalLayers
        ..clear()
        ..addAll(previous);
      return null;
    }
    _additionalLayers.removeWhere((l) => !l.visible);
    region = bounds;
    return {
      for (final l in parts)
        if (!l.visible) l.id,
    };
  }
}
