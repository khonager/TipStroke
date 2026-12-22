import 'package:flutter/material.dart';

/// Interface highlights only. Pigments, media content and the HSV wheel
/// keep their own colors so changing the theme never changes artwork.
abstract final class AppAccents {
  static const canvasAccent = Color(0xffed6a5a);
  static const onAccent = Color(0xff241513);
  static const accentSurface = Color(0xff4b3535);
  static const onAccentSurface = Color(0xffffb3a5);
  static const moveBlue = Color(0xff75a7ff);
  static const layerActive = Color(0xffff836d);
  static const layerSelection = Color(0xb3734946);
  static const photoMotionActive = Color(0xffffaa9d);
  static const processingTrail = Color(0xff97e8ff);
  static const audio = Color(0xffc7adff);
  static const audioOverlay = Color(0xaac7adff);
  static const video = Color(0xff7ee8b7);
  static const performanceGood = Color(0xff29b47a);
  static const performanceBusy = Color(0xfff19839);
  static const performanceSlow = Color(0xffec5252);
  static const ruler = Color(0x554691f5);
  static const vectorHandle = Color(0xff2168de);
  static const resizeHandle = Color(0xff1188ee);
  static const selectionFill = Color(0x193b82f6);
  static const selectionEdge = Color(0xff356cc0);
  static const transformHandle = Color(0xff2277d2);
  static const fillGap = Color(0xffff673e);
  static const frameTiming = Color(0xffffce72);
  static const exportNotice = Color(0x20eeac45);
  static const motion = Color(0xffff8270);
  static const motionLabel = Color(0xffffa698);
  static const saveWarning = Color(0xffffc568);
  static const laser = Color(0xffff233c);
  static const laserGlow = Color(0x55ff233c);
  static const mask = Colors.red;
  static const maskRemove = Colors.redAccent;
  static const maskRestore = Colors.greenAccent;
  static const maskEdge = Colors.tealAccent;
  static const warning = Colors.amber;
}

const canvasAccent = AppAccents.canvasAccent;
