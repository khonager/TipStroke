import 'package:flutter/material.dart';

import 'gallery_facts.dart';
import 'gallery_store.dart';
import 'tip_icon.dart';

class GalleryInfoBar extends StatelessWidget {
  const GalleryInfoBar({
    super.key,
    required this.fields,
    required this.preview,
  });
  final Set<GalleryField> fields;
  final ValueChanged<Set<GalleryField>> preview;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              for (final field in GalleryField.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: Text(field.label),
                    selected: fields.contains(field),
                    onSelected: (on) => preview(
                      on ? {...fields, field} : ({...fields}..remove(field)),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      IconButton(
        tooltip: 'Reset drawing info',
        icon: const TipIcon(Icons.restart_alt),
        onPressed: () => preview(defaultGalleryFields),
      ),
    ],
  );
}

class DrawingFactsLabel extends StatelessWidget {
  const DrawingFactsLabel({
    super.key,
    required this.inspector,
    required this.project,
    required this.rows,
  });
  final GalleryInspector inspector;
  final GalleryProject project;
  final List<List<GalleryField>> rows;

  static List<List<GalleryField>> lines(Set<GalleryField> fields) => [
    for (final pair in const [
      [GalleryField.content, GalleryField.storage],
      [GalleryField.layers, GalleryField.frames],
      [GalleryField.dimensions, GalleryField.time],
    ])
      if (pair.any(fields.contains)) pair.where(fields.contains).toList(),
  ];

  @override
  Widget build(BuildContext context) => FutureBuilder<GalleryFacts>(
    future: inspector.read(project),
    builder: (context, snapshot) {
      final result = snapshot.connectionState == ConnectionState.done
          ? snapshot.data
          : null;
      final theme = Theme.of(context);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final row in rows)
            FittedBox(
              alignment: AlignmentDirectional.centerStart,
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, field) in row.indexed) ...[
                    if (i != 0)
                      const Text('  ·  ', style: TextStyle(fontSize: 11)),
                    Text(
                      result?.label(field) ?? '…',
                      style: theme.textTheme.bodySmall?.copyWith(
                        height: 1.35,
                        color:
                            field == GalleryField.content &&
                                (result?.content == DrawingContent.empty ||
                                    result?.content == DrawingContent.hidden)
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      );
    },
  );
}
