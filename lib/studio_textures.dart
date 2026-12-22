import 'package:flutter/material.dart';

import 'brush_catalog.dart';
import 'brush_source.dart';
import 'brush_source_controls.dart';
import 'editor_chrome.dart';
import 'tip_icon.dart';

/// The library is indexed by the image, never by a donor tip's settings.
typedef TextureAsset = ({String name, BrushSource source});
typedef TextureId = ({int w, int h, String bytes});

TextureId textureId(Map source) => (
  w: source['width'] as int,
  h: source['height'] as int,
  bytes: source['coverage'] as String,
);

class StudioTextures extends StatefulWidget {
  const StudioTextures({
    super.key,
    required this.brush,
    required this.library,
    required this.saved,
    required this.onChanged,
    required this.onCreate,
  });
  final LibraryBrush brush;
  final List<LibraryBrush> library;
  final Map<String, BrushSource> saved;
  final ValueChanged<VoidCallback> onChanged;
  final void Function(String, BrushSource) onCreate;
  @override
  State<StudioTextures> createState() => _StudioTexturesState();
}

class _StudioTexturesState extends State<StudioTextures> {
  bool all = false;
  final builtins = <String, String>{
    'NONE': 'None',
    'GRAPHITE': 'Graphite',
    'PAPER': 'Paper',
    'NOISE': 'Noise',
    'LINES': 'Lines',
  };
  late final Map<String, StampGrainTile?> tiles;
  @override
  void initState() {
    super.initState();
    final b = LibraryBrush.fromPackage(widget.brush.package())
      ..changeStyle(TipStyle.ink);
    b.grainDepth = 1;
    tiles = {
      for (final id in builtins.keys) id: (b..grainType = id).stampGrain,
    };
  }

  Future<void> create() async {
    if (widget.saved.length >= 64) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The library holds 64 custom textures.')),
      );
      return;
    }
    BrushSource? source;
    var name = '';
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: const Text('New texture'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  maxLength: 40,
                  decoration: const InputDecoration(labelText: 'Texture name'),
                  onChanged: (v) => name = v.trim(),
                ),
                BrushSourceControls(
                  grain: true,
                  source: source,
                  onChanged: (s) => refresh(() => source = s),
                ),
                const Text('Import an image or draw a repeating pattern.'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: source == null ? null : () => Navigator.pop(ctx, true),
              child: const Text('Use texture'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result != true) return;
    final requested = name.isEmpty ? 'Texture' : name;
    var title = requested;
    for (int i = 2; widget.saved.containsKey(title); i++)
      title = '$requested $i';
    widget.onCreate(title, source!);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.brush;
    final assets = <TextureId, TextureAsset>{};
    for (final entry in widget.saved.entries) {
      final s = entry.value;
      assets[(w: s.width, h: s.height, bytes: encodeTexture(s))] = (
        name: entry.key,
        source: s,
      );
    }
    for (final other in [...widget.library, b]) {
      final source = brushSource(other, grain: true);
      if (source == null) continue;
      final key = textureId(other.textureFields['grainTexture']);
      assets.putIfAbsent(
        key,
        () => (name: other.name.replaceFirst('Manga ', ''), source: source),
      );
    }
    final current = b.grainType == 'IMAGE' && b.mask != null
        ? textureId(b.textureFields['grainTexture'])
        : null;
    final activeIndex = current == null
        ? -1
        : builtins.length + assets.keys.toList().indexOf(current);
    Widget tile(
      String name,
      StampGrainTile? texture,
      bool selected,
      VoidCallback pick,
    ) => Tooltip(
      message: name,
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected
              ? canvasAccent.withValues(alpha: .12)
              : Theme.of(context).colorScheme.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            side: BorderSide(color: selected ? canvasAccent : Colors.white12),
            borderRadius: BorderRadius.circular(10),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: pick,
            child: SizedBox(
              width: 79,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 32,
                      width: 69,
                      child: texture == null
                          ? const TipIcon(Icons.block, size: 20)
                          : RepaintBoundary(
                              child: CustomPaint(
                                painter: _TexturePreview(texture),
                              ),
                            ),
                    ),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: selected ? canvasAccent : null),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final choices = [
      for (final e in builtins.entries)
        tile(
          e.value,
          tiles[e.key],
          b.grainType == e.key,
          () => widget.onChanged(() {
            b.grainType = e.key;
            if (b.grainDepth == 0) b.grainDepth = 1;
          }),
        ),
      for (final e in assets.entries)
        tile(
          e.value.name,
          StampGrainTile(e.value.source.coverage, e.key.w, e.key.h, 64),
          e.key == current,
          () => widget.onChanged(() {
            setBrushSource(b, e.value.source, grain: true);
            if (b.grainDepth == 0) b.grainDepth = 1;
          }),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: () => setState(() => all = !all),
              child: Text(all ? 'Show less' : 'All (${choices.length})'),
            ),
            TextButton.icon(
              icon: const TipIcon(Icons.add, size: 18),
              onPressed: create,
              label: const Text('New'),
            ),
          ],
        ),
        if (all)
          Wrap(spacing: 6, runSpacing: 6, children: choices)
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 6,
              children: [
                if (current != null) choices[activeIndex],
                for (final (i, child) in choices.indexed)
                  if (current == null || i != activeIndex) child,
              ],
            ),
          ),
      ],
    );
  }
}

class _TexturePreview extends CustomPainter {
  const _TexturePreview(this.tile);
  final StampGrainTile tile;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    final step = tile.height > 64 ? tile.height / size.height : 1.0;
    for (int y = 0; y < size.height; y++) {
      for (int x = 0; x < size.width; x++) {
        final a =
            tile.samples[(y * step).floor() % tile.height * tile.width +
                (x * step).floor() % tile.width];
        if (a == 0) continue;
        p.color = Colors.white.withAlpha(a);
        canvas.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1), p);
      }
    }
  }

  @override
  bool shouldRepaint(_TexturePreview old) => old.tile.samples != tile.samples;
}
