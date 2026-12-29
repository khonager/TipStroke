import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'gesture_options.dart';

/// GTK tablet-pad events and standard keys emitted by tablet drivers share the
/// same binding list. Only the focused app receives these events.
class TabletButtons {
  static bool get desktop =>
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS;

  // Flutter's bit values overlap between mouse and stylus devices. A
  // driver-emulated click is indistinguishable from the same mouse button.
  static const primary = 'Primary stylus button';
  static const secondary = 'Secondary stylus button';
  static const eraserEnd = 'Eraser end';
  static const mouse = {
    kSecondaryMouseButton: 'Mouse right',
    kMiddleMouseButton: 'Mouse middle',
    kBackMouseButton: 'Mouse back',
    kForwardMouseButton: 'Mouse forward',
  };

  static String? signal(PointerEvent event) {
    if (!desktop) return null;
    switch (event.kind) {
      case PointerDeviceKind.invertedStylus:
        return event.buttons & kStylusContact != 0 ? eraserEnd : null;
      case PointerDeviceKind.stylus:
        if (event.buttons & kPrimaryStylusButton != 0) return primary;
        if (event.buttons & kSecondaryStylusButton != 0) return secondary;
        return null;
      case PointerDeviceKind.mouse:
        return mouse[event.buttons];
      default:
        return null;
    }
  }

  static final _pad = StreamController<String>.broadcast();
  static const _channel = BasicMessageChannel<Object?>(
    'dev.tipstroke/pad',
    StandardMessageCodec(),
  );
  static final Stream<String> presses = _listen();

  static Stream<String> _listen() {
    _channel.setMessageHandler((index) async {
      if (index is int && index >= 0) _pad.add('Pad button ${index + 1}');
      return null;
    });
    return _pad.stream;
  }

  static String? chord(KeyEvent event) => _chord(event.logicalKey);

  // Some tablet drivers keep their synthetic key down while also sending a
  // normal pen contact. Only a learned, currently held shortcut owns that tap.
  static bool holdingShortcut(GestureOptions options) =>
      options.tabletButtons.isNotEmpty &&
      HardwareKeyboard.instance.logicalKeysPressed.any(
        (key) => options.tabletButtons.containsKey(_chord(key)),
      );

  static String? _chord(LogicalKeyboardKey key) {
    if (const [
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.controlRight,
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.shiftRight,
          LogicalKeyboardKey.altLeft,
          LogicalKeyboardKey.altRight,
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.metaRight,
        ].contains(key) ||
        key == LogicalKeyboardKey.escape ||
        key.keyLabel.isEmpty)
      return null;
    final keyboard = HardwareKeyboard.instance;
    return [
      if (keyboard.isControlPressed) 'Ctrl',
      if (keyboard.isAltPressed) 'Alt',
      if (keyboard.isShiftPressed) 'Shift',
      if (keyboard.isMetaPressed)
        defaultTargetPlatform == TargetPlatform.macOS ? 'Cmd' : 'Super',
      key.keyLabel,
    ].join(' + ');
  }
}

class TabletButtonPrompt extends StatefulWidget {
  const TabletButtonPrompt({super.key});
  @override
  State<TabletButtonPrompt> createState() => _TabletButtonPromptState();
}

class _TabletButtonPromptState extends State<TabletButtonPrompt> {
  late final StreamSubscription<String> subscription;
  bool captured = false;

  @override
  void initState() {
    super.initState();
    subscription = TabletButtons.presses.listen(capture);
  }

  void pointer(PointerEvent event) {
    final signal = TabletButtons.signal(event);
    if (signal != null) capture(signal);
  }

  void capture(String button) {
    if (captured || ModalRoute.isCurrentOf(context) != true) return;
    captured = true;
    Navigator.pop(context, button);
  }

  @override
  void dispose() {
    subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Press a tablet button'),
    content: Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        final key = TabletButtons.chord(event);
        if (key == null) return KeyEventResult.ignored;
        if (event is KeyDownEvent) capture(key);
        return KeyEventResult.handled;
      },
      child: TabletButtons.desktop
          ? Listener(
              key: const ValueKey('tablet-button-pad'),
              behavior: HitTestBehavior.opaque,
              onPointerDown: pointer,
              onPointerMove: pointer,
              onPointerHover: pointer,
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Hold a pen button and tap here, use the eraser end, or press a driver shortcut. '
                    'Right, middle and side clicks also bind the same mouse button on the canvas. '
                    'If nothing registers, assign a distinct key in the tablet driver.',
                  ),
                ),
              ),
            )
          : const Text(
              'Press the pen or tablet button that sends a keyboard shortcut.',
            ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  );
}

Future<void> addTabletButton(
  BuildContext context,
  GestureOptions gestures,
) async {
  final key = await showDialog<String>(
    context: context,
    builder: (_) => const TabletButtonPrompt(),
  );
  if (key == null || !context.mounted) return;
  if (key == TabletButtons.eraserEnd) {
    final end = await showDialog<PenEnd>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(key),
        children: [
          for (final value in PenEnd.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, value),
              child: Text(value.label),
            ),
        ],
      ),
    );
    if (end != null) gestures.penEnd = end;
    return;
  }
  final action = await showDialog<PenShortcut>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(key),
      children: [
        for (final action in PenShortcut.values)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, action),
            child: Text(action.label),
          ),
      ],
    ),
  );
  if (action == null) return;
  if (key == TabletButtons.primary) {
    gestures.primary = action;
  } else if (key == TabletButtons.secondary) {
    gestures.secondary = action;
  } else if (action == PenShortcut.none) {
    gestures.tabletButtons.remove(key);
  } else {
    gestures.tabletButtons[key] = action;
  }
}
