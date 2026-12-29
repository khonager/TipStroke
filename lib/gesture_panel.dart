import 'dart:io' show Directory;

import 'progress_settings_panel.dart';
import 'editor_panel.dart';
import 'file_drag.dart';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import 'fine_slider.dart';

import 'tip_icon.dart';
import 'gesture_options.dart';
import 'tablet_buttons.dart';
import 'tip_adjustments.dart';
import 'editor_log.dart';
import 'export_destination.dart';
import 'photo_import.dart';
import 'drawing_refresh.dart';

String _fillSpeedLabel(double speed) {
  final hundredths = (speed * 100).round();
  return hundredths == 100
      ? '1'
      : speed.toStringAsFixed(hundredths % 10 == 0 ? 1 : 2);
}

String _sizeUnitLabel(BuildContext context, bool screen) {
  if (!screen) return 'Canvas pixels (px)';
  final platform = Theme.of(context).platform;
  final unit = platform == TargetPlatform.iOS || platform == TargetPlatform.macOS
      ? 'pt'
      : 'dp';
  return 'Screen size ($unit)';
}

Future<bool?> chooseBrushSizeUnit(BuildContext context, bool current) =>
    showDialog<bool>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Tip size unit'),
        children: [
          for (final screen in [false, true])
            ListTile(
              title: Text(_sizeUnitLabel(context, screen)),
              selected: screen == current,
              trailing: screen == current ? const TipIcon(Icons.check) : null,
              onTap: () => Navigator.pop(context, screen),
            ),
        ],
      ),
    );

enum SettingsSection {
  drawing('Drawing', 'Tip size, erasing, fill and smudge', Icons.edit_outlined),
  gestures(
    'Gestures and pen',
    'Touch, stylus and tablet buttons',
    Icons.touch_app_outlined,
  ),
  files(
    'Files and sharing',
    'Import, export and drag format',
    Icons.folder_open_outlined,
  ),
  progress('Drawing progress', 'Recording and storage', Icons.history),
  about(
    'About and privacy',
    'Privacy policy and diagnostic log',
    Icons.privacy_tip_outlined,
  );

  const SettingsSection(this.label, this.description, this.icon);
  final String label, description;
  final IconData icon;
}

Future<void> showGestureSettings(
  BuildContext context,
  GestureOptions g,
  TipAdjustments tips, {
  Directory? progressRoot,
  SettingsSection? initial,
}) {
  var section = initial;
  return showEditorSheet<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final apple = defaultTargetPlatform == TargetPlatform.iOS;
        final mac = defaultTargetPlatform == TargetPlatform.macOS;
        Widget action(
          String title,
          PenShortcut current,
          void Function(PenShortcut) change,
        ) => DropdownButtonFormField<PenShortcut>(
          key: ValueKey((title, current)),
          isExpanded: TabletButtons.desktop,
          initialValue: current,
          decoration: InputDecoration(labelText: title),
          items: [
            for (final value in PenShortcut.values)
              DropdownMenuItem(value: value, child: Text(value.label)),
          ],
          onChanged: (v) => setState(() => change(v!)),
        );
        void open(SettingsSection? next) => setState(() => section = next);
        final root = section == null;
        final children = <Widget>[
          if (root)
            for (final item in SettingsSection.values)
              if ((item != SettingsSection.progress || progressRoot != null) &&
                  (item != SettingsSection.files || !mac))
                ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  minVerticalPadding: 9,
                  contentPadding: EdgeInsets.zero,
                  minLeadingWidth: 20,
                  leading: TipIcon(item.icon, size: 20),
                  title: Text(
                    item.label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                  subtitle: Text(
                    item.description,
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: const TipIcon(Icons.chevron_right, size: 18),
                  onTap: () => open(item),
                ),
          if (section == SettingsSection.drawing) ...[
            ListTile(
              leading: const TipIcon(Icons.straighten),
              contentPadding: EdgeInsets.zero,
              title: const Text('Tip size unit'),
              subtitle: Text(_sizeUnitLabel(context, tips.useScreenSize)),
              onTap: () async {
                final screen = await chooseBrushSizeUnit(
                  context,
                  tips.useScreenSize,
                );
                if (screen != null && context.mounted) {
                  setState(() => tips.useScreenSize = screen);
                }
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Return after an empty erase'),
              subtitle: const Text(
                'Switch back to your previous tool or tip when you tap empty space or erase nothing.',
              ),
              value: g.returnOnEmptyErase,
              onChanged: (v) => setState(() => g.returnOnEmptyErase = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Return after one erase'),
              subtitle: const Text(
                'Return to the previous tool when you lift the pen or finger after one erase stroke.',
              ),
              value: g.oneStrokeEraser,
              onChanged: (v) => setState(() => g.oneStrokeEraser = v),
            ),
            Text('Fill animation ${_fillSpeedLabel(g.fillSpeed)}×'),
            FineSlider(
              min: .01,
              divisions: 99,
              value: g.fillSpeed,
              semanticFormatterCallback: (v) => '${_fillSpeedLabel(v)} times',
              onChanged: (v) => setState(() => g.fillSpeed = v),
            ),
            Text('Smudge strength ${(g.smudge * 100).round()}%'),
            FineSlider(
              value: g.smudge,
              onChanged: (v) => setState(() => g.smudge = v),
            ),
            if (defaultTargetPlatform == TargetPlatform.android)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const TipIcon(Icons.display_settings),
                title: const Text('Drawing refresh rate'),
                subtitle: const Text('Android display preference during input'),
                onTap: () => showDrawingRefresh(context),
              ),
          ],
          if (section == SettingsSection.gestures) ...[
            DropdownButtonFormField<FingerDrag>(
              initialValue: g.drag,
              decoration: const InputDecoration(labelText: 'One-finger drag'),
              items: [
                for (final v in FingerDrag.values)
                  DropdownMenuItem(value: v, child: Text(v.label)),
              ],
              onChanged: (v) => setState(() => g.drag = v!),
            ),
            action('One-finger hold', g.hold, (v) => g.hold = v),
            if (!mac)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Rotate in TipStroke'),
                subtitle: const Text(
                  'Turn the drawing controls even when system auto-rotate is off. Leave off to follow your device.',
                ),
                value: g.rotateInApp,
                onChanged: (v) => setState(() => g.rotateInApp = v),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Lock canvas rotation'),
              value: g.rotationLocked,
              onChanged: (v) => setState(() => g.rotationLocked = v),
            ),
            if (!mac)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Focused drawing mode'),
                subtitle: Text(
                  defaultTargetPlatform == TargetPlatform.linux
                      ? 'Use a full-screen window while drawing.'
                      : 'Hide the system navigation bar while drawing. Swipe from the edge to reveal it.',
                ),
                value: g.focusedDrawing,
                onChanged: (v) => setState(() => g.focusedDrawing = v),
              ),
            action('Two-finger tap', g.two, (v) => g.two = v),
            action('Three-finger tap', g.three, (v) => g.three = v),
            Text('Hold delay ${g.holdMs} ms'),
            FineSlider(
              min: 150,
              max: 1500,
              divisions: 135,
              value: g.holdMs.toDouble(),
              onChanged: (v) => setState(() => g.holdMs = v.round()),
            ),
            if (apple)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Use iPadOS Pencil actions'),
                subtitle: const Text(
                  'Turn off to assign actions here. Enable double-tap or squeeze in Apple Pencil settings first.',
                ),
                value: g.systemPencilActions,
                onChanged: (v) => setState(() => g.systemPencilActions = v),
              ),
            if (defaultTargetPlatform != TargetPlatform.macOS && (!apple || !g.systemPencilActions)) ...[
              action(
                apple ? 'Apple Pencil double-tap' : 'Primary stylus button',
                g.primary,
                (v) => g.primary = v,
              ),
              action(
                apple ? 'Apple Pencil Pro squeeze' : 'Secondary stylus button',
                g.secondary,
                (v) => g.secondary = v,
              ),
            ],
            if (TabletButtons.desktop && defaultTargetPlatform != TargetPlatform.macOS)
              DropdownButtonFormField<PenEnd>(
                key: ValueKey(g.penEnd),
                isExpanded: true,
                initialValue: g.penEnd,
                decoration: const InputDecoration(labelText: TabletButtons.eraserEnd),
                items: [
                  for (final value in PenEnd.values)
                    DropdownMenuItem(value: value, child: Text(value.label)),
                ],
                onChanged: (v) => setState(() => g.penEnd = v!),
              ),
            if (TabletButtons.desktop ||
                defaultTargetPlatform == TargetPlatform.android) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Assign tablet button'),
                subtitle: defaultTargetPlatform == TargetPlatform.android
                    ? const Text(
                        'For pens that send keyboard keys instead of standard pen buttons.',
                      )
                    : Text(defaultTargetPlatform == TargetPlatform.windows
                        ? 'Windows Ink may report the second button as an eraser signal. Learn a pen, mouse or keyboard shortcut here.'
                        : 'Learn a tablet button, mouse click or keyboard shortcut.'),
                leading: const TipIcon(Icons.keyboard),
                onTap: () async {
                  await addTabletButton(context, g);
                  if (context.mounted) setState(() {});
                },
              ),
              for (final entry in g.tabletButtons.entries)
                ListTile(
                  title: Text(entry.key),
                  subtitle: Text(entry.value.label),
                  trailing: IconButton(
                    tooltip: 'Remove binding',
                    icon: const TipIcon(Icons.close),
                    onPressed: () =>
                        setState(() => g.tabletButtons.remove(entry.key)),
                  ),
                ),
            ],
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
          ],
          if (!mac && section == SettingsSection.files) ...[
            if (defaultTargetPlatform != TargetPlatform.linux)
              ListTile(
                leading: const TipIcon(Icons.save_alt),
                contentPadding: EdgeInsets.zero,
                title: const Text('Export destination'),
                onTap: () => showExportSettings(context),
              ),
            if (defaultTargetPlatform != TargetPlatform.linux)
              ListTile(
                leading: const TipIcon(Icons.add_photo_alternate_outlined),
                contentPadding: EdgeInsets.zero,
                title: const Text('Image import picker'),
                onTap: () => showImageImportSettings(context),
              ),
            ListTile(
              leading: const TipIcon(Icons.open_in_new),
              contentPadding: EdgeInsets.zero,
              title: const Text('Drag out as'),
              subtitle: const Text('Hold a drawing in Select mode'),
              onTap: () => chooseDragFormat(context),
            ),
          ],
          if (section == SettingsSection.about) ...[
            ListTile(
              leading: const TipIcon(Icons.bug_report_outlined),
              contentPadding: EdgeInsets.zero,
              title: const Text('Crash and debug log'),
              onTap: () => showDialog<void>(
                context: context,
                builder: (_) => const EditorLogDialog(),
              ),
            ),
            ListTile(
              leading: const TipIcon(Icons.privacy_tip_outlined),
              contentPadding: EdgeInsets.zero,
              title: const Text('Privacy policy'),
              onTap: () async {
                final text = await DefaultAssetBundle.of(context)
                    .loadString('assets/privacy.txt');
                if (!context.mounted) return;
                await showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    scrollable: true,
                    content: SelectableText(text),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Done'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ];
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .82,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (!root)
                      IconButton(
                        tooltip: 'All settings',
                        icon: const TipIcon(Icons.chevron_left, size: 20),
                        onPressed: () => open(null),
                      )
                    else
                      const SizedBox(width: 20),
                    Expanded(
                      child: Text(
                        section?.label ?? 'Settings',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close settings',
                      icon: const TipIcon(Icons.close, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                    const SizedBox(width: 6),
                  ],
                ),
                const Divider(height: 1),
                Flexible(
                  child:
                      section == SettingsSection.progress &&
                          progressRoot != null
                      ? ProgressDefaults(
                          root: progressRoot,
                          done: () => open(null),
                        )
                      : ListView(
                          key: ValueKey(section),
                          shrinkWrap: true,
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                          children: children,
                        ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
