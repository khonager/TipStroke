import 'color_tools.dart';
import 'brush_lab.dart';
import 'sketch.dart' show Sketch;
import 'brush_preferences.dart';
import 'brush_template_picker.dart';
import 'brush_configurations.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tip_icon.dart';
import 'studio_controls.dart';
import 'studio_form.dart';
import 'studio_textures.dart';
import 'tip_studio_settings.dart';

import 'package:flutter/gestures.dart' show PointerDeviceKind;

import 'brush_catalog.dart';
import 'brush_performance.dart';
import 'brush_performance_dialog.dart';
import 'brush_specimen.dart';
import 'brush_source.dart';
import 'imported_sources.dart';
import 'brush_source_controls.dart';
import 'stamp_dynamics.dart';

part 'dual_controls.dart';

Future<bool> tuneLibraryBrush(
  BuildContext context,
  LibraryBrush brush,
  bool finger,
  void Function(bool) setFinger,
  VoidCallback changed, {
  int color = defaultSpecimenColor,
  ValueChanged<int>? onInkSelected,
  ArtistColors? artistColors,
  BrushPreferences? library,
  BrushPreferences? templates,
  bool editingMask=false,
  bool editMetadata = false,
  bool canReplaceDefault = false,
}) async {
  final palette = artistColors ?? ArtistColors();
  var previewInk = color;
  final previous = brush.preferences(), previousFinger = finger;
  final shelf = library ?? templates;
  final always = Set.of(shelf?.studioControls ?? studioDefaults);
  final textures = <String, BrushSource>{...?shelf?.studioTextures};
  final history = StudioHistory();
  final shareSources=<bool>{};
  bool showSources=false;
  Iterable<LibraryBrush> related(bool grain)=>relatedSources(
    library!=null && library.brushes.contains(brush)?library.brushes.where((b)=>library.custom.contains(b.id)):const <LibraryBrush>[], brush,grain);
  final original = LibraryBrush.fromPackage(brush.package());
  final baseline = studioSliders(original);
  Map<String, double>? linkStart;
  StudioSnapshot snapshot() =>
      (brush: brush.preferences(), color: previewInk, finger: finger);
  final variants = tipFamilies[brush.id];
  final family = <String, LibraryBrush>{
    if (shelf != null && variants != null && !shelf.custom.contains(brush.id))
      for (final tip in shelf.brushes)
        if ((tip.id == brush.id || variants.contains(tip.id)) &&
            !shelf.custom.contains(tip.id) &&
            !shelf.isHidden(tip))
          tip.name: LibraryBrush.fromPackage(tip.source),
  };
  var drafts = <TipStyle, Map<String, dynamic>>{};
  var beforeEffect = TipStyle.ink;
  int revision = 0;
  bool animate = false;
  String? active;
  String? variation;
  Future<void> saveVariation(BuildContext context) async {
    var name = '';
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Save as new tip'),
          content: TextField(
            autofocus: true,
            maxLength: 60,
            decoration: const InputDecoration(labelText: 'Variation name'),
            onChanged: (v) => refresh(() => name = v.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: name.isEmpty
                  ? null
                  : () => Navigator.pop(context, name),
              child: const Text('Save copy'),
            ),
          ],
        ),
      ),
    );
    if (result != null && context.mounted) {
      variation = result;
      Navigator.pop(context, true);
    }
  }

  bool replaceDefault = false;
  double? hoverTilt;
  BrushLab? comparison;
  bool openingComparison = false;
  var title = brush.name;
  var author = brush.source['author'] as String? ?? '';
  var description = brush.source['description'] as String? ?? '';
  final done = await Navigator.of(context).push(
    PageRouteBuilder<bool>(
      fullscreenDialog: true,
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (context, _, _) => StatefulBuilder(
        builder: (context, setState) {
          Future<void> compare() async {
            if (shelf == null || openingComparison) return;
            openingComparison = true;
            try {
              final defaults = await shelf.factoryShelf();
              if (!context.mounted) return;
              final soft = defaults.brushes.firstWhere(
                (b) => b.id == 'jetpack-soft-v1',
              );
              final draft = LibraryBrush.fromPackage(brush.package())
                ..restore(brush.preferences());
              setState(
                () => comparison = BrushLab(
                  soft: BrushProbe.library(soft, title: 'Soft · Original'),
                  initial: draft.id,
                  tips: [
                    BrushProbe.library(draft, title: '${title.trim()} · Draft'),
                    for (final tip in shelf.brushesIn(null))
                      if (!identical(tip, brush))
                        BrushProbe.library(tip)
                      else
                        BrushProbe.library(
                          LibraryBrush.fromPackage(tip.package())
                            ..restore(previous),
                          title: '${tip.name} · Saved',
                        ),
                  ],
                  backToEditing: () => setState(() => comparison = null),
                ),
              );
            } finally {
              openingComparison = false;
            }
          }

          final pixel = brush.style == TipStyle.pixel;
          final inks = suggestedInks(brush);
          final recipes = configurations(brush);
          // Keep related factory variants together, but don't offer an unrelated
          // family after switching engines or starting from a different template.
          final showFamily = family.values.any(
            (tip) => tip.style == brush.style,
          );
          void update(VoidCallback change, {String? recipe}) {
            final before = snapshot();
            setState(() {
              animate = recipe != null;
              active = recipe;
              change();
              history.record(before, snapshot());
              revision++;
            });
            changed();
          }

          Widget inkButton(
            String name,
            int? custom,
            int automatic,
            ValueChanged<int?> assign, {
            bool main = false,
          }) {
            final current = custom ?? automatic;
            return InputChip(
              avatar: CircleAvatar(backgroundColor: Color(current)),
              label: Text(custom == null && !main ? '$name · Auto' : name),
              onDeleted: custom == null
                  ? null
                  : () => update(() => assign(null)),
              deleteIcon: const TipIcon(Icons.refresh, size: 18),
              deleteButtonTooltipMessage: main ? 'Restore ink' : 'Auto $name',
              onPressed: () async {
                final picked = await chooseArtistColor(
                  context,
                  current,
                  palette,
                );
                if (context.mounted && picked != null)
                  update(() => assign(picked));
              },
            );
          }

          void step(bool redo) {
            final entry = history.step(snapshot(), redo);
            setState(() {
              brush.restore(entry.brush);
              finger = entry.finger;
              setFinger(finger);
              previewInk = entry.color;
              active = null;
              animate = false;
              revision++;
            });
            changed();
          }

          void switchFootprint(TipStyle next) {
            drafts[brush.style] = brush.preferences();
            configureNib(brush, next, draft: drafts[next]);
          }

          final fields = <StudioField>[];
          final sliders = studioSliders(brush);
          final pins = quickPins(brush);
          var section = '', group = '';
          void add(
            String id,
            String label,
            Widget content, {
            bool edited = false,
            Object? value,
            Widget? trailing,
          }) {
            fields.add(
              StudioField(
                id,
                label,
                content,
                edited: edited,
                trailing: trailing,
                section: section,
                group: group,
                value: value,
              ),
            );
          }

          void toggle(
            String id,
            String label,
            bool value,
            bool start,
            ValueChanged<bool> assign,
          ) {
            add(
              id,
              label,
              const SizedBox.shrink(),
              value: value,
              edited: value != start,
              trailing: Switch(
                key: ValueKey('switch-$id'),
                value: value,
                onChanged: (v) => update(() => assign(v)),
              ),
            );
          }

          void choices<T>(
            String id,
            String label,
            T selected,
            T initial,
            Map<T, String> values,
            ValueChanged<T> assign,
          ) {
            add(
              id,
              label,
              Wrap(
                spacing: 6,
                children: [
                  for (final e in values.entries)
                    ChoiceChip(
                      key: ValueKey('$id-${e.value}'),
                      label: Text(e.value),
                      showCheckmark: false,
                      selected: e.key == selected,
                      onSelected: (_) {
                        if (selected != e.key) update(() => assign(e.key));
                      },
                    ),
                ],
              ),
              value: selected,
              edited: selected != initial,
            );
          }

          void ranges(List<String> ids) {
            for (final id in ids) {
              final c = sliders[id];
              if (c == null) continue;
              final linked = id == 'linked';
              // A newly available slider hasn't been edited just because
              // its parent setting was turned on.
              final was = baseline.putIfAbsent(id, () => c);
              final modified = was.value != c.value;
              final pinned = pins.contains(id);
              add(
                id,
                c.label,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    StudioRange(
                      c,
                      key: ValueKey('slider-$id'),
                      animate: animate,
                      change: (v) => update(() => c.set(v)),
                      begin: () => history.begin(snapshot()),
                      end: history.end,
                    ),
                    if (id.endsWith('Exponent'))
                      Wrap(
                        spacing: 5,
                        children: [
                          for (final (name, v) in [
                            ('Soft', .55),
                            ('Balanced', 1.0),
                            ('Firm', 1.65),
                          ])
                            ChoiceChip(
                              label: Text(name),
                              selected: v == c.value,
                              onSelected: (_) => update(() => c.set(v)),
                            ),
                        ],
                      ),
                    if (linked)
                      Text(
                        brush.studio.link!.start.keys
                            .map((id) => sliders[id]?.label ?? id)
                            .join(' · '),
                      ),
                  ],
                ),
                value: c.value,
                edited: modified,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      c.format(c.value),
                      style: const TextStyle(fontSize: 13),
                    ),
                    IconButton(
                      tooltip:
                          '${pinned ? 'Unpin' : 'Pin'} ${c.label} ${pinned ? 'from' : 'to'} Quick Adjust',
                      icon: TipIcon(
                        pinned ? Icons.push_pin : Icons.push_pin_outlined,
                        size: 16,
                        color: pinned
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                      onPressed: () => update(() {
                        final next = Set.of(pins);
                        if (!next.remove(id)) next.add(id);
                        brush.studio.pins = next;
                      }),
                    ),
                  ],
                ),
              );
            }
          }

          ranges(['size', 'opacity']);
          if (brush.supportsTexture) {
            toggle(
              'acrossStrokes',
              'Build up across strokes',
              brush.studio.buildUp,
              original.studio.buildUp,
              (v) => brush.studio.buildUp = v,
            );
          }
          ranges(['linked']);
          if (brush.supportsTexture) {
            add(
              'texture',
              'Texture',
              StudioTextures(
                brush: brush,
                library: shelf?.brushes ?? [brush],
                saved: textures,
                onChanged: update,
                onCreate: (name, source) => update(() {
                  textures[name] = source;
                  setBrushSource(brush, source, grain: true);
                  if (brush.grainDepth == 0) brush.grainDepth = 1;
                }),
              ),
              value: brush.grainType,
              edited:
                  brush.grainType != original.grainType ||
                  brush.grainType == 'IMAGE' &&
                      !sameSetting(
                        brush.textureFields['grainTexture'],
                        original.textureFields['grainTexture'],
                      ),
            );
            if (brush.grainType != 'NONE') {
              group = 'Texture';
              choices(
                'position',
                'Texture position',
                brush.texturePosition,
                original.texturePosition,
                {
                  for (final mode in TexturePosition.values)
                    if (mode != TexturePosition.stamp || brush.usesStamps)
                      mode: mode.label,
                },
                (v) => brush.texturePosition = v,
              );
              ranges(['depth', 'scale']);
              group = '';
            }
            section = 'Shape';
            final shape = studioShape(brush);
            choices(
              'shape',
              'Tip shape',
              shape,
              studioShape(original),
              {
                'ROUND': 'Round',
                'CHISEL': 'Chisel',
                'SQUARE': 'Square',
                'OVAL': 'Oval',
                'BRISTLES': 'Bristles',
                if (brush.pencil) 'PENCIL': 'Pencil',
                if (brush.shapePixels != null) 'IMAGE': 'Image',
              },
              (v) {
                if (v == 'PENCIL') {
                  switchFootprint(TipStyle.pencil);
                  return;
                }
                if (v == 'CHISEL' || v == 'ROUND') {
                  if(editingMask||brush.secondary!=null){
                    brush.shape='ROUND';
                  }else{
                    switchFootprint(TipStyle.ink);
                  }
                  brush.aspect = v == 'ROUND' ? 1 : .32;
                  brush.angle = v == 'ROUND' ? 0 : -math.pi / 4;
                  brush.inkRounding = 1;
                } else {
                  switchFootprint(TipStyle.stamp);
                  brush.shape = v;
                }
              },
            );
            add(
              'image',
              'Shape source',
              BrushSourceControls(
                grain: false,
                source: brushSource(brush, grain: false),
                onChanged: (v) => update(() {
                  switchFootprint(TipStyle.stamp);
                  setBrushSource(brush, v, grain: false);
                }),
              ),
              edited: brush.shape == 'IMAGE' && original.shape != 'IMAGE',
            );
            ranges([
              'hardness',
              'aspect',
              'angle',
              'rounding',
              'flow',
              'tiltSize',
            ]);
          }
          section = 'Stroke';
          if (brush.canSeparateStamps) {
            choices(
              'placement',
              'Placement',
              brush.usesStamps,
              original.usesStamps,
              {false: 'Line', true: 'Stamps'},
              (stamps) {
                if (stamps &&
                    !brush.pencil &&
                    !brush.soft &&
                    brush.inkTexture == 'SOLID' &&
                    brush.inkRounding == 1 &&
                    !brush.buildsUpInk) {
                  switchFootprint(TipStyle.stamp);
                  brush.spacing = 1.05;
                }
                if (!stamps && brush.texturePosition == TexturePosition.stamp)
                  brush.texturePosition = TexturePosition.start;
                brush.separateStamps = stamps;
              },
            );
          }
          if (brush.usesStamps) {
            group = 'Placement · Stamps';
            ranges(['spacing']);
          }
          if (brush.dynamics case final motion? when brush.usesStamps) {
            toggle(
              'direction',
              'Follow stroke direction',
              motion.followDirection,
              original.dynamics?.followDirection ?? false,
              (v) => motion.followDirection = v,
            );
            if (brush.style == TipStyle.stamp) {
              final initial = original.dynamics;
              if (motion.followDirection) {
                final rotation = motion.pathRotation ?? 1.0;
                choices<double>('pathRotation', 'Rotation with direction', rotation,
                    initial?.pathRotation ?? 1.0, {
                      for (final n in {-1.0, -.5, .5, 1.0, rotation, ?initial?.pathRotation})
                        n: '${(100*n).toStringAsFixed(n*100 == (n*100).round() ? 0 : 2)}%',
                    }, (v) => motion.pathRotation = v);
              }
              toggle('randomStart', 'Random starting angle', motion.randomStart,
                  initial?.randomStart ?? false, (v) => motion.randomStart = v);
              toggle('flipX', 'Random horizontal flip', motion.flipX,
                  initial?.flipX ?? false, (v) => motion.flipX = v);
              toggle('flipY', 'Random vertical flip', motion.flipY,
                  initial?.flipY ?? false, (v) => motion.flipY = v);
              if (motion.value('count') > 1) {
                choices<double>('countJitter', 'Count jitter', motion.countJitter,
                    initial?.countJitter ?? 0.0, {
                      for (final n in {0.0, .5, 1.0, motion.countJitter, ?initial?.countJitter})
                        n: '${(100*n).toStringAsFixed(n*100 == (n*100).round() ? 0 : 2)}%',
                    }, (v) => motion.countJitter = v);
              }
              if(brush.grainType!='NONE'){
                if (!brush.grainOnCanvas) {
                  toggle('vectorGrain', 'Roll grain in both axes', motion.vectorGrain,
                      initial?.vectorGrain ?? false, (v) => motion.vectorGrain = v);
                }
                choices('grainMode','Grain blend',brush.grainMode,original.grainMode,maskModes,(v)=>brush.grainMode=v);
                ranges(StampDynamics.grainInputs.toList());
              }
              if(!editingMask){
                choices('transfer','Paint transfer',brush.transfer,original.transfer,{for(final m in LibraryBrush.transfers)m:m},(v)=>brush.transfer=v);
                toggle('wetPaint', 'Wet paint reservoir', motion.wetPaint,
                    initial?.wetPaint ?? false, (v) => motion.wetPaint = v);
                ranges(StampDynamics.wetInputs.where((k) =>
                    k != 'wetVariation' || motion.wetPaint).toList());
              }
              if (brush.studio.buildUp) {
                choices('paintBlend', 'Stamp blend', brush.stampBlend,
                    original.stampBlend, stampBlends, (v) => brush.stampBlend = v);
                if (const ['ADD', 'SCREEN'].contains(brush.stampBlend.storage)) {
                  toggle('linearEmission', 'Linear light', brush.linearEmission,
                      original.linearEmission, (v) => brush.linearEmission = v);
                  if (!brush.linearEmission) {
                    toggle('luminanceBlend', 'Blend lightness', brush.luminanceBlend,
                        original.luminanceBlend, (v) => brush.luminanceBlend = v);
                  }
                }
              }
              toggle('smoothShape', 'Smooth shape sampling', brush.smoothShape,
                  original.smoothShape, (v) => brush.smoothShape = v);
              toggle('smoothGrain', 'Smooth grain sampling', brush.smoothGrain,
                  original.smoothGrain, (v) => brush.smoothGrain = v);
            }
            ranges(StampDynamics.ranges.keys.where((k)=>!StampDynamics.colorInputs.contains(k)&&!StampDynamics.grainInputs.contains(k)&&!StampDynamics.wetInputs.contains(k)).toList());
            group = 'Color · Stamps and strokes';
            ranges(StampDynamics.colorInputs.where((k)=>k.startsWith('accent')||k.startsWith('stroke')).toList());
            group = 'Color · Pressure';
            ranges(StampDynamics.colorInputs.where((k)=>k.startsWith('pressure')).toList());
            group = 'Color · Tilt';
            ranges(StampDynamics.colorInputs.where((k)=>k.startsWith('tilt')).toList());
          }
          group = '';
          if (brush.supportsTexture && !brush.pencil) {
            choices(
              'finish',
              'Ink texture',
              brush.inkTexture,
              original.inkTexture,
              {'SOLID': 'Solid', 'GRAPHITE': 'Graphite', 'SOFT': 'Soft'},
              (v) {
                switchFootprint(TipStyle.ink);
                brush.inkTexture = v;
              },
            );
            if (brush.studio.buildUp && brush.configurableInk)
              toggle(
                'buildup',
                'Build up within a stroke',
                brush.buildsUpInk,
                original.buildsUpInk,
                (v) => brush.inkBuildup = v,
              );
          }
          ranges([
            'minWidth',
            'minOpacity',
            'widthExponent',
            'opacityExponent',
            'stabilization',
            'speedTaper',
          ]);
          section = 'Tilt';
          toggle(
            'pencil',
            'Pencil shading',
            brush.pencil,
            original.pencil,
            (v) => switchFootprint(v ? TipStyle.pencil : TipStyle.ink),
          );
          if (brush.pencil) {
            group = 'Pencil shading';
            ranges(['pointSize', 'grain']);
            toggle(
              'gradual',
              'Gradual tilt',
              brush.gradualTilt,
              original.gradualTilt,
              (v) => brush.gradualTilt = v,
            );
            ranges(['shadeStart', 'shadeEnd', 'shadeSize', 'shadeOpacity']);
            add(
              'measure',
              'Tilt calibration',
              Listener(
                behavior: HitTestBehavior.opaque,
                onPointerHover: (e) {
                  if (e.kind == PointerDeviceKind.stylus && e.tilt.isFinite)
                    setState(() => hoverTilt = e.tilt.abs());
                },
                child: Column(
                  children: [
                    Text(
                      hoverTilt == null
                          ? 'Hover your pen to measure tilt'
                          : 'Measured tilt ${(hoverTilt! * 180 / math.pi).round()}°',
                    ),
                    TextButton(
                      onPressed: hoverTilt == null
                          ? null
                          : () => update(() => brush.calibrateTilt(hoverTilt!)),
                      child: const Text('Use measured angle'),
                    ),
                  ],
                ),
              ),
            );
          }
          group = '';
          section = 'Special effects';
          toggle(
            'pixel',
            'Pixel grid',
            pixel,
            original.pixelMode != null,
            (v) => switchFootprint(v ? TipStyle.pixel : TipStyle.ink),
          );
          const effects = {
            TipStyle.fur,
            TipStyle.fire,
            TipStyle.soap,
            TipStyle.bubble,
            TipStyle.glass,
          };
          TipStyle effect(LibraryBrush b) =>
              effects.contains(b.style) ? b.style : TipStyle.ink;
          choices(
            'effects',
            'Effects',
            effect(brush),
            effect(original),
            {TipStyle.ink: 'None', for (final e in effects) e: e.label},
            (next) {
              if (next == TipStyle.ink) {
                switchFootprint(beforeEffect);
              } else {
                if (brush.supportsTexture) beforeEffect = brush.style;
                switchFootprint(next);
              }
            },
          );
          if (effects.contains(brush.style))
            group = 'Effects · ${brush.style.label}';
          ranges([
            if (brush.plume != null) 'spacing',
            'length',
            'density',
            'bend',
            'width',
            'variation',
            'body',
            'rim',
            'shine',
            'reflection',
            'light',
            'curve',
          ]);
          section = '';
          group = '';
          if (onInkSelected != null) {
            add(
              'inks',
              'Color',
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      inkButton(
                        'Main ink',
                        previewInk == color ? null : previewInk,
                        color,
                        (v) => previewInk = v ?? color,
                        main: true,
                      ),
                      if (brush.supportsTexture)
                        inkButton(
                          'Accent',
                          brush.studio.accent,
                          0xffffd590,
                          (v) {
                            brush.studio.accent = v ?? 0xffffd590;
                            final d = brush.dynamics;
                            if(v!=null && brush.usesStamps && d!=null && brush.studio.mix==0 &&
                                ['accentJitter','strokeAccent','pressureAccent','tiltAccent'].every((key)=>d.value(key)==0)){
                              d.values['accentJitter']=.5;
                            }
                          },
                        ),
                      if (brush.plume case final p? when p.fire) ...[
                        inkButton(
                          'Glow',
                          p.glowColor,
                          Sketch.blend(previewInk, 0xffffffff, .38),
                          (v) => p.glowColor = v,
                        ),
                        inkButton(
                          'Core',
                          p.coreColor,
                          Sketch.blend(previewInk, 0xffffffff, .96),
                          (v) => p.coreColor = v,
                        ),
                        inkButton(
                          'Sparks',
                          p.sparkColor,
                          Sketch.blend(previewInk, 0xffffffff, .3),
                          (v) => p.sparkColor = v,
                        ),
                      ],
                      if (brush.finish case final f?) ...[
                        inkButton(
                          'Rim',
                          f.rimColor,
                          Sketch.blend(previewInk, 0xff081025, .6),
                          (v) => f.rimColor = v,
                        ),
                        inkButton(
                          'Highlight',
                          f.highlightColor,
                          0xffffffff,
                          (v) => f.highlightColor = v,
                        ),
                      ],
                    ],
                  ),
                  if (inks.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final ink in inks.entries)
                          ChoiceChip(
                            avatar: TipIcon(
                              Icons.circle,
                              color: Color(ink.key),
                            ),
                            label: Text(ink.value),
                            selected: previewInk == ink.key,
                            onSelected: (v) =>
                                update(() => previewInk = v ? ink.key : color),
                          ),
                      ],
                    ),
                ],
              ),
              edited:
                  previewInk != color ||
                  brush.studio.accent != original.studio.accent ||
                  !sameSetting(brush.plume?.accents, original.plume?.accents) ||
                  !sameSetting(brush.finish?.accents, original.finish?.accents),
            );
            if (brush.supportsTexture) {
              group = 'Color';
              choices(
                'input',
                'Color input',
                brush.studio.input,
                original.studio.input,
                {
                  MixInput.pressure: 'Pressure',
                  MixInput.speed: 'Speed',
                  MixInput.travel: 'Travel',
                },
                (v) => brush.studio.input = v,
              );
              ranges(['mix']);
            }
          }
          group = '';
          section = 'Shortcuts';
          toggle('finger', 'Draw with finger', finger, previousFinger, (v) {
            finger = v;
            setFinger(v);
          });
          final link = brush.studio.link;
          add(
            'link',
            'Link sliders',
            Wrap(
              spacing: 8,
              children: [
                if (link != null)
                  TextButton(
                    onPressed: () => update(() {
                      brush.studio.link = null;
                      brush.studio.pins?.remove('linked');
                    }),
                    child: const Text('Remove link'),
                  )
                else if (linkStart == null)
                  TextButton(
                    onPressed: () => setState(
                      () => linkStart = {
                        for (final c in sliders.values) c.id: c.value,
                      },
                    ),
                    child: const Text('Capture start'),
                  )
                else ...[
                  const Text(
                    'Change one or more sliders and capture their end values.',
                  ),
                  TextButton(
                    onPressed: () async {
                      final start = linkStart!;
                      final end = {
                        for (final c in sliders.values)
                          if (start.containsKey(c.id) && start[c.id] != c.value)
                            c.id: c.value,
                      };
                      if (end.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Change at least one slider first.'),
                          ),
                        );
                        return;
                      }
                      var name = '';
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Link sliders'),
                          content: TextField(
                            maxLength: 40,
                            decoration: const InputDecoration(
                              labelText: 'Slider name',
                            ),
                            onChanged: (v) => name = v.trim(),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Create slider'),
                            ),
                          ],
                        ),
                      );
                      if (ok != true || !context.mounted) return;
                      update(() {
                        brush.studio.link = SliderLink(
                          name.isEmpty ? 'Linked slider' : name,
                          {for (final k in end.keys) k: start[k]!},
                          end,
                          1,
                        );
                        linkStart = null;
                      });
                    },
                    child: const Text('Capture end'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => linkStart = null),
                    child: const Text('Discard start'),
                  ),
                ],
              ],
            ),
            edited: !sameSetting(link?.fields, original.studio.link?.fields),
          );

          final settings = Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 3, 6, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: editMetadata
                          ? TextFormField(
                              initialValue: title,
                              maxLength: 60,
                              decoration: const InputDecoration(
                                labelText: 'Tip name',
                                counterText: '',
                              ),
                              onChanged: (v) => setState(() => title = v),
                            )
                          : Text(
                              brush.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                    ),
                    SettingHistoryButtons(history, step),
                    IconButton(
                      tooltip: 'Reset tip',
                      icon: const TipIcon(Icons.restart_alt),
                      onPressed: () => update(() {
                        drafts = {};
                        brush.reset();
                        linkStart = null;
                        replaceDefault = false;
                        previewInk = color;
                      }),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: StudioForm(
                  fields: fields,
                  always: always,
                  onLayout: (next) => setState(() {
                    always
                      ..clear()
                      ..addAll(next);
                  }),
                  leading: [
                    if(brush.style==TipStyle.stamp && (brush.source.containsKey('shapeRef') ||
                        brush.source.containsKey('grainRef') || brush.source.containsKey('shapeOrigin') ||
                        brush.source.containsKey('grainOrigin')))
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text('Source images'),
                        onExpansionChanged:(v)=>setState(()=>showSources=v),
                        initiallyExpanded:showSources,
                        children:[
                          if(showSources)for(final grain in [false,true])
                            Builder(builder:(_){
                              final status=sourceStatus(brush,grain);
                              final count=status=='Supplied or edited'?related(grain).length:0;
                              final label=grain?'Grain':'Shape';
                              return Column(
                                crossAxisAlignment:CrossAxisAlignment.start,
                                children:[
                                  Text('$label · $status'),
                                  if(sourceReference(brush,grain) case final id?)
                                    Text(id,style:Theme.of(context).textTheme.bodySmall),
                                  BrushSourceControls(
                                    reference:status=="Embedded"?null:sourceReference(brush,grain),
                                    grain:grain,
                                    source:brushSource(brush,grain:grain),
                                    onChanged:(mask)=>update((){
                                      shareSources.remove(grain);
                                      supplySource(brush,mask,grain);
                                    }),
                                  ),
                                  if(count>0)CheckboxListTile(
                                    contentPadding:EdgeInsets.zero,
                                    value:shareSources.contains(grain),
                                    title:Text('Also apply to $count matching tips on Done'),
                                    onChanged:(v)=>setState((){
                                      if(v==true){shareSources.add(grain);}else{shareSources.remove(grain);}
                                    }),
                                  ),
                                ],
                              );
                            }),
                        ],
                      ),
                    if (templates != null)
                      OutlinedButton.icon(
                        icon: const TipIcon(Icons.content_copy),
                        label: const Text('Start from tip'),
                        onPressed: () async {
                          final source = await pickBrushTemplate(
                            context,
                            templates,
                          );
                          if (source == null || !context.mounted) return;
                          update(() {
                            drafts = {};
                            beforeEffect = TipStyle.ink;
                            linkStart = null;
                            brush.restore(source.preferences());
                          }, recipe: source.id);
                        },
                      ),
                    if(!editingMask&&brush.supportsTexture&&shelf!=null)
                      _DualControls(
                        brush:brush,shelf:shelf,update:(action)=>update(action),
                        edit:(draft)=>tuneLibraryBrush(context,draft,finger,(_){},(){},color:previewInk,editingMask:true),
                      ),
                    if (library != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () => saveVariation(context),
                          child: const Text('Save as new tip'),
                        ),
                      ),
                    if (recipes.isNotEmpty || showFamily)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          spacing: 6,
                          children: [
                            for (final entry in recipes.entries)
                              ChoiceChip(
                                label: Text(entry.key),
                                selected: pixel
                                    ? brush.pixelMode ==
                                          entry.value['pixelMode']
                                    : active == entry.key,
                                onSelected: (_) => update(
                                  () => brush.restore({
                                    ...brush.preferences(),
                                    ...entry.value,
                                  }),
                                  recipe: entry.key,
                                ),
                              ),
                            for (final entry in family.entries)
                              if (showFamily && !recipes.containsKey(entry.key))
                                ChoiceChip(
                                  label: Text(entry.key),
                                  selected: active == entry.key,
                                  onSelected: (_) => update(
                                    () => brush.restore(
                                      entry.value.preferences(),
                                    ),
                                    recipe: entry.key,
                                  ),
                                ),
                            ActionChip(
                              label: const Text('Original'),
                              onPressed: () => update(
                                () => brush.restore(previous),
                                recipe: 'Original',
                              ),
                            ),
                            if (library != null)
                              for (final b in library.brushes)
                                if (b != brush &&
                                    library.custom.contains(b.id) &&
                                    b.style == brush.style)
                                  ChoiceChip(
                                    label: Text(b.name),
                                    selected: active == b.id,
                                    onSelected: (_) => update(
                                      () => brush.restore(b.preferences()),
                                      recipe: b.id,
                                    ),
                                  ),
                          ],
                        ),
                      ),
                  ],
                  footer: [
                    if (editMetadata && brush.supportsTexture)
                      _PreviewSettings(
                        brush: brush,
                        revision: revision,
                        update: (change) => update(change),
                      ),
                    if (editMetadata) ...[
                      TextFormField(
                        initialValue: author,
                        maxLength: 80,
                        decoration: const InputDecoration(labelText: 'Author'),
                        onChanged: (value) => author = value,
                      ),
                      TextFormField(
                        initialValue: description,
                        maxLength: 1000,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Description',
                        ),
                        onChanged: (value) => description = value,
                      ),
                    ],
                    if (canReplaceDefault)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Use these settings as my default'),
                        value: replaceDefault,
                        onChanged: (v) =>
                            setState(() => replaceDefault = v == true),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: StudioTestButton(
                        start: () => showBrushPerformance(context, [
                          BrushProbe.library(
                            brush,
                            title: title.trim().isEmpty ? null : title.trim(),
                          ),
                        ]),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
          return PopScope<bool>(
            canPop: comparison == null,
            onPopInvokedWithResult: (popped, _) {
              if (!popped && comparison != null)
                setState(() => comparison = null);
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                Offstage(
                  offstage: comparison != null,
                  child: Scaffold(
                    key: const ValueKey('tip-studio'),
                    body: SafeArea(
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                            child: Row(
                              children: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('Cancel'),
                                ),
                                Expanded(
                                  child: Text(
                                    'Tip Studio',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge,
                                  ),
                                ),
                                if (shelf != null)
                                  IconButton(
                                    tooltip: 'Compare tips',
                                    icon: const TipIcon(Icons.compare),
                                    onPressed: compare,
                                  ),
                                FilledButton(
                                  onPressed:
                                      editingMask && (brush.style!=TipStyle.stamp||!brush.usesStamps) || editMetadata && title.trim().isEmpty
                                      ? null
                                      : () => Navigator.pop(context, true),
                                  child: const Text('Done'),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, bounds) {
                                final wide =
                                    bounds.maxWidth >= 740 ||
                                    (bounds.maxWidth >= 570 &&
                                        bounds.maxHeight < 400);
                                final padHeight = bounds.maxHeight < 220
                                    ? 0.0
                                    : (bounds.maxHeight * .36).clamp(
                                        110.0,
                                        420.0,
                                      );
                                return Flex(
                                  direction: wide
                                      ? Axis.horizontal
                                      : Axis.vertical,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    SizedBox(
                                      width: wide
                                          ? bounds.maxWidth -
                                                (bounds.maxWidth * .42).clamp(
                                                  330.0,
                                                  510.0,
                                                )
                                          : null,
                                      height: wide ? null : padHeight,
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: BrushTestPad(
                                          brush: brush,
                                          revision: revision,
                                          color: previewInk,
                                        ),
                                      ),
                                    ),
                                    if (wide)
                                      const VerticalDivider(width: 1)
                                    else
                                      const Divider(height: 1),
                                    Expanded(child: settings),
                                  ],
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (comparison case final lab?) lab,
              ],
            ),
          );
        },
      ),
    ),
  );
  if (done == true && shelf != null) {
    shelf.studioControls = Set.of(always);
    shelf.studioTextures
      ..clear()
      ..addAll(textures);
  }
  if (done == true && previewInk != color) onInkSelected?.call(previewInk);
  if (variation != null && done == true) {
    library!.create(variation!, brush);
    brush.restore(previous);
    changed();
    return true;
  }
  if (done != true) {
    brush.restore(previous);
    setFinger(previousFinger);
    changed();
    return false;
  }
  if(brush.style==TipStyle.stamp){
    for(final grain in shareSources){
      if(sourceStatus(brush,grain)!='Supplied or edited')continue;
      final mask=brushSource(brush,grain:grain)!;
      for(final other in related(grain)){
        supplySource(other,mask,grain);
      }
    }
  }
  if (editMetadata) {
    brush.source['name'] = title.trim();
    brush.source['author'] = author.trim();
    brush.source['description'] = description.trim();
  }
  if (canReplaceDefault && replaceDefault) {
    brush.saveDefault();
  }
  return true;
}


class _PreviewSettings extends StatelessWidget {
  const _PreviewSettings({
    required this.brush,
    required this.revision,
    required this.update,
  });

  final LibraryBrush brush;
  final int revision;
  final ValueChanged<VoidCallback> update;

  @override
  Widget build(BuildContext context) {
    final scale = brush.previewSize;
    final autoStroke = ((brush.size * .72 - 4) / 30).clamp(0.0, 1.0);
    final current = scale ?? (brush.stampPreview ? 1.0 : autoStroke * autoStroke);
    void adjust(double delta) => update(() {
      brush.previewSize = (current + delta).clamp(0.0, 1.0);
    });

    // Studio keeps every settings row laid out. Mount the extra specimen
    // only while the artist is actually editing its appearance.
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: const Text('Library preview'),
      children: [
        BrushSpecimen(brush: brush, revision: revision, height: 60),
        Wrap(
          spacing: 6,
          children: [
            for (final mode in LibraryBrush.previewModes)
              ChoiceChip(
                key: ValueKey('preview-$mode'),
                label: Text(mode),
                selected: brush.previewMode == mode,
                onSelected: (_) => update(() => brush.previewMode = mode),
              ),
          ],
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Preview size · ${scale == null ? "Auto" : "${(scale * 100).round()}%"}'),
            IconButton(
              tooltip: 'Smaller preview',
              icon: const TipIcon(Icons.remove),
              onPressed: current > 0 ? () => adjust(-.1) : null,
            ),
            IconButton(
              tooltip: 'Larger preview',
              icon: const TipIcon(Icons.add),
              onPressed: current < 1 ? () => adjust(.1) : null,
            ),
            IconButton(
              tooltip: 'Automatic preview size',
              icon: const TipIcon(Icons.refresh),
              onPressed: scale == null ? null : () => update(() => brush.previewSize = null),
            ),
          ],
        ),
      ],
    );
  }
}
