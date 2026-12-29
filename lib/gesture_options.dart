import 'dart:ui';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;

enum FingerDrag {
  draw('Draw'),
  navigate('Navigate canvas'),
  smudge('Smudge'),
  pick('Pick color'),
  undo('Undo'),
  redo('Redo'),
  disabled('Disabled');

  const FingerDrag(this.label);
  final String label;
}

enum PenEnd {
  erase('Temporary eraser'),
  draw('Use the selected tool'),
  disabled('Ignore contact');

  const PenEnd(this.label);
  final String label;
}

enum PenShortcut {
  none('Disabled'),
  undo('Undo'),
  redo('Redo'),
  pick('Pick color'),
  eraser('Switch tip / eraser'),
  nextTip('Next pinned tip'),
  tipControls('Show / hide tip sliders'),
  layerPicker('Pick layer');

  const PenShortcut(this.label);
  final String label;
}

class GestureOptions {
  static const snapAngles = [5, 15, 30, 45, 90];
  bool focusedDrawing = defaultTargetPlatform != TargetPlatform.linux &&
      defaultTargetPlatform != TargetPlatform.macOS;
  bool imageSnapping = false;
  bool systemPencilActions = true;
  int imageSnapAngle = 15;
  double imageSnapStrength = .5;
  FingerDrag drag = FingerDrag.draw;
  PenShortcut hold = PenShortcut.pick,
      two = PenShortcut.undo,
      three = PenShortcut.redo,
      primary = PenShortcut.eraser,
      secondary = PenShortcut.undo;
  PenEnd penEnd = PenEnd.erase;
  final tabletButtons = <String, PenShortcut>{};
  int holdMs = 420, fillAnimationMs = 500;
  // Keep the persisted duration compatible with existing and native settings.
  // Keep the slow half reciprocal. Above the default, each step removes
  // 10 ms until the reveal is fully disabled at the right endpoint.
  double get fillSpeed => fillAnimationMs <= 500
      ? 1 - fillAnimationMs / 1000
      : 250 / fillAnimationMs;
  set fillSpeed(double speed) {
    final v = speed.clamp(.01, 1.0);
    fillAnimationMs = (v >= .5 ? (1 - v) * 1000 : 250 / v).round();
  }

  double smudge = .45;
  bool returnOnEmptyErase = true;
  bool oneStrokeEraser = false;
  bool rotateInApp = false;
  bool rejectPalm = true, hover = true, rotationLocked = false;
  Map<String, dynamic> toJson() => {
    'focusedDrawing': focusedDrawing,
    'imageSnapping': imageSnapping,
    'imageSnapAngle': imageSnapAngle,
    'imageSnapStrength': imageSnapStrength,
    'drag': drag.name,
    'hold': hold.name,
    'two': two.name,
    'three': three.name,
    if (tabletButtons.isNotEmpty)
      'tabletButtons': tabletButtons.map((key, action) => MapEntry(key, action.name)),
    'systemPencilActions': systemPencilActions,
    'primary': primary.name,
    'secondary': secondary.name,
    if (penEnd != PenEnd.erase) 'penEnd': penEnd.name,
    'holdMs': holdMs,
    'fillAnimationMs': fillAnimationMs,
    'smudge': smudge,
    'rotateInApp': rotateInApp,
    'rotationLocked': rotationLocked,
    'rejectPalm': rejectPalm,
    'returnOnEmptyErase': returnOnEmptyErase,
    'oneStrokeEraser': oneStrokeEraser,
    'hover': hover,
  };
  void restore(Map<String, dynamic> json) {
    T readEnum<T extends Enum>(List<T> values, String key, T fallback) =>
        values.where((v) => v.name == json[key]).firstOrNull ?? fallback;
    if (json['focusedDrawing'] case final bool v) focusedDrawing = v;
    if (json['imageSnapping'] case final bool v) imageSnapping = v;
    if (json['imageSnapAngle'] case final int v when snapAngles.contains(v))
      imageSnapAngle = v;
    if (json['imageSnapStrength'] case final num v when v.isFinite)
      imageSnapStrength = v.toDouble().clamp(0, 1);
    drag = readEnum(FingerDrag.values, 'drag', drag);
    hold = readEnum(PenShortcut.values, 'hold', hold);
    two = readEnum(PenShortcut.values, 'two', two);
    three = readEnum(PenShortcut.values, 'three', three);
    if (json['systemPencilActions'] case final bool v) systemPencilActions = v;
    // Legacy settings are applied as partial updates after the saved bindings.
    if (json.containsKey('tabletButtons')) tabletButtons.clear();
    if (json['tabletButtons'] case final Map bindings) {
      for (final entry in bindings.entries) {
        final key = entry.key;
        final action = PenShortcut.values.where((item) => item.name == entry.value).firstOrNull;
        if (key is String && action != null && action != PenShortcut.none) tabletButtons[key] = action;
      }
    }
    primary = readEnum(PenShortcut.values, 'primary', primary);
    secondary = readEnum(PenShortcut.values, 'secondary', secondary);
    penEnd = readEnum(PenEnd.values, 'penEnd', penEnd);
    if (json['holdMs'] case final int v) holdMs = v.clamp(150, 1500);
    if (json['fillAnimationMs'] case final int v) {
      fillAnimationMs = v.clamp(0, 25000);
    }
    if (json['smudge'] case final num v) smudge = v.toDouble().clamp(0, 1);
    if (json['rotateInApp'] case final bool v) rotateInApp = v;
    if (json['rotationLocked'] case final bool v) rotationLocked = v;
    if (json['rejectPalm'] case final bool v) rejectPalm = v;
    if (json['returnOnEmptyErase'] case final bool v) returnOnEmptyErase = v;
    if (json['oneStrokeEraser'] case final bool v) oneStrokeEraser = v;
    if (json['hover'] case final bool v) hover = v;
  }
}

/// A multi-finger tap is recognized only after every finger lifts, without a pan.
class TouchChord {
  final startPositions = <int, Offset>{};
  final _down = <int>{};
  int peak = 0;
  Duration first = Duration.zero;
  bool moved = false;
  void clear() {
    startPositions.clear();
    _down.clear();
    peak = 0;
    moved = false;
  }

  void down(int id, Offset p, Duration time) {
    if (_down.isEmpty) {
      clear();
      first = time;
    }
    startPositions[id] = p;
    _down.add(id);
    if (_down.length > peak) peak = _down.length;
  }

  void move(int id, Offset p) {
    final start = startPositions[id];
    if (start != null && (start - p).distance > 8) moved = true;
  }

  int up(int id, Duration time, {bool cancelled = false}) {
    if (!_down.remove(id)) return 0;
    if (cancelled) moved = true;
    if (_down.isNotEmpty) return 0;
    final result = !moved && time - first <= const Duration(milliseconds: 350)
        ? peak
        : 0;
    clear();
    return result;
  }
}
