import 'package:flutter/material.dart';

import 'editor_panel.dart';
import 'sketch.dart';
import 'tool_dock.dart';

const legendIcons = <(String, Widget, String)>[
  ('Drawing', ToolGlyph(DrawingTool.pen), 'Brushes'),
  ('Drawing', ToolGlyph(DrawingTool.eraser), 'Eraser'),
  ('Drawing', Icon(Icons.dashboard_customize_outlined), 'Open drawing tools'),
  (
    'Drawing',
    Icon(Icons.pan_tool_outlined),
    'Hand · Drag to pan without drawing',
  ),
  (
    'Drawing',
    Icon(Icons.ads_click),
    'Laser pointer · Hold for a dot or drag for a fading trail',
  ),
  ('Drawing', LassoFillGlyph(), 'Lasso fill · Outline an area to fill it'),
  (
    'Drawing',
    Icon(Icons.border_color_outlined),
    'Reference strokes · Limit paint to the ink on a reference layer',
  ),
  (
    'Drawing',
    Icon(Icons.file_copy_outlined),
    'Duplicate a layer, frame or clip',
  ),
  ('Drawing', Icon(Icons.select_all), 'Select artwork or gallery items'),
  ('Drawing', Icon(Icons.deselect), 'Clear selection'),
  ('Drawing', Icon(Icons.transform), 'Transform selected paint'),
  ('Drawing', Icon(Icons.format_color_fill_outlined), 'Bucket fill'),
  (
    'Drawing',
    Icon(Icons.palette_outlined),
    'Colorize mask or open a color palette',
  ),
  ('Drawing', Icon(Icons.blur_on), 'Smudge, layer blending or average colors'),
  ('Drawing', Icon(Icons.blur_on_rounded), 'Smudge'),
  ('Drawing', Icon(Icons.flare), 'Blur and bloom filters'),
  ('Drawing', Icon(Icons.tune), 'Adjust tip or settings'),
  ('Drawing', Icon(Icons.swipe_outlined), 'Color push'),
  ('Drawing', Icon(Icons.architecture), 'Brush aids'),
  ('Drawing', Icon(Icons.undo), 'Undo'),
  ('Drawing', Icon(Icons.redo), 'Redo'),
  ('Drawing', Icon(Icons.crop), 'Resize canvas'),
  ('Drawing', Icon(Icons.photo_size_select_small), 'Reduce resolution'),
  (
    'Drawing',
    Icon(Icons.straighten),
    'Brush size unit or transform dimensions',
  ),
  ('Drawing', Icon(Icons.horizontal_rule), 'Motion blur direction'),
  ('Tips and colors', Icon(Icons.edit_outlined), 'Pencil or edit name'),
  ('Tips and colors', Icon(Icons.edit), 'Edit'),
  (
    'Tips and colors',
    Icon(Icons.draw_outlined),
    'Draw a brush source or view artwork',
  ),
  ('Tips and colors', Icon(Icons.gesture), 'Show sample stroke'),
  ('Tips and colors', Icon(Icons.auto_fix_normal), 'Erase brush source'),
  ('Tips and colors', Icon(Icons.clear_all), 'Clear brush source'),
  ('Tips and colors', Icon(Icons.clear), 'Clear test strokes'),
  ('Tips and colors', Icon(Icons.invert_colors), 'Invert brush source'),
  ('Tips and colors', Icon(Icons.checklist), 'Choose brushes in a category'),
  (
    'Tips and colors',
    Icon(Icons.folder_copy_outlined),
    'Manage brush categories',
  ),
  (
    'Tips and colors',
    Icon(Icons.file_open_outlined),
    'Import tip or brush pack',
  ),
  ('Tips and colors', Icon(Icons.file_upload_outlined), 'Export brush pack'),
  ('Tips and colors', Icon(Icons.star), 'Favorite'),
  ('Tips and colors', Icon(Icons.star_border), 'Favorite this preset'),
  ('Tips and colors', Icon(Icons.star_outline), 'Favorite this tip'),
  ('Tips and colors', Icon(Icons.gradient), 'Classic color picker'),
  ('Tips and colors', Icon(Icons.donut_large), 'Color wheel'),
  ('Tips and colors', Icon(Icons.filter_vintage_outlined), 'Color harmony'),
  ('Tips and colors', Icon(Icons.circle), 'Color swatch or painted frame'),
  (
    'Tips and colors',
    Icon(Icons.circle_outlined),
    'Empty slot, blank frame or round tip',
  ),
  ('Tips and colors', Icon(Icons.bookmark_add), 'Save color'),
  ('Tips and colors', Icon(Icons.history), 'Recent colors'),
  (
    'Tips and colors',
    Icon(Icons.remove_circle_outline),
    'Remove color from palette',
  ),
  ('Layers and images', Icon(Icons.layers_outlined), 'Layers'),
  ('Layers and images', Icon(Icons.layers_clear_outlined), 'Ungroup layers'),
  ('Layers and images', Icon(Icons.merge_outlined), 'Merge down'),
  ('Layers and images', Icon(Icons.link), 'Clip to layer'),
  ('Layers and images', Icon(Icons.visibility_outlined), 'Visible'),
  ('Layers and images', Icon(Icons.visibility_off_outlined), 'Hidden'),
  (
    'Layers and images',
    Icon(Icons.lock_outline),
    'Locked layer or private gallery',
  ),
  (
    'Layers and images',
    Icon(Icons.add_photo_alternate_outlined),
    'Import an image',
  ),
  (
    'Layers and images',
    Icon(Icons.photo_size_select_actual_outlined),
    'Original image size',
  ),
  ('Layers and images', Icon(Icons.fit_screen_outlined), 'Fit to canvas'),
  ('Layers and images', Icon(Icons.open_with), 'Move'),
  ('Layers and images', Icon(Icons.aspect_ratio), 'Stretch'),
  ('Layers and images', Icon(Icons.crop_free), 'Distort'),
  ('Layers and images', Icon(Icons.grid_4x4), 'Warp'),
  ('Layers and images', Icon(Icons.swipe), 'Push image'),
  ('Layers and images', Icon(Icons.zoom_out_map), 'Bulge'),
  ('Layers and images', Icon(Icons.zoom_in_map), 'Pinch'),
  ('Layers and images', Icon(Icons.texture), 'Change image sampling'),
  ('Layers and images', Icon(Icons.grid_on), 'Grid on'),
  ('Layers and images', Icon(Icons.grid_off), 'Hide or reset grid'),
  ('Layers and images', Icon(Icons.flip), 'Flip horizontally'),
  ('Layers and images', Icon(Icons.flip_camera_android), 'Flip vertically'),
  ('Layers and images', Icon(Icons.swap_vert), 'Flip image vertically'),
  ('Layers and images', Icon(Icons.rotate_left), 'Rotate left'),
  ('Layers and images', Icon(Icons.rotate_right), 'Rotate right'),
  ('Layers and images', Icon(Icons.restore), 'Reset transform'),
  ('Pages and playback', Icon(Icons.note_add_outlined), 'Add page'),
  ('Pages and playback', Icon(Icons.keyboard_arrow_up), 'Previous page'),
  ('Pages and playback', Icon(Icons.keyboard_arrow_down), 'Next page'),
  (
    'Pages and playback',
    Icon(Icons.add_box_outlined),
    'Add blank frame or drawing',
  ),
  (
    'Pages and playback',
    Icon(Icons.filter_none),
    'Onion skins · Show nearby frames',
  ),
  ('Pages and playback', Icon(Icons.post_add), 'Append drawing after media'),
  ('Pages and playback', Icon(Icons.play_arrow), 'Play'),
  ('Pages and playback', Icon(Icons.pause), 'Pause'),
  ('Pages and playback', Icon(Icons.replay), 'Replay'),
  ('Pages and playback', Icon(Icons.navigate_before), 'Previous frame'),
  ('Pages and playback', Icon(Icons.navigate_next), 'Next frame'),
  ('Pages and playback', Icon(Icons.skip_next), 'Next undrawn frame'),
  ('Pages and playback', Icon(Icons.done_all), 'All frames drawn'),
  (
    'Pages and playback',
    Icon(Icons.speed),
    'Animation timing or brush performance',
  ),
  (
    'Pages and playback',
    Icon(Icons.fiber_manual_record_outlined),
    'Start recording',
  ),
  ('Pages and playback', Icon(Icons.stop_circle_outlined), 'Stop recording'),
  (
    'Pages and playback',
    Icon(Icons.video_settings),
    'Edit clips and keyframes',
  ),
  ('Pages and playback', Icon(Icons.open_in_full), 'Expand placement canvas'),
  ('Pages and playback', Icon(Icons.schedule), 'Clip timing'),
  ('Pages and playback', Icon(Icons.image_outlined), 'Still image'),
  ('Gallery and files', Icon(Icons.create_new_folder_outlined), 'New stack'),
  (
    'Gallery and files',
    Icon(Icons.folder_outlined),
    'Stack, category or layer group',
  ),
  (
    'Gallery and files',
    Icon(Icons.folder_open_outlined),
    'Open TipStroke project',
  ),
  ('Gallery and files', Icon(Icons.move_to_inbox_outlined), 'Import'),
  ('Gallery and files', Icon(Icons.photo_outlined), 'Photo'),
  ('Gallery and files', Icon(Icons.movie_outlined), 'Movie or timed media'),
  ('Gallery and files', Icon(Icons.drive_file_move_outlined), 'Move drawings'),
  ('Gallery and files', Icon(Icons.password), 'Gallery passcode'),
  ('Gallery and files', Icon(Icons.restore_from_trash), 'Restore from trash'),
  ('Gallery and files', Icon(Icons.delete_outline), 'Delete'),
  ('Gallery and files', Icon(Icons.ios_share), 'Export or share'),
  ('Gallery and files', Icon(Icons.save_alt), 'Export destination'),
  ('Gallery and files', Icon(Icons.photo_library_outlined), 'Photo library'),
  ('Gallery and files', Icon(Icons.open_in_new), 'Drag out as a file'),
  ('Gallery and files', Icon(Icons.arrow_upward), 'Sort ascending'),
  ('Gallery and files', Icon(Icons.arrow_downward), 'Sort descending'),
  ('Common controls', Icon(Icons.more_horiz), 'Canvas actions or more options'),
  ('Common controls', Icon(Icons.more_vert), 'More options'),
  ('Common controls', Icon(Icons.check), 'Confirm or finish arranging'),
  ('Common controls', Icon(Icons.check_circle), 'Selected'),
  ('Common controls', Icon(Icons.check_rounded), 'Create drawing'),
  ('Common controls', Icon(Icons.close), 'Close or cancel'),
  ('Common controls', Icon(Icons.search), 'Search'),
  ('Common controls', Icon(Icons.add), 'Add or increase'),
  ('Common controls', Icon(Icons.remove), 'Decrease'),
  ('Common controls', Icon(Icons.reorder), 'Arrange items'),
  ('Common controls', Icon(Icons.drag_handle), 'Drag to reorder'),
  ('Common controls', Icon(Icons.expand_less), 'Collapse'),
  ('Common controls', Icon(Icons.expand_more), 'Expand or choose an option'),
  ('Common controls', Icon(Icons.arrow_back), 'Back'),
  ('Common controls', Icon(Icons.arrow_forward), 'Go forward'),
  ('Common controls', Icon(Icons.chevron_left), 'Previous or trim start'),
  ('Common controls', Icon(Icons.chevron_right), 'Next, submenu or trim end'),
  ('Common controls', Icon(Icons.settings_outlined), 'Settings'),
  ('Common controls', Icon(Icons.keyboard), 'Keyboard and tablet shortcuts'),
  ('Common controls', Icon(Icons.bug_report_outlined), 'Crash and debug log'),
  ('Common controls', Icon(Icons.refresh), 'Refresh'),
  ('Common controls', Icon(Icons.delete_sweep_outlined), 'Clear log'),
  ('Common controls', Icon(Icons.copy_outlined), 'Copy report to clipboard'),
];

Future<void> showIconLegend(BuildContext context) => showEditorPanel<void>(
  context,
  size: const Size(540, 640),
  builder: (_) => const IconLegend(),
);

class IconLegend extends StatefulWidget {
  const IconLegend({super.key});

  @override
  State<IconLegend> createState() => _IconLegendState();
}

class _IconLegendState extends State<IconLegend> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final results = legendIcons.indexed.where((entry) {
      final (index, (group, _, label)) = entry;
      return '${index + 1}' == query ||
          '$group $label'.toLowerCase().contains(query);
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
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search by name or number',
            ),
            onChanged: (value) => setState(
              () => query = value.toLowerCase().trim().replaceFirst('#', ''),
            ),
          ),
          if (results.isEmpty) const ListTile(title: Text('No matching icons')),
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
              leading: icon,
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
