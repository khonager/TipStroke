import 'package:flutter/services.dart';

/// The mobile hosts only identify system pen gestures and ambiguous hardware
/// key sources. Actions, tool state and motion/key deduplication live in Dart.
class StylusHost {
  static const channel = MethodChannel('dev.tipstroke/stylus');
  static StylusHost? _owner;
  StylusHost(this.onShortcut, {
    this.useSystemPencilActions,
    this.onHoverExit,
    this.onHoverAlive,
    this.onWindowModeChanged,
  });
  final void Function()? onHoverExit, onHoverAlive, onWindowModeChanged;
  final bool Function()? useSystemPencilActions;
  final void Function(String, int?) onShortcut;

  void setActive(bool active) {
    if (active == identical(_owner, this)) return;
    if (active) {
      _owner = this;
      channel.setMethodCallHandler(_shortcut);
    } else {
      // A late platform event while a dialog is open must be discarded.
      // Removing the handler could buffer it and replay it on the next editor.
      _owner = null;
      _sizeRail = false;
    }
    _enable(active);
    if (active && _handles.isNotEmpty) _sendHandles();
  }

  final _handles = <Object?, Rect>{};
  void setPreviewHandle(Rect? pixels, {Object? owner}) {
    if (_handles[owner] == pixels) return;
    if (pixels == null) {
      _handles.remove(owner);
    } else {
      _handles[owner] = pixels;
    }
    if (identical(_owner, this)) _sendHandles();
  }

  Future<void> _sendHandles() async {
    try {
      await channel.invokeMethod<void>('setPreviewHandle', _handles.isEmpty ? null : [
        for (final pixels in _handles.values) ...[
          pixels.left.floor(), pixels.top.floor(),
          pixels.right.ceil(), pixels.bottom.ceil(),
        ],
      ]);
    } on MissingPluginException {
      // Only Android supports per-view Back gesture exclusions.
    }
  }

  bool _sizeRail = false;
  Future<void> setSizeRailVisible(bool visible) async {
    if (!identical(_owner, this) || visible == _sizeRail) return;
    _sizeRail = visible;
    try {
      await channel.invokeMethod<void>('setSizeRailVisible', visible);
    } on MissingPluginException {
      // Only the Android host routes volume keys for this rail.
    }
  }

  static Future<void> _shortcut(MethodCall call) async {
    final owner = _owner;
    if (owner == null) return;
    if (call.method == 'windowModeChanged') {
      owner.onWindowModeChanged?.call();
      return;
    }
    if (call.method == 'hoverAlive') {
      owner.onHoverAlive?.call();
      return;
    }
    if (call.method == 'hoverExit') {
      owner.onHoverExit?.call();
      return;
    }
    final data = call.arguments;
    if (call.method == 'pencilTap' || call.method == 'pencilSqueeze') {
      if (data is! String) return;
      final button = call.method == 'pencilTap' ? 'primary' : 'secondary';
      owner.onShortcut(owner.useSystemPencilActions?.call() == false ? button : data, null);
      return;
    }
    if (call.method != 'shortcut') return;
    if (data is String) {
      owner.onShortcut(data, null);
    } else if (data is Map &&
        data['action'] is String &&
        data['timeMs'] is int) {
      owner.onShortcut(data['action'] as String, data['timeMs'] as int);
    }
  }

  static Future<void> _enable(bool enabled) async {
    try {
      await channel.invokeMethod<void>('setEditorActive', enabled);
    } on MissingPluginException {
      // Pointer motion and tilt remain available on hosts without system pen gestures.
    }
  }

  static Future<bool> hasWindowHandle() async {
    try {
      return await channel.invokeMethod<bool>('hasWindowHandle') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  // The drawing page keeps system bars independent of pen shortcuts, which
  // are temporarily suspended while a layer palette or settings panel is open.
  static StylusHost? _focusOwner;
  Future<void> setDrawingFocus(bool? enabled) async {
    if (enabled == null && !identical(_focusOwner, this)) return;
    _focusOwner = enabled != null ? this : null;
    try {
      await channel.invokeMethod<void>('setDrawingFocus', enabled);
    } on MissingPluginException {
      // Desktop hosts do not expose a system navigation bar.
    }
  }

  static Future<Map<String, dynamic>> legacyDrawingPreferences() async {
    try {
      return await channel.invokeMapMethod<String, dynamic>(
            'legacyDrawingPreferences',
          ) ??
          {};
    } on MissingPluginException {
      return {};
    }
  }

  static Future<Map<String, dynamic>> legacyButtonMappings() async {
    try {
      return await channel.invokeMapMethod<String, dynamic>('legacyButtons') ??
          {};
    } on MissingPluginException {
      return {};
    }
  }
}

enum StylusDelivery { pointer, androidKey, androidButton }

class StylusPresses {
  final _last = <bool, ({StylusDelivery via, int time})>{};

  bool accept({
    required bool primary,
    required StylusDelivery via,
    required int timeMs,
  }) {
    final last = _last[primary];
    // Android may report the same press both as a key and as a stylus motion
    // button. Keep two real consecutive presses, even if they arrive quickly.
    if (last != null && via != last.via && (timeMs - last.time).abs() < 80)
      return false;
    _last[primary] = (via: via, time: timeMs);
    return true;
  }
}
