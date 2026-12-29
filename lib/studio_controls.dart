import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'brush_catalog.dart';
import 'fine_slider.dart';
import 'stamp_dynamics.dart';
import 'tip_icon.dart';

const studioDefaults = {
  'size',
  'opacity',
  'acrossStrokes',
  'hardness',
  'minWidth',
  'stabilization',
  'texture',
  'position',
  'depth',
  'pointSize',
  'grain',
  'length',
  'variation',
  'body',
  'linked',
  'inks',
};

/// IDs are stable across renames, recipes and Quick Adjust.
class StudioSlider {
  StudioSlider(
    this.id,
    this.label,
    this.value,
    this.write, {
    this.low = 0,
    this.high = 1,
    this.unit = '%',
    this.digits = 0,
    this.log = false,
  });
  final String id, label, unit;
  final int digits;
  final double value, low, high;
  final bool log;
  final ValueChanged<double> write;
  void set(double n) {
    n = n.clamp(low, high);
    write(id == 'size' || id == 'count' ? n.roundToDouble() : n);
  }

  String format(double n) =>
      '${(n * (unit == '%' ? 100 : 1)).toStringAsFixed(digits)}$unit';
}

Map<String, StudioSlider> studioSliders(LibraryBrush b) {
  final pixel = b.pixelMode != null;
  final controls = <String, StudioSlider>{};
  void add(
    String key,
    String label,
    double n,
    ValueChanged<double> set, {
    double min = 0,
    double max = 1,
    String unit = '%',
    int digits = 0,
    bool log = false,
  }) {
    controls[key] = StudioSlider(
      key,
      label,
      n,
      set,
      low: min,
      high: max,
      unit: unit,
      digits: digits,
      log: log,
    );
  }

  add(
    'size',
    'Size',
    b.size,
    (v) => b.size = v,
    min: pixel ? 1 : 2,
    max: pixel ? 32 : 65536,
    unit: ' px',
    log: true,
  );
  add('opacity', 'Opacity', b.opacity, (v) => b.opacity = v, min: .05);
  add(
    'stabilization',
    'Stabilization',
    b.stabilization,
    (v) => b.stabilization = v,
  );
  if (!pixel) {
    add(
      'minWidth',
      'Light-pressure size',
      b.minWidth,
      (v) => b.minWidth = v,
      min: .01,
    );
    add(
      'minOpacity',
      'Light-pressure opacity',
      b.minOpacity,
      (v) => b.minOpacity = v,
      min: .01,
    );
    add(
      'widthExponent',
      'Size response exponent',
      b.widthExponent,
      (v) => b.widthExponent = v,
      min: .25,
      max: 2,
      unit: '',
      digits: 2,
    );
    add(
      'opacityExponent',
      'Opacity response exponent',
      b.opacityExponent,
      (v) => b.opacityExponent = v,
      min: .25,
      max: 2,
      unit: '',
      digits: 2,
    );
    add('speedTaper', 'Speed taper', b.speedTaper, (v) => b.speedTaper = v);
  }
  if (b.supportsTexture) {
    if (!b.pencil && b.inkTexture != 'SOFT') {
      add('hardness', 'Edge hardness', b.hardness, (v) => b.hardness = v);
    }
    if (b.grainType != 'NONE') {
      add('depth', 'Texture depth', b.grainDepth, (v) => b.grainDepth = v);
      add(
        'scale',
        'Texture scale',
        b.grainScale,
        (v) => b.grainScale = v,
        min: 2,
        max: 512,
        unit: ' px',
      );
    }
    add('mix', 'Accent mix', b.studio.mix, (v) => b.studio.mix = v);
    if (!b.pencil) {
      void nib() {
        if (!b.configurableInk && b.dynamics == null)
          configureNib(b, TipStyle.ink);
      }

      add('aspect', 'Aspect ratio', b.aspect, (v) {
        nib();
        b.aspect = v;
      }, min: .1);
      add(
        'angle',
        'Rotation',
        b.angle * 180 / math.pi,
        (v) {
          nib();
          b.angle = v * math.pi / 180;
        },
        min: -180,
        max: 180,
        unit: '°',
      );
      add('flow', 'Flow', b.flow, (v) {
        nib();
        b.flow = v;
      }, min: .01);
      add('tiltSize', 'Tilt size', b.tiltSize, (v) {
        nib();
        b.tiltSize = v;
      }, max: 3);
      if (b.dynamics == null)
        add('rounding', 'Roundness', b.inkRounding, (v) {
          nib();
          b.inkRounding = v;
        });
    }
  }
  if (b.pencil) {
    add(
      'pointSize',
      'Point size',
      b.pointSize,
      (v) => b.pointSize = v,
      min: .5,
      max: 2,
    );
    add('grain', 'Graphite grain', b.pencilGrain, (v) => b.pencilGrain = v);
    add(
      'shadeStart',
      b.gradualTilt ? 'Full shading angle' : 'Shading starts',
      (b.gradualTilt ? b.fullShadeAngle : b.shadeStart) * 180 / math.pi,
      (v) => b.calibrateTilt(v * math.pi / 180),
      min: .08 * 180 / math.pi,
      max: (b.gradualTilt ? 1.2 : b.latestShadeStart) * 180 / math.pi,
      unit: '°',
      digits: 1,
    );
    if (!b.gradualTilt)
      add(
        'shadeEnd',
        'Full shading',
        b.shadeEnd * 180 / math.pi,
        (v) => b.setShadeEnd(v * math.pi / 180),
        min: (b.shadeStart + .035) * 180 / math.pi,
        max: 1.2 * 180 / math.pi,
        unit: '°',
        digits: 1,
      );
    add(
      'shadeSize',
      'Tilted size boost',
      b.shadeSize,
      (v) => b.shadeSize = v,
      max: 4,
    );
    add(
      'shadeOpacity',
      'Side opacity',
      b.shadeOpacity,
      (v) => b.shadeOpacity = v,
      min: .2,
    );
  }
  if (b.usesStamps || b.plume != null)
    add(
      'spacing',
      'Spacing',
      b.spacing,
      (v) => b.spacing = v,
      min: .001,
      max: 2,
    );
  if (b.dynamics case final motion? when b.usesStamps) {
    for (final e in StampDynamics.ranges.entries) {
      add(
        e.key,
        e.value.$1,
        motion.value(e.key),
        (v) => motion.values[e.key] = v,
        min: e.value.$2,
        max: e.value.$3,
        unit: e.key == 'rotationJitter'
            ? '°'
            : e.key.endsWith('Px')
            ? ' px'
            : e.key=='entryLength'?' ×':e.key == 'count'
            ? ''
            : '%',
      );
    }
  }
  if (b.plume case final p?) {
    add(
      'length',
      p.fire ? 'Flame height' : 'Hair length',
      p.length,
      (v) => p.length = v,
      min: .2,
      max: 2,
    );
    add('density', 'Density', p.density, (v) => p.density = v);
    add('bend', p.fire ? 'Turbulence' : 'Curl', p.bend, (v) => p.bend = v);
    add(
      'width',
      p.fire ? 'Flame width' : 'Strand thickness',
      p.width,
      (v) => p.width = v,
    );
    add(
      'variation',
      p.fire ? 'Sparks' : 'Tone variation',
      p.variation,
      (v) => p.variation = v,
    );
  }
  if (b.finish case final f?) {
    add('body', 'Body opacity', f.body, (v) => f.body = v);
    add('rim', 'Rim', f.rim, (v) => f.rim = v);
    add('shine', 'Highlight', f.shine, (v) => f.shine = v);
    add('reflection', 'Reflection width', f.width, (v) => f.width = v);
    add(
      'light',
      'Light angle',
      f.angle,
      (v) => f.angle = v,
      max: 360,
      unit: '°',
    );
    add('curve', 'Curvature', f.curve, (v) => f.curve = v);
  }
  if (b.studio.link case final link?) {
    add('linked', link.name, link.amount, (v) {
      for (final key in link.start.keys) {
        if (key != 'linked')
          controls[key]?.set(link.start[key]! * (1 - v) + link.end[key]! * v);
      }
      link.amount = v;
    });
  }
  return controls;
}

/// Select a painter internally when a control needs a different footprint.
/// Edits to geometry must never silently discard the artist's pattern.
void configureNib(
  LibraryBrush b,
  TipStyle next, {
  Map<String, dynamic>? draft,
}) {
  if (b.style == next) return;
  final restoreShape = !b.supportsTexture && draft != null;
  final studio = b.studio,
      fields = b.textureFields,
      placement = b.separateStamps;
  final angle = b.angle,
      aspect = b.aspect,
      flow = b.flow,
      tilt = b.tiltSize,
      hard = b.hardness,
      spacing = b.spacing;
  b.changeStyle(next, draft: draft);
  b.studio = studio;
  b.applyTexture(fields);
  // A special effect has no nib geometry. Returning to the previous
  // drawing style must keep its own placement, flow, angle and aspect.
  if (restoreShape) return;
  if (b.canSeparateStamps) b.separateStamps = placement;
  if (next == TipStyle.stamp || next == TipStyle.ink) {
    b.angle = angle;
    b.aspect = aspect;
    b.flow = flow;
    b.tiltSize = tilt;
    b.hardness = hard;
    b.spacing = spacing;
  }
}

Set<String> quickPins(LibraryBrush b) =>
    b.studio.pins ??
    {
      if (b.plume != null) ...[
        'length',
        'variation',
      ] else ...[
        if (b.finish != null)
          'body'
        else if (b.pencil)
          'grain'
        else if (b.usesStamps)
          'spacing'
        else if (b.style == TipStyle.airbrush)
          'hardness'
        else if (b.pixelMode == null)
          'minWidth',
        'stabilization',
      ],
    };

typedef StudioSnapshot = ({Map<String, dynamic> brush, int color, bool finger});
bool sameSetting(Object? a, Object? b) {
  if (a == b) return true;
  if (a is Map && b is Map)
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && sameSetting(a[k], b[k]));
  if (a is List && b is List) return listEquals(a, b);
  return false;
}

/// One undo entry per gesture. Snapshots refer to cached, immutable encoded
/// masks, and never contain document tiles or test-pad strokes.
class StudioHistory {
  final _back = <StudioSnapshot>[], _forward = <StudioSnapshot>[];
  StudioSnapshot? _start;
  bool get canUndo => _back.isNotEmpty;
  bool get canRedo => _forward.isNotEmpty;
  void begin(StudioSnapshot before) => _start = before;
  void end() => _start = null;
  void record(StudioSnapshot before, StudioSnapshot after) {
    if (before.color == after.color &&
        before.finger == after.finger &&
        sameSetting(before.brush, after.brush))
      return;
    if (_start != null && _back.isNotEmpty && identical(_start, _back.last))
      return;
    _forward.clear();
    _back.add(_start ?? before);
    if (_back.length > 75) _back.removeAt(0);
  }

  StudioSnapshot step(StudioSnapshot current, bool redo) {
    end();
    (redo ? _back : _forward).add(current);
    return (redo ? _forward : _back).removeLast();
  }
}

class StudioRange extends StatelessWidget {
  const StudioRange(
    this.control, {
    super.key,
    required this.change,
    required this.begin,
    required this.end,
    this.animate = false,
  });
  final StudioSlider control;
  final ValueChanged<double> change;
  final VoidCallback begin, end;
  final bool animate;
  @override
  Widget build(BuildContext context) {
    final c = control;
    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: animate ? 360 : 0),
      curve: Curves.easeInOut,
      tween: Tween(end: c.value),
      builder: (context, v, _) => FineSlider(
        dragOnly: true,
        min: c.log ? 0 : c.low,
        max: c.log ? 1 : c.high,
        value: c.log
            ? math.log(v.clamp(c.low, c.high) / c.low) /
                  math.log(c.high / c.low)
            : v.clamp(c.low, c.high),
        semanticFormatterCallback: c.log
            ? (v) => '${(c.low * math.pow(c.high / c.low, v)).round()} pixels'
            : c.format,
        onChangeStart: (_) => begin(),
        onChangeEnd: (_) => end(),
        onChanged: (v) => change(
          c.log ? (c.low * math.pow(c.high / c.low, v)).roundToDouble() : v,
        ),
      ),
    );
  }
}

class SettingHistoryButtons extends StatelessWidget {
  const SettingHistoryButtons(this.history, this.step, {super.key});
  final StudioHistory history;
  final ValueChanged<bool> step;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final redo in [false, true])
        IconButton(
          tooltip: redo ? 'Redo setting change' : 'Undo setting change',
          onPressed: (redo ? history.canRedo : history.canUndo)
              ? () => step(redo)
              : null,
          icon: TipIcon(redo ? Icons.redo : Icons.undo, size: 20),
        ),
    ],
  );
}

String studioShape(LibraryBrush brush) {
  if (brush.pencil) return 'PENCIL';
  if (brush.shape != 'ROUND') return brush.shape;
  return brush.aspect < .95 ? 'CHISEL' : 'ROUND';
}
