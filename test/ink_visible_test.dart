import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/sketch.dart';

import 'image_stamp_test.dart' show texturedTip;
import 'mask_path_test.dart' show roundStamp;
import 'studio_texture_test.dart' show pixels;

const _paper = Rect.fromLTWH(0, 0, 320, 240);
const _contact = Offset(158, 171);

Sketch _pad(LibraryBrush tip, InkMode mode, [Rect? viewport]) =>
    Sketch(width: 320, height: 240)
      ..tool = DrawingTool.pen
      ..inkMode = mode
      ..inkViewport = viewport
      ..libraryBrush = tip
      ..retainLastStroke = true
      ..color = 0xff28c188
      ..size = 2048;

bool _spent() => true;

void _tap(Sketch s) =>
    s.start(_contact, 1, .3, 0, colorSeed: 13, deadline: _spent);

void _drain(Sketch s) {
  var count = 0;
  while (s.hasPendingStamps) {
    s.resumeStamps(_spent);
    expect(++count, lessThan(500));
  }
}

bool _hasInk(Sketch s, int y) {
  for (var x = 0; x < s.width; x++) {
    if (s.read(x, y) != 0) return true;
  }
  return false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'first slice reaches the contact even at fit zoom, cancel removes it',
    () async {
      final tip = await texturedTip();
      final sliced = _pad(tip, InkMode.sliced);
      _tap(sliced);
      expect(sliced.hasPendingStamps, isTrue);
      expect(_hasInk(sliced, 0), isTrue);
      expect(_hasInk(sliced, 171), isFalse);
      for (final view in [_paper, const Rect.fromLTWH(73, 132, 190, 64)]) {
        final s = _pad(tip, InkMode.visible, view);
        _tap(s);
        expect(s.hasPendingStamps, isTrue);
        expect(_hasInk(s, 171), isTrue);
        expect(_hasInk(s, 0), isFalse);
        expect(s.undoCount, 0);
        s.cancel();
        s.resumeStamps();
        expect(pixels(s).every((c) => c == 0), isTrue);
      }
    },
  );

  test('drain paints every visible and hidden row exactly once across viewport changes', () async {
    final tip = await texturedTip();
    final ref = _pad(tip, InkMode.baseline);
    _tap(ref);
    ref.finish();
    final expected = pixels(ref);
    for (final view in [
      _paper,
      const Rect.fromLTRB(-4.3, 112.8, 363.9, 188.2),
      const Rect.fromLTRB(50, 225.8, 100, 288.2),
      const Rect.fromLTRB(45, 18.75, 95, 19.25),
      const Rect.fromLTWH(0, 0, 32, 40),
    ]) {
      final s = _pad(tip, InkMode.visible, view);
      _tap(s);
      s.inkViewport = const Rect.fromLTWH(0, 0, 70, 50);
      _drain(s);
      s.finish();
      expect(pixels(s), expected, reason: view.toString());
    }
  });

  test('nested pressure stamps keep order and support forced finish, edit and redo', () async {
    final tip = await texturedTip();
    tip.dynamics!.values.addAll({'count': 2, 'speedOpacity': .6});
    Sketch stroke(InkMode mode) {
      final s = _pad(tip, mode, mode == InkMode.visible ? _paper : null)
        ..size = 640;
      _tap(s);
      _drain(s);
      s
        ..inkViewport = mode == InkMode.visible
            ? const Rect.fromLTWH(50, 90, 258, 41)
            : null
        ..strokeSpeed = 1440
        ..extend(const Offset(246, 55), .5, .65, .4, deadline: _spent);
      if (mode == InkMode.visible) expect(s.hasPendingStamps, isTrue);
      s.finish();
      return s;
    }

    final ref = pixels(stroke(InkMode.baseline));
    final s = stroke(InkMode.visible);
    expect(pixels(s), ref);
    final edit = s.editLastStroke()!;
    expect(await edit.preview(), isTrue);
    expect(pixels(s), ref);
    edit.cancel();
    s.undo();
    s.redo();
    expect(pixels(s), ref);
  });

  test(
    'additive coverage stays exact on both painted and clear pixels',
    () async {
      final tip = await texturedTip()
        ..linearEmission = true
        ..stampBlend = LayerBlendMode.add;
      tip.studio.buildUp = true;
      expect(tip.emitsLinearLight, isTrue);
      Sketch setup(InkMode mode) {
        final s = _pad(tip, mode, _paper);
        s
          ..color = 0xffbd0000
          ..start(const Offset(125, 90), .75, .1, 0)
          ..finish()
          ..color = 0xff16dd33;
        _tap(s);
        return s;
      }

      final ref = setup(InkMode.sliced), s = setup(InkMode.visible);
      expect(pixels(s), isNot(pixels(ref)));
      _drain(s);
      s.finish();
      ref.finish();
      expect(pixels(s), pixels(ref));
    },
  );

  test(
    'wet, independent dual, selection and offscreen hints keep scanline order',
    () async {
      for (final kind in ['wet', 'dual', 'selected', 'offscreen', 'empty']) {
        final tip = await texturedTip();
        if (kind == 'wet') tip.dynamics!.wetPaint = true;
        if (kind == 'dual') {
          tip
            ..secondary = await roundStamp(40, .35)
            ..independentMask = true;
        }
        final view = switch (kind) {
          'offscreen' => const Rect.fromLTWH(350, 120, 150, 80),
          'empty' => Rect.zero,
          _ => _paper,
        };
        Sketch firstSlice(InkMode mode) {
          final s = _pad(tip, mode, mode == InkMode.visible ? view : null);
          if (kind == 'selected') s.selection = _paper;
          _tap(s);
          expect(s.hasPendingStamps, isTrue);
          return s;
        }

        final s = firstSlice(InkMode.visible), ref = firstSlice(InkMode.sliced);
        expect(pixels(s), pixels(ref), reason: kind);
        s.finish();
        ref.finish();
        expect(pixels(s), pixels(ref), reason: kind);
      }
    },
  );
}
