import 'package:flutter/material.dart';

import 'layer_preview_options.dart';
import 'layer_thumbnail.dart';
import 'sketch.dart';
import 'tip_icon.dart';

class LayerPreviewDialog extends StatelessWidget {
  const LayerPreviewDialog({super.key, required this.doc, required this.cache});

  final Sketch doc;
  final LayerThumbnailCache cache;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final options = cache.options;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );

    Widget choice(
      String label,
      Widget icon,
      bool selected,
      VoidCallback onTap,
    ) => Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? theme.colorScheme.primaryContainer
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                icon,
                const SizedBox(width: 14),
                Expanded(child: Text(label, style: theme.textTheme.bodyLarge)),
                if (selected)
                  TipIcon(
                    Icons.check,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    Widget swatch(LayerPreviewBackground background) => Container(
      width: 24,
      height: 24,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(5)),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: theme.colorScheme.outline),
      ),
      child: LayerPreviewBackdrop(
        background: background,
        canvasColor: Color(doc.effectiveBackground),
        child: background == LayerPreviewBackground.none
            ? const TipIcon(Icons.block, size: 16)
            : const SizedBox.expand(),
      ),
    );

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 10),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LayerArtworkThumbnail(
                      doc: doc,
                      index: doc.activeLayer,
                      size: layerThumbnailSize,
                      cache: cache,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Layer previews',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    icon: const TipIcon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
                child: ValueListenableBuilder<LayerPreviewOptions>(
                  valueListenable: options,
                  builder: (_, current, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading('Framing'),
                      for (final crop in [false, true])
                        choice(
                          crop ? 'Artwork only' : 'Whole canvas',
                          TipIcon(
                            crop ? Icons.crop_free : Icons.fit_screen_outlined,
                          ),
                          current.artworkOnly == crop,
                          () => options.value = (
                            background: current.background,
                            artworkOnly: crop,
                          ),
                        ),
                      heading('Background'),
                      for (final background in LayerPreviewBackground.values)
                        choice(
                          background.label,
                          swatch(background),
                          current.background == background,
                          () => options.value = (
                            background: background,
                            artworkOnly: current.artworkOnly,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
