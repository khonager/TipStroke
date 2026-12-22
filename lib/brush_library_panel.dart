import 'color_tools.dart';
import 'brush_lab.dart';
import 'sketch.dart' show Sketch;
import 'brush_preferences.dart';
import 'brush_template_picker.dart';
import 'brush_configurations.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'fine_slider.dart';
import 'tip_icon.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'brush_catalog.dart';
import 'brush_performance.dart';
import 'brush_performance_dialog.dart';
import 'brush_specimen.dart';
import 'brush_source.dart';
import 'brush_source_controls.dart';
import 'stamp_dynamics.dart';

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
  bool editMetadata = false,
  bool canReplaceDefault = false,
}) async {
  final palette = artistColors ?? ArtistColors();
  var previewInk = color;
  final previous = brush.preferences(), previousFinger = finger;
  final shelf = library ?? templates;
  final variants = tipFamilies[brush.id];
  final family = <String, Map<String, dynamic>>{
    if (shelf != null && variants != null && !shelf.custom.contains(brush.id))
      for (final tip in shelf.brushes)
        if ((tip.id == brush.id || variants.contains(tip.id)) &&
            !shelf.custom.contains(tip.id) && !shelf.isHidden(tip))
          tip.name: LibraryBrush.fromPackage(tip.source).preferences(),
  };
  final drafts = <TipStyle, Map<String, dynamic>>{};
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
            autofocus: true, maxLength: 60,
            decoration: const InputDecoration(labelText: 'Variation name'),
            onChanged: (v) => refresh(() => name = v.trim()),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(
              onPressed: name.isEmpty ? null : () => Navigator.pop(context, name),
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
  bool openingComparison=false;
  var title = brush.name;
  var author = brush.source['author'] as String? ?? '';
  var description = brush.source['description'] as String? ?? '';
  final done = await Navigator.of(context).push(PageRouteBuilder<bool>(
    fullscreenDialog: true,
    transitionDuration: const Duration(milliseconds: 180),
    reverseTransitionDuration: const Duration(milliseconds: 150),
    transitionsBuilder: (_, animation, _, child) => FadeTransition(opacity: animation, child: child),
    pageBuilder: (context, _, _) => StatefulBuilder(
      builder: (context, setState) {
        Future<void> compare() async {
          if (shelf == null || openingComparison) return;
          openingComparison = true;
          try {
            final defaults = await shelf.factoryShelf();
            if (!context.mounted) return;
            final soft = defaults.brushes.firstWhere((b)=>b.id=='jetpack-soft-v1');
            final draft = LibraryBrush.fromPackage(brush.package())..restore(brush.preferences());
            setState(()=>comparison=BrushLab(
              soft:BrushProbe.library(soft,title:'Soft · Original'),
              initial:draft.id,
              tips:[
                BrushProbe.library(draft,title:'${title.trim()} · Draft',pixel:shelf.pixelTool(draft)),
                for(final tip in shelf.brushesIn(null))
                  if (!identical(tip,brush)) BrushProbe.library(tip,pixel:shelf.pixelTool(tip))
                  else BrushProbe.library(LibraryBrush.fromPackage(tip.package())..restore(previous),title:'${tip.name} · Saved',pixel:shelf.pixelTool(tip)),
              ],
              backToEditing:()=>setState(()=>comparison=null),
            ));
          } finally { openingComparison=false; }
        }
        final pixel = brush.style == TipStyle.pixel;
        final inks = suggestedInks(brush);
        final recipes = configurations(brush);
        void update(VoidCallback change, {String? recipe}) {
          setState(() {
            animate = recipe != null;
            active = recipe;
            change();
            revision++;
          });
          changed();
        }

        Widget inkButton(String name, int? custom, int automatic,
            ValueChanged<int?> assign, {bool main = false}) {
          final current = custom ?? automatic;
          return InputChip(
            avatar: CircleAvatar(backgroundColor: Color(current)),
            label: Text(custom == null && !main ? '$name · Auto' : name),
            onDeleted: custom == null ? null : () => update(() => assign(null)),
            deleteIcon: const TipIcon(Icons.refresh, size: 18),
            deleteButtonTooltipMessage: main ? 'Restore ink' : 'Auto $name',
            onPressed: () async {
              final picked = await chooseArtistColor(context, current, palette);
              if (context.mounted && picked != null) update(() => assign(picked));
            },
          );
        }

        Widget slider(
          String name,
          double value,
          double low,
          double high,
          void Function(double) change, {
          bool pixels = false,
          bool logarithmic = false,
          String? unit,
          int digits = 1,
        }) => TweenAnimationBuilder<double>(
          key: ValueKey(name),
          duration: Duration(milliseconds: animate ? 360 : 0),
          curve: Curves.easeInOut,
          tween: Tween<double>(end: value),
          builder: (_, value, _) => Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(child: Text(name)),
                  Text(
                    pixels
                        ? '${value.round()} px'
                        : unit != null
                        ? '${value.toStringAsFixed(digits)}$unit'
                        : '${(value * 100).round()}%',
                  ),
                ],
              ),
              FineSlider(
                min: logarithmic ? 0 : low,
                max: logarithmic ? 1 : high,
                value: logarithmic
                    ? math.log(value.clamp(low, high) / low) /
                          math.log(high / low)
                    : value.clamp(low, high),
                semanticFormatterCallback: logarithmic
                    ? (v) => '${(low * math.pow(high / low, v)).round()} pixels'
                    : null,
                onChanged: (v) => update(
                  () => change(
                    logarithmic
                        ? (low * math.pow(high / low, v)).roundToDouble()
                        : v,
                  ),
                ),
              ),
            ],
          ),
        );
        Widget pressureResponse(
          String label,
          double exponent,
          ValueChanged<double> change,
        ) {
          final selected = exponent < .78
              ? 'Soft'
              : exponent < 1.3
              ? 'Balanced'
              : 'Firm';
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              slider(label, exponent, .25, 2, change, unit: '', digits: 2),
              Wrap(
                spacing: 6,
                children: [
                  for (final (name, value) in [
                    ('Soft', .55),
                    ('Balanced', 1.0),
                    ('Firm', 1.65),
                  ])
                    ChoiceChip(
                      label: Text(name),
                      selected: selected == name,
                      onSelected: (_) => update(() => change(value)),
                    ),
                ],
              ),
            ],
          );
        }

        final settings = ListView(
          key: const PageStorageKey('studio-settings'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
                      if (templates != null)
                        OutlinedButton.icon(
                          icon: const TipIcon(Icons.content_copy),
                          label: const Text('Start from tip'),
                          onPressed: () async {
                            final source = await pickBrushTemplate(context, templates);
                            if (source == null || !context.mounted) return;
                            update(() {
                              drafts.clear();
                              brush.restore(source.preferences());
                            }, recipe: source.id);
                          },
                        ),
                      DropdownButtonFormField<TipStyle>(
                        key: ValueKey(brush.style),
                        initialValue: brush.style,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Stroke style'),
                        items: [
                          for (final style in TipStyle.values)
                            DropdownMenuItem(value: style, child: Text(style.label)),
                        ],
                        onChanged: (style) {
                          if (style == null || style == brush.style) return;
                          update(() {
                            drafts[brush.style] = brush.preferences();
                            brush.changeStyle(style, draft: drafts[style]);
                          });
                        },
                      ),
                      const SizedBox(height: 6),
                      Text(brush.style.hint, style: Theme.of(context).textTheme.bodySmall),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          icon: const TipIcon(Icons.speed, size: 16),
                          label: const Text('Test tip performance'),
                          onPressed: () => showBrushPerformance(context, [
                            BrushProbe.library(
                              brush,
                              title: title.trim().isEmpty ? null : title.trim(),
                            ),
                          ]),
                        ),
                      ),
                      if (editMetadata) ...[
                        TextFormField(
                          initialValue: title,
                          maxLength: 60,
                          decoration: const InputDecoration(
                            labelText: 'Tip name',
                          ),
                          onChanged: (value) => setState(() => title = value),
                        ),
                        TextFormField(
                          initialValue: author,
                          maxLength: 80,
                          decoration: const InputDecoration(
                            labelText: 'Author',
                          ),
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
                      ] else
                        Text(
                          brush.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      if (recipes.isNotEmpty || family.isNotEmpty || library != null) ...[
                        Row(children: [
                          const Expanded(child: Text('Configurations')),
                          if (library != null)
                            TextButton(
                              onPressed: library.custom.length >= 200
                                  ? null : () => saveVariation(context),
                              child: const Text('Save as new tip'),
                            ),
                        ]),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(spacing: 6, children: [
                            for (final entry in recipes.entries)
                              ChoiceChip(
                                label: Text(entry.key),
                                selected: pixel ? brush.pixelMode == entry.value['pixelMode'] : active == entry.key,
                                onSelected: (_) => update(
                                  () => brush.restore({...brush.preferences(), ...entry.value}),
                                  recipe: entry.key,
                                ),
                              ),
                            for (final entry in family.entries)
                              if (!recipes.containsKey(entry.key))
                                ChoiceChip(
                                  label: Text(entry.key),
                                  selected: active == entry.key,
                                  onSelected: (_) => update(
                                    () => brush.restore(entry.value),
                                    recipe: entry.key,
                                  ),
                                ),
                            ActionChip(label: const Text('Original'),
                              onPressed: () => update(() => brush.restore(previous), recipe: 'Original')),
                            if (library != null)
                              for (final b in library.brushes)
                                if (b != brush && library.custom.contains(b.id) && b.style == brush.style)
                                  ChoiceChip(
                                    label: Text(b.name), selected: active == b.id,
                                    onSelected: (_) => update(() => brush.restore(b.preferences()), recipe: b.id),
                                  ),
                          ]),
                        ),
                      ],
                      if (onInkSelected != null && inks.isNotEmpty) ...[
                        Wrap(spacing: 8, children: [
                          inkButton('Main ink', previewInk == color ? null : previewInk,
                              color, (v) => previewInk = v ?? color, main: true),
                          if (brush.plume case final p? when p.fire) ...[
                            inkButton('Glow', p.glowColor, Sketch.blend(previewInk, 0xffffffff, .38),
                                (v) => p.glowColor = v),
                            inkButton('Core', p.coreColor, Sketch.blend(previewInk, 0xffffffff, .96),
                                (v) => p.coreColor = v),
                            inkButton('Sparks', p.sparkColor, Sketch.blend(previewInk, 0xffffffff, .3),
                                (v) => p.sparkColor = v),
                          ],
                          if (brush.finish case final f?) ...[
                            inkButton('Rim', f.rimColor, Sketch.blend(previewInk, 0xff081025, .6),
                                (v) => f.rimColor = v),
                            inkButton('Highlight', f.highlightColor, 0xffffffff,
                                (v) => f.highlightColor = v),
                          ],
                        ]),
                        const Text('Suggested ink colors'),
                        Wrap(spacing: 8, children: [
                          for (final ink in inks.entries)
                            ChoiceChip(
                              avatar: TipIcon(Icons.circle, color: Color(ink.key)),
                              label: Text(ink.value),
                              selected: previewInk == ink.key,
                              onSelected: (selected) => setState(() {
                                previewInk = selected ? ink.key : color;
                                revision++;
                              }),
                            ),
                        ]),
                      ],
                      if (brush.plume case final p?) ...[
                        slider(p.fire ? 'Flame height' : 'Hair length', p.length, .2, 2, (v) => p.length = v),
                        slider('Density', p.density, 0, 1, (v) => p.density = v),
                        slider(p.fire ? 'Turbulence' : 'Curl', p.bend, 0, 1, (v) => p.bend = v),
                        slider(p.fire ? 'Flame width' : 'Strand thickness', p.width, 0, 1, (v) => p.width = v),
                        slider(p.fire ? 'Sparks' : 'Tone variation', p.variation, 0, 1, (v) => p.variation = v),
                      ],
                      if (brush.finish case final f?) ...[
                        slider('Body opacity', f.body, 0, 1, (v) => f.body = v),
                        slider('Rim', f.rim, 0, 1, (v) => f.rim = v),
                        slider('Highlight', f.shine, 0, 1, (v) => f.shine = v),
                        slider('Reflection width', f.width, 0, 1, (v) => f.width = v),
                        slider('Light angle', f.angle, 0, 360, (v) => f.angle = v, unit: '°', digits: 0),
                        slider('Curvature', f.curve, 0, 1, (v) => f.curve = v),
                      ],
                      slider(
                        'Size',
                        brush.size,
                        pixel ? 1 : 2,
                        pixel ? 32 : 65536,
                        (v) => brush.size = v,
                        pixels: true,
                        logarithmic: true,
                      ),
                      slider(
                        'Opacity',
                        brush.opacity,
                        .05,
                        1,
                        (v) => brush.opacity = v,
                      ),
                      if (brush.style == TipStyle.airbrush ||
                          brush.dynamics != null && brush.shape != 'IMAGE')
                        slider(
                          'Edge hardness',
                          brush.hardness,
                          0,
                          1,
                          (v) => brush.hardness = v,
                        ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Draw with finger'),
                        value: finger,
                        onChanged: (v) => update(() {
                          finger = v;
                          setFinger(v);
                        }),
                      ),
                      slider(
                        'Stabilization',
                        brush.stabilization,
                        0,
                        1,
                        (v) => brush.stabilization = v,
                      ),
                      if (!pixel) ...[
                        slider(
                          'Light-pressure size',
                          brush.minWidth,
                          .01,
                          1,
                          (v) => brush.minWidth = v,
                        ),
                        slider(
                          'Light-pressure opacity',
                          brush.minOpacity,
                          .01,
                          1,
                          (v) => brush.minOpacity = v,
                        ),
                        pressureResponse(
                          'Size response exponent',
                          brush.widthExponent,
                          (v) => brush.widthExponent = v,
                        ),
                        pressureResponse(
                          'Opacity response exponent',
                          brush.opacityExponent,
                          (v) => brush.opacityExponent = v,
                        ),
                      ],
                      if (brush.pencil) ...[
                        slider(
                          'Point size',
                          brush.pointSize,
                          .5,
                          2,
                          (v) => brush.pointSize = v,
                        ),
                        slider(
                          'Graphite grain',
                          brush.pencilGrain,
                          0,
                          1,
                          (v) => brush.pencilGrain = v,
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Gradual tilt'),
                          value: brush.gradualTilt,
                          onChanged: (v) => update(() => brush.gradualTilt = v),
                        ),
                        slider(
                          brush.gradualTilt
                              ? 'Full shading angle'
                              : 'Shading starts',
                          (brush.gradualTilt
                                  ? brush.fullShadeAngle
                                  : brush.shadeStart) *
                              180 /
                              math.pi,
                          .08 * 180 / math.pi,
                          (brush.gradualTilt ? 1.2 : brush.latestShadeStart) *
                              180 /
                              math.pi,
                          (v) => brush.calibrateTilt(v * math.pi / 180),
                          unit: '°',
                        ),
                        if (!brush.gradualTilt)
                          slider(
                            'Full shading',
                            brush.shadeEnd * 180 / math.pi,
                            (brush.shadeStart + .035) * 180 / math.pi,
                            1.2 * 180 / math.pi,
                            (v) => brush.setShadeEnd(v * math.pi / 180),
                            unit: '°',
                          ),
                        Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerHover: (event) {
                            if (event.kind != PointerDeviceKind.stylus ||
                                !event.tilt.isFinite)
                              return;
                            setState(() => hoverTilt = event.tilt.abs());
                          },
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 52),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: const Color(0xff696773),
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              hoverTilt == null
                                  ? 'Hover your pen to measure tilt'
                                  : 'Measured tilt ${(hoverTilt! * 180 / math.pi).round()}°',
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: hoverTilt == null
                              ? null
                              : () => update(
                                  () => brush.calibrateTilt(hoverTilt!),
                                ),
                          child: const Text('Use measured angle'),
                        ),
                        slider(
                          'Tilted size boost',
                          brush.shadeSize,
                          0,
                          4,
                          (v) => brush.shadeSize = v,
                        ),
                        slider(
                          'Side opacity',
                          brush.shadeOpacity,
                          .2,
                          1,
                          (v) => brush.shadeOpacity = v,
                        ),
                      ],
                      if (!pixel && !brush.glassStroke)
                      slider(
                        'Spacing',
                        brush.spacing,
                        .001,
                        2,
                        (v) => brush.spacing = v,
                      ),
                      if (!pixel) slider(
                        'Speed taper',
                        brush.speedTaper,
                        0,
                        1,
                        (v) => brush.speedTaper = v,
                      ),
                      if (brush.dynamics != null) ...[
                        DropdownButtonFormField<String>(
                          initialValue: brush.shape,
                          decoration: const InputDecoration(
                            labelText: 'Stamp shape',
                          ),
                          items: [
                            for (final v in [
                              'ROUND',
                              'SQUARE',
                              'OVAL',
                              'BRISTLES',
                              if (brush.shapePixels != null) 'IMAGE',
                            ])
                              DropdownMenuItem(
                                value: v,
                                child: Text(v.toLowerCase()),
                              ),
                          ],
                          onChanged: (v) => update(() => brush.shape = v!),
                        ),
                        BrushSourceControls(
                          grain: false,
                          source: brushSource(brush, grain: false),
                          onChanged: (v) => update(
                            () => setBrushSource(brush, v, grain: false),
                          ),
                        ),
                        DropdownButtonFormField<String>(
                          initialValue: brush.grainType,
                          decoration: const InputDecoration(labelText: 'Grain'),
                          items: [
                            for (final v in [
                              'NONE',
                              'NOISE',
                              'PAPER',
                              'LINES',
                              if (brush.mask != null) 'IMAGE',
                            ])
                              DropdownMenuItem(
                                value: v,
                                child: Text(v.toLowerCase()),
                              ),
                          ],
                          onChanged: (v) => update(() => brush.grainType = v!),
                        ),
                        BrushSourceControls(
                          grain: true,
                          source: brushSource(brush, grain: true),
                          onChanged: (v) => update(
                            () => setBrushSource(brush, v, grain: true),
                          ),
                        ),
                        slider(
                          'Grain scale',
                          brush.grainScale,
                          2,
                          512,
                          (v) => brush.grainScale = v,
                          pixels: true,
                        ),
                        slider(
                          'Grain depth',
                          brush.grainDepth,
                          0,
                          1,
                          (v) => brush.grainDepth = v,
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Anchor grain to canvas'),
                          value: brush.grainOnCanvas,
                          onChanged: (v) =>
                              update(() => brush.grainOnCanvas = v),
                        ),
                      ],
                      if (brush.configurableInk) ...[
                        DropdownButtonFormField<String>(
                          initialValue: brush.inkTexture,
                          decoration: const InputDecoration(
                            labelText: 'Ink texture',
                          ),
                          items: [
                            for (final texture in ['SOLID', 'GRAPHITE', 'SOFT'])
                              DropdownMenuItem(
                                value: texture,
                                child: Text(texture.toLowerCase()),
                              ),
                          ],
                          onChanged: (texture) => update(() {
                            brush.inkTexture = texture!;
                            if (texture == 'SOFT') {
                              brush.inkParticles = true;
                              brush.inkBuildup = true;
                            }
                          }),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Separate stamps'),
                          value: brush.usesInkParticles,
                          onChanged: brush.buildsUpInk
                              ? null
                              : (v) => update(() => brush.inkParticles = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Build up overlapping marks'),
                          value: brush.buildsUpInk,
                          onChanged: brush.requiresInkBuildup
                              ? null
                              : (v) => update(() => brush.inkBuildup = v),
                        ),
                        slider(
                          'Roundness',
                          brush.inkRounding,
                          0,
                          1,
                          (v) => brush.inkRounding = v,
                        ),
                      ],
                      if (brush.dynamics != null ||
                          brush.configurableInk) ...[
                        slider(
                          'Aspect ratio',
                          brush.aspect,
                          .1,
                          1,
                          (v) => brush.aspect = v,
                        ),
                        slider(
                          'Rotation',
                          brush.angle * 180 / math.pi,
                          -180,
                          180,
                          (v) => brush.angle = v * math.pi / 180,
                          unit: '°',
                        ),
                        slider(
                          'Flow',
                          brush.flow,
                          .01,
                          1,
                          (v) => brush.flow = v,
                        ),
                        slider(
                          'Tilt size',
                          brush.tiltSize,
                          0,
                          3,
                          (v) => brush.tiltSize = v,
                        ),
                      ],
                      if (brush.dynamics case final motion?) ...[
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Follow stroke direction'),
                          value: motion.followDirection,
                          onChanged: (v) =>
                              update(() => motion.followDirection = v),
                        ),
                        for (final e in StampDynamics.ranges.entries)
                          slider(
                            e.value.$1,
                            motion.value(e.key),
                            e.value.$2,
                            e.value.$3,
                            (v) => motion.values[e.key] = e.key == 'count'
                                ? v.roundToDouble()
                                : v,
                            unit: e.key == 'rotationJitter'
                                ? '°'
                                : e.key.endsWith('Px')
                                ? ' px'
                                : '',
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
                      OutlinedButton(
                        onPressed: () => update(() {
                          drafts.clear();
                          brush.reset();
                          replaceDefault = false;
                        }),
                        child: const Text('Reset tip'),
                      ),
          ],
        );
        return PopScope<bool>(
          canPop:comparison==null,
          onPopInvokedWithResult:(popped,_){if(!popped && comparison!=null)setState(()=>comparison=null);},
          child:Stack(fit:StackFit.expand,children:[
            Offstage(offstage:comparison!=null,child:Scaffold(
          key: const ValueKey('tip-studio'),
          body: SafeArea(
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                child: Row(children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  Expanded(child: Text('Tip Studio',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge)),
                  if(shelf!=null) IconButton(
                    tooltip:'Compare tips',icon:const TipIcon(Icons.compare),onPressed:compare),
                  FilledButton(
                    onPressed: editMetadata && title.trim().isEmpty
                        ? null : () => Navigator.pop(context, true),
                    child: const Text('Done'),
                  ),
                ]),
              ),
              const Divider(height: 1),
              Expanded(child: LayoutBuilder(builder: (context, bounds) {
                final wide = bounds.maxWidth >= 740 ||
                    (bounds.maxWidth >= 570 && bounds.maxHeight < 400);
                final padHeight = bounds.maxHeight < 220 ? 0.0 :
                    (bounds.maxHeight * .36).clamp(110.0, 420.0);
                return Flex(
                  direction: wide ? Axis.horizontal : Axis.vertical,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: wide ? bounds.maxWidth - (bounds.maxWidth * .42).clamp(330.0, 510.0) : null,
                      height: wide ? null : padHeight,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: BrushTestPad(
                          brush: brush, revision: revision, color: previewInk,
                        ),
                      ),
                    ),
                    if (wide) const VerticalDivider(width: 1)
                    else const Divider(height: 1),
                    Expanded(child: settings),
                  ],
                );
              })),
            ]),
          ),
        )),
        if(comparison case final lab?)lab,
        ]));
      },
    ),
  ));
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
