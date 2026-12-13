import 'package:flutter/foundation.dart';

/// Desktop hosts use local files and passcodes instead of mobile channels.
bool get isDesktopHost =>
    defaultTargetPlatform == TargetPlatform.linux ||
    defaultTargetPlatform == TargetPlatform.windows;
