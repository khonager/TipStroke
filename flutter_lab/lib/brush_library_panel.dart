import 'package:flutter/material.dart';
import 'brush_catalog.dart';

Future<LibraryBrush?> pickLibraryBrush(
  BuildContext context,
  List<LibraryBrush> brushes,
  LibraryBrush? active,
) => showModalBottomSheet<LibraryBrush>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => FractionallySizedBox(
    heightFactor: .78,
    child: SafeArea(
      child: Column(
        children: [
          Text('Brush library', style: Theme.of(context).textTheme.titleLarge),
          Expanded(
            child: ListView(
              children: [
                for (final brush in brushes)
                  ListTile(
                    title: Text(brush.name),
                    selected: brush == active,
                    onTap: () => Navigator.pop(context, brush),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  ),
);

Future<void> tuneLibraryBrush(
  BuildContext context,
  LibraryBrush brush,
  bool finger,
  void Function(bool) setFinger,
  VoidCallback changed,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => StatefulBuilder(
    builder: (context, setState) {
      void update(VoidCallback change) {
        setState(change);
        changed();
      }

      Widget slider(
        String name,
        double value,
        double low,
        double high,
        void Function(double) change, {
        bool pixels = false,
      }) => Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(name),
              Text(
                pixels ? '${value.round()} px' : '${(value * 100).round()}%',
              ),
            ],
          ),
          Slider(
            min: low,
            max: high,
            value: value,
            onChanged: (v) => update(() => change(v)),
          ),
        ],
      );
      return FractionallySizedBox(
        heightFactor: .78,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            children: [
              Text(brush.name, style: Theme.of(context).textTheme.titleLarge),
              slider(
                'Size',
                brush.size,
                2,
                512,
                (v) => brush.size = v,
                pixels: true,
              ),
              slider(
                'Opacity',
                brush.opacity,
                .05,
                1,
                (v) => brush.opacity = v,
              ),
              if (brush.soft || brush.source['stamp'] != null)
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
              if (brush.pencil) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Gradual tilt'),
                  value: brush.gradualTilt,
                  onChanged: (v) => update(() => brush.gradualTilt = v),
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
              slider(
                'Spacing',
                brush.spacing,
                .001,
                2,
                (v) => brush.spacing = v,
              ),
              slider(
                'Stabilization',
                brush.stabilization,
                0,
                1,
                (v) => brush.stabilization = v,
              ),
              slider(
                'Speed taper',
                brush.speedTaper,
                0,
                1,
                (v) => brush.speedTaper = v,
              ),
              OutlinedButton(
                onPressed: () => update(brush.reset),
                child: const Text('Reset brush'),
              ),
            ],
          ),
        ),
      );
    },
  ),
);
