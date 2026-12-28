import 'package:flutter/material.dart';
import 'tip_icon.dart';

import 'editor_panel.dart';
import 'icon_draft.dart';
import 'icon_exchange.dart';
import 'studio_icon.dart';
import 'sketch.dart';
import 'tool_dock.dart';

const legendIcons = <(String, ReplaceableIcon, String)>[
  ('Drawing', ToolGlyph(DrawingTool.pen), 'Tips'),
  ('Drawing', ToolGlyph(DrawingTool.eraser), 'Eraser'),
  ('Drawing', StudioIcon(StudioGlyph.tools), 'Open drawing tools'),
  (
    'Drawing',
    TipIcon(Icons.pan_tool_outlined),
    'Hand · Drag to pan without drawing',
  ),
  (
    'Drawing',
    StudioIcon(StudioGlyph.laser),
    'Laser pointer · Hold for a dot or drag for a fading trail',
  ),
  ('Drawing', LassoFillGlyph(), 'Lasso fill · Outline an area to fill it'),
  (
    'Drawing',
    StudioIcon(StudioGlyph.reference),
    'Reference strokes · Limit paint to the ink on a reference layer',
  ),
  (
    'Drawing',
    StudioIcon(StudioGlyph.duplicate),
    'Duplicate a drawing, layer, frame or clip',
  ),
  ('Drawing', TipIcon(Icons.select_all), 'Select artwork or gallery items'),
  ('Drawing', TipIcon(Icons.deselect), 'Clear selection'),
  ('Drawing', StudioIcon(StudioGlyph.transform), 'Transform selected paint'),
  ('Drawing', TipIcon(Icons.format_color_fill_outlined), 'Bucket fill'),
  ('Drawing', StudioIcon(StudioGlyph.replaceColor), 'Replace color across frames'),
  ('Drawing', StudioIcon(StudioGlyph.mask), 'Colorize mask'),
  ('Drawing', TipIcon(Icons.blur_on), 'Average colors'),
  ('Drawing', StudioIcon(StudioGlyph.smudge), 'Smudge'),
  ('Drawing', TipIcon(Icons.blur_circular), 'Blur'),
  ('Drawing', TipIcon(Icons.grid_view_rounded), 'Pixelate'),
  ('Drawing', TipIcon(Icons.approval_outlined), 'Clone Stamp'),
  ('Drawing', TipIcon(Icons.flare), 'Blur and bloom filters'),
  ('Drawing', TipIcon(Icons.tune), 'Adjust tip or settings'),
  ('Drawing', StudioIcon(StudioGlyph.push), 'Color push'),
  ('Drawing', TipIcon(Icons.architecture), 'Tip aids'),
  ('Drawing', TipIcon(Icons.undo), 'Undo'),
  ('Drawing', TipIcon(Icons.redo), 'Redo'),
  ('Drawing', TipIcon(Icons.crop), 'Resize canvas'),
  ('Drawing', TipIcon(Icons.photo_size_select_small), 'Reduce resolution'),
  (
    'Drawing',
    TipIcon(Icons.straighten),
    'Tip size unit or transform dimensions',
  ),
  ('Drawing', TipIcon(Icons.horizontal_rule), 'Motion blur direction'),
  ('Tips and colors', TipIcon(Icons.edit_outlined), 'Pencil or edit name'),
  ('Tips and colors', TipIcon(Icons.edit), 'Edit'),
  (
    'Tips and colors',
    TipIcon(Icons.draw_outlined),
    'Draw a tip source or view artwork',
  ),
  ('Tips and colors', TipIcon(Icons.gesture), 'Show sample stroke'),
  ('Tips and colors', TipIcon(Icons.auto_fix_normal), 'Erase tip source'),
  ('Tips and colors', TipIcon(Icons.clear_all), 'Clear tip source'),
  ('Tips and colors', TipIcon(Icons.clear), 'Clear test strokes'),
  ('Tips and colors', TipIcon(Icons.invert_colors), 'Invert tip source'),
  ('Tips and colors', TipIcon(Icons.checklist), 'Choose tips in a category'),
  (
    'Tips and colors',
    TipIcon(Icons.folder_copy_outlined),
    'Manage tip categories',
  ),
  (
    'Tips and colors',
    TipIcon(Icons.file_open_outlined),
    'Import tip or tip pack',
  ),
  ('Tips and colors', TipIcon(Icons.file_upload_outlined), 'Export tip pack'),
  ('Tips and colors', TipIcon(Icons.star), 'Favorite'),
  ('Tips and colors', TipIcon(Icons.star_border), 'Favorite this preset'),
  ('Tips and colors', TipIcon(Icons.star_outline), 'Favorite this tip'),
  ('Tips and colors', TipIcon(Icons.gradient), 'Classic color picker'),
  ('Tips and colors', TipIcon(Icons.donut_large), 'Color wheel'),
  ('Tips and colors', TipIcon(Icons.filter_vintage_outlined), 'Color harmony'),
  ('Tips and colors', TipIcon(Icons.circle), 'Color swatch or painted frame'),
  (
    'Tips and colors',
    TipIcon(Icons.circle_outlined),
    'Empty slot, blank frame or round tip',
  ),
  ('Tips and colors', TipIcon(Icons.bookmark_add), 'Save color'),
  ('Tips and colors', TipIcon(Icons.history), 'Recent colors'),
  (
    'Tips and colors',
    TipIcon(Icons.remove_circle_outline),
    'Remove color from palette',
  ),
  ('Layers and images', TipIcon(Icons.layers_outlined), 'Layers'),
  ('Layers and images', TipIcon(Icons.layers_clear_outlined), 'Ungroup layers'),
  ('Layers and images', TipIcon(Icons.merge_outlined), 'Merge down'),
  ('Layers and images', TipIcon(Icons.link), 'Clip to layer'),
  ('Layers and images', TipIcon(Icons.visibility_outlined), 'Visible'),
  ('Layers and images', TipIcon(Icons.visibility_off_outlined), 'Hidden'),
  (
    'Layers and images',
    TipIcon(Icons.lock_outline),
    'Locked layer or private gallery',
  ),
  (
    'Layers and images',
    TipIcon(Icons.add_photo_alternate_outlined),
    'Import an image',
  ),
  (
    'Layers and images',
    TipIcon(Icons.photo_size_select_actual_outlined),
    'Original image size',
  ),
  ('Layers and images', TipIcon(Icons.fit_screen_outlined), 'Fit to canvas'),
  ('Layers and images', TipIcon(Icons.open_with), 'Move'),
  ('Layers and images', TipIcon(Icons.aspect_ratio), 'Stretch'),
  ('Layers and images', TipIcon(Icons.crop_free), 'Distort'),
  ('Layers and images', TipIcon(Icons.grid_4x4), 'Warp'),
  ('Layers and images', TipIcon(Icons.swipe), 'Push image'),
  ('Layers and images', TipIcon(Icons.zoom_out_map), 'Bulge'),
  ('Layers and images', TipIcon(Icons.zoom_in_map), 'Pinch'),
  ('Layers and images', TipIcon(Icons.texture), 'Change image sampling'),
  ('Layers and images', TipIcon(Icons.grid_on), 'Grid on'),
  ('Layers and images', TipIcon(Icons.grid_off), 'Hide or reset grid'),
  ('Layers and images', TipIcon(Icons.flip), 'Flip horizontally'),
  ('Layers and images', TipIcon(Icons.flip_camera_android), 'Flip vertically'),
  ('Layers and images', TipIcon(Icons.swap_vert), 'Flip image vertically'),
  ('Layers and images', TipIcon(Icons.rotate_left), 'Rotate left'),
  ('Layers and images', TipIcon(Icons.rotate_right), 'Rotate right'),
  ('Layers and images', TipIcon(Icons.restore), 'Reset transform'),
  ('Pages and playback', TipIcon(Icons.note_add_outlined), 'Add page'),
  ('Pages and playback', TipIcon(Icons.keyboard_arrow_up), 'Previous page'),
  ('Pages and playback', TipIcon(Icons.keyboard_arrow_down), 'Next page'),
  (
    'Pages and playback',
    TipIcon(Icons.add_box_outlined),
    'Add blank frame or drawing',
  ),
  (
    'Pages and playback',
    StudioIcon(StudioGlyph.onion),
    'Onion skins · Show nearby frames',
  ),
  ('Pages and playback', TipIcon(Icons.post_add), 'Append drawing after media'),
  ('Pages and playback', TipIcon(Icons.play_arrow), 'Play'),
  ('Pages and playback', TipIcon(Icons.pause), 'Pause'),
  ('Pages and playback', TipIcon(Icons.replay), 'Replay'),
  ('Pages and playback', TipIcon(Icons.navigate_before), 'Previous frame'),
  ('Pages and playback', TipIcon(Icons.navigate_next), 'Next frame'),
  ('Pages and playback', TipIcon(Icons.skip_next), 'Next undrawn frame'),
  ('Pages and playback', TipIcon(Icons.done_all), 'All frames drawn'),
  (
    'Pages and playback',
    TipIcon(Icons.speed),
    'Animation timing or tip performance',
  ),
  (
    'Pages and playback',
    TipIcon(Icons.fiber_manual_record_outlined),
    'Start recording',
  ),
  ('Pages and playback', TipIcon(Icons.stop_circle_outlined), 'Stop recording'),
  (
    'Pages and playback',
    TipIcon(Icons.video_settings),
    'Edit clips and keyframes',
  ),
  (
    'Pages and playback',
    TipIcon(Icons.open_in_full),
    'Expand placement canvas',
  ),
  ('Pages and playback', TipIcon(Icons.schedule), 'Clip timing'),
  ('Pages and playback', TipIcon(Icons.image_outlined), 'Still image'),
  ('Gallery and files', TipIcon(Icons.create_new_folder_outlined), 'New stack'),
  (
    'Gallery and files',
    TipIcon(Icons.folder_outlined),
    'Stack, category or layer group',
  ),
  (
    'Gallery and files',
    TipIcon(Icons.folder_open_outlined),
    'Open TipStroke project',
  ),
  ('Gallery and files', TipIcon(Icons.move_to_inbox_outlined), 'Import'),
  ('Gallery and files', TipIcon(Icons.photo_outlined), 'Photo'),
  ('Gallery and files', TipIcon(Icons.movie_outlined), 'Movie or timed media'),
  (
    'Gallery and files',
    TipIcon(Icons.drive_file_move_outlined),
    'Move drawings',
  ),
  ('Gallery and files', TipIcon(Icons.password), 'Gallery passcode'),
  (
    'Gallery and files',
    TipIcon(Icons.restore_from_trash),
    'Restore from trash',
  ),
  ('Gallery and files', TipIcon(Icons.delete_outline), 'Delete'),
  ('Gallery and files', TipIcon(Icons.ios_share), 'Export or share'),
  ('Gallery and files', TipIcon(Icons.save_alt), 'Export destination'),
  ('Gallery and files', TipIcon(Icons.photo_library_outlined), 'Photo library'),
  ('Gallery and files', TipIcon(Icons.open_in_new), 'Drag out as a file'),
  ('Gallery and files', TipIcon(Icons.arrow_upward), 'Sort ascending'),
  ('Gallery and files', TipIcon(Icons.arrow_downward), 'Sort descending'),
  (
    'Common controls',
    TipIcon(Icons.more_horiz),
    'Canvas actions or more options',
  ),
  ('Common controls', TipIcon(Icons.more_vert), 'More options'),
  ('Common controls', TipIcon(Icons.check), 'Confirm or finish arranging'),
  ('Common controls', TipIcon(Icons.check_circle), 'Selected'),
  ('Common controls', TipIcon(Icons.check_rounded), 'Create drawing'),
  ('Common controls', TipIcon(Icons.close), 'Close or cancel'),
  ('Common controls', TipIcon(Icons.search), 'Search'),
  ('Common controls', TipIcon(Icons.add), 'Add or increase'),
  ('Common controls', TipIcon(Icons.remove), 'Decrease'),
  ('Common controls', TipIcon(Icons.reorder), 'Arrange items'),
  ('Common controls', TipIcon(Icons.drag_handle), 'Drag to reorder'),
  ('Common controls', TipIcon(Icons.expand_less), 'Collapse'),
  ('Common controls', TipIcon(Icons.expand_more), 'Expand or choose an option'),
  ('Common controls', TipIcon(Icons.arrow_back), 'Back'),
  ('Common controls', TipIcon(Icons.arrow_forward), 'Go forward'),
  ('Common controls', TipIcon(Icons.chevron_left), 'Previous or trim start'),
  (
    'Common controls',
    TipIcon(Icons.chevron_right),
    'Next, submenu or trim end',
  ),
  ('Common controls', TipIcon(Icons.settings_outlined), 'Settings'),
  ('Common controls', TipIcon(Icons.keyboard), 'Keyboard and tablet shortcuts'),
  (
    'Common controls',
    TipIcon(Icons.bug_report_outlined),
    'Crash and debug log',
  ),
  ('Common controls', TipIcon(Icons.refresh), 'Refresh'),
  ('Common controls', TipIcon(Icons.delete_sweep_outlined), 'Clear log'),
  ('Common controls', TipIcon(Icons.copy_outlined), 'Copy a color code or report to the clipboard'),
  ('Tips and colors', TipIcon(Icons.palette_outlined), 'Open a color palette'),
  ('Layers and images', StudioIcon(StudioGlyph.blend), 'Layer blending'),
  ('Drawing', TipIcon(Icons.layers_rounded), 'Layer picker · Tap artwork to select its layer'),
];

Future<void> showIconLegend(BuildContext context, IconEditorBuilder editor) =>
    showEditorPanel<void>(
      context,
      size: const Size(540, 640),
      builder: (_) => IconLegend(editor: editor),
    );

class IconLegend extends StatefulWidget {
  const IconLegend({super.key, required this.editor});
  final IconEditorBuilder editor;

  @override
  State<IconLegend> createState() => _IconLegendState();
}

class _IconLegendState extends State<IconLegend> {
  String query = '';
  String sectionFilter = 'All';

  @override
  Widget build(BuildContext context) {
    final library = IconScope.of(context);
    // Keep numbers stable as new entries are appended, grouped by section.
    final results =
        [
          for (final section in legendIcons.map((e) => e.$1).toSet())
            ...legendIcons.indexed.where((entry) => entry.$2.$1 == section),
        ].where((entry) {
          final (index, (group, icon, label)) = entry;
          final id = icon.iconId;
          if (sectionFilter == 'Contenders' &&
              (library?.entries[id] == null || library!.isFinal(id)))
            return false;
          if (sectionFilter == 'Final' && library?.isFinal(id) != true)
            return false;
          return '${index + 1}' == query ||
              '$group $label'.toLowerCase().contains(query) ||
              (library?.entries[id]?.any(
                    (item) => '${item.name} ${item.credit} ${item.update}'
                        .toLowerCase()
                        .contains(query),
                  ) ??
                  false);
        }).toList();
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Icon legend', style: theme.textTheme.titleLarge),
              ),
              IconButton(
                tooltip: 'Close icon legend',
                onPressed: () => Navigator.pop(context),
                icon: const TipIcon(Icons.close),
              ),
            ],
          ),
          TextField(
            decoration: const InputDecoration(
              prefixIcon: TipIcon(Icons.search),
              hintText: 'Search by name or number',
            ),
            onChanged: (value) => setState(
              () => query = value.toLowerCase().trim().replaceFirst('#', ''),
            ),
          ),
          if (library != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final label in ['All', 'Contenders', 'Final'])
                  ChoiceChip(
                    label: Text(label),
                    selected: sectionFilter == label,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => sectionFilter = label),
                  ),
                TextButton(
                  onPressed: () =>
                      showDraftExport(context, library, legendIcons),
                  child: const Text('Export drafts'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(switch (sectionFilter) {
              'Contenders' =>
                'Designs included with app updates. Try one on your device or share your own draft.',
              'Final' => 'Official designs chosen by the creator of TipStroke.',
              _ =>
                'Tap an icon to draw your own version. Your changes stay on this device.',
            }),
          ],
          if (results.isEmpty)
            ListTile(
              title: Text(
                query.isEmpty && sectionFilter == 'Final'
                    ? 'No final designs chosen yet.'
                    : 'No matching icons.',
              ),
            ),
          for (final (i, (number, (group, icon, label)))
              in results.indexed) ...[
            if (i == 0 || results[i - 1].$2.$1 != group)
              Padding(
                padding: const EdgeInsets.only(top: 18, bottom: 6),
                child: Text(
                  group,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: sectionFilter != 'Final'
                  ? icon
                  : library?.official(icon.iconId) != null
                  ? Image.memory(
                      library!.official(icon.iconId)!,
                      width: 24,
                      height: 24,
                      filterQuality: FilterQuality.medium,
                    )
                  : IconScope(notifier: null, child: icon),
              onTap: library == null
                  ? null
                  : () {
                      FocusScope.of(context).unfocus();
                      showIconDraft(
                        context,
                        library,
                        icon,
                        number + 1,
                        label,
                        widget.editor,
                      );
                    },
              subtitle: sectionFilter == 'Contenders'
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final entry in library!.entries[icon.iconId]!)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Row(
                              children: [
                                Image.memory(
                                  entry.png,
                                  width: 32,
                                  height: 32,
                                  filterQuality: FilterQuality.medium,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    '${entry.name} · ${entry.credit} · ${entry.update}',
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    )
                  : sectionFilter == 'Final'
                  ? const Text('Official design')
                  : library?[icon.iconId] != null
                  ? const Text('Custom icon')
                  : library?.isFinal(icon.iconId) == true
                  ? const Text('Final')
                  : library?.entries[icon.iconId] != null
                  ? const Text('View contenders')
                  : null,
              title: Text(label),
              trailing: Text(
                '#${number + 1}',
                style: theme.textTheme.labelMedium,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
