import 'dart:async';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'gesture_options.dart';

/// GTK tablet-pad events and standard keys emitted by tablet drivers share the
/// same binding list. Only the focused app receives these events.
class TabletButtons {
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

  static String? chord(KeyEvent event) {
    final key = event.logicalKey;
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
      child: const Text(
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
  if (action == PenShortcut.none) {
    gestures.tabletButtons.remove(key);
  } else {
    gestures.tabletButtons[key] = action;
  }
}
