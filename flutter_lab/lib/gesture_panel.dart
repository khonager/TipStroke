import 'package:flutter/material.dart';
import 'gesture_options.dart';
import 'tip_adjustments.dart';
import 'editor_log.dart';
import 'export_destination.dart';
import 'photo_import.dart';

String _sizeUnitLabel(BuildContext context, bool screen) {
  if (!screen) return 'Canvas pixels (px)';
  final unit = Theme.of(context).platform == TargetPlatform.iOS ? 'pt' : 'dp';
  return 'Screen size ($unit)';
}

Future<bool?> chooseBrushSizeUnit(BuildContext context, bool current) =>
    showDialog<bool>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Brush size unit'),
        children: [
          for (final screen in [false, true])
            ListTile(
              title: Text(_sizeUnitLabel(context, screen)),
              selected: screen == current,
              trailing: screen == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, screen),
            ),
        ],
      ),
    );

Future<void> showGestureSettings(
  BuildContext context,
  GestureOptions g,
  TipAdjustments tips,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => StatefulBuilder(
    builder: (context, setState) {
      Widget action(
        String title,
        PenShortcut current,
        void Function(PenShortcut) change,
      ) => DropdownButtonFormField<PenShortcut>(
        initialValue: current,
        decoration: InputDecoration(labelText: title),
        items: [
          for (final value in PenShortcut.values)
            DropdownMenuItem(value: value, child: Text(value.label)),
        ],
        onChanged: (v) => setState(() => change(v!)),
      );
      return FractionallySizedBox(
        heightFactor: .78,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            children: [
              ListTile(
                leading: const Icon(Icons.straighten),
                contentPadding: EdgeInsets.zero,
                title: const Text('Brush size unit'),
                subtitle: Text(_sizeUnitLabel(context, tips.useScreenSize)),
                onTap: () async {
                  final screen = await chooseBrushSizeUnit(context, tips.useScreenSize);
                  if (screen != null && context.mounted) {
                    setState(() => tips.useScreenSize = screen);
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.save_alt),
                contentPadding: EdgeInsets.zero,
                title: const Text('Export destination'),
                onTap: () => showExportSettings(context),
              ),
              ListTile(
                leading: const Icon(Icons.add_photo_alternate_outlined),
                contentPadding: EdgeInsets.zero,
                title: const Text('Image import picker'),
                onTap: () => showImageImportSettings(context),
              ),
              ListTile(
                leading: const Icon(Icons.bug_report_outlined),
                contentPadding: EdgeInsets.zero,
                title: const Text('Crash and debug log'),
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => const EditorLogDialog(),
                ),
              ),
              Text(
                'Gestures and pen',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              DropdownButtonFormField<FingerDrag>(
                initialValue: g.drag,
                decoration: const InputDecoration(labelText: 'One-finger drag'),
                items: [
                  for (final v in FingerDrag.values)
                    DropdownMenuItem(value: v, child: Text(v.label)),
                ],
                onChanged: (v) => setState(() => g.drag = v!),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Hold for drawing tools'),
                subtitle: const Text(
                  'Hold Eraser, slide to a tool, then lift to select it.',
                ),
                value: g.holdToolPicker,
                onChanged: (v) => setState(() => g.holdToolPicker = v),
              ),
              action('One-finger hold', g.hold, (v) => g.hold = v),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Lock canvas rotation'),
                value: g.rotationLocked,
                onChanged: (v) => setState(() => g.rotationLocked = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Focused drawing mode'),
                subtitle: const Text(
                  'Hide the system navigation bar while drawing. Swipe from the edge to reveal it.',
                ),
                value: g.focusedDrawing,
                onChanged: (v) => setState(() => g.focusedDrawing = v),
              ),
              action('Two-finger tap', g.two, (v) => g.two = v),
              action('Three-finger tap', g.three, (v) => g.three = v),
              Text('Hold delay ${g.holdMs} ms'),
              Slider(
                min: 150,
                max: 1500,
                divisions: 135,
                value: g.holdMs.toDouble(),
                onChanged: (v) => setState(() => g.holdMs = v.round()),
              ),
              action('Primary stylus button', g.primary, (v) => g.primary = v),
              action(
                'Secondary stylus button',
                g.secondary,
                (v) => g.secondary = v,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ignore touch while pen is down'),
                value: g.rejectPalm,
                onChanged: (v) => setState(() => g.rejectPalm = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show pen hover'),
                value: g.hover,
                onChanged: (v) => setState(() => g.hover = v),
              ),
              Text('Fill animation ${g.fillAnimationMs} ms'),
              Slider(
                min: 250,
                max: 5000,
                divisions: 19,
                value: g.fillAnimationMs.toDouble(),
                onChanged: (v) => setState(() => g.fillAnimationMs = v.round()),
              ),
              Text('Smudge strength ${(g.smudge * 100).round()}%'),
              Slider(
                value: g.smudge,
                onChanged: (v) => setState(() => g.smudge = v),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      );
    },
  ),
);
