import 'dart:io';
import 'package:flutter/services.dart';

/// The viewport dimensions alone cannot distinguish the two landscape sides.
final Stream<bool> reverseLandscape = !Platform.isAndroid && !Platform.isIOS
    ? const Stream<bool>.empty()
    : const EventChannel('dev.tipstroke/display-rotation')
          .receiveBroadcastStream()
          .where((value) => value is bool)
          .cast<bool>()
          .distinct();
