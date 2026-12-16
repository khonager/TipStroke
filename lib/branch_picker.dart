import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'sketch.dart';

typedef _Ending = ({
  Object id,
  int edits,
  int width,
  int height,
  Uint32List? pixels,
});

Future<UndoBranch?> chooseEnding(BuildContext context, Sketch doc) async {
  // A memory warning can evict a branch while the dialog is on screen.
  // Never retain its edit closures just to display a preview.
  final endings = [
    for (final branch in doc.branches)
      (
        id: branch.id,
        edits: doc.editsAfterFork(branch),
        width: branch.width,
        height: branch.height,
        pixels: branch.pixels,
      ),
  ];
  final id = await showDialog<Object>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Other endings'),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 0, 24, 10),
          child: Text(
            'Switch to an earlier version. Your current ending stays available here.',
          ),
        ),
        for (final (index, branch) in endings.indexed)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: branch.pixels == null
                ? const Icon(Icons.history)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: CustomPaint(
                      size: const Size.square(48),
                      painter: _EndingImage(branch),
                    ),
                  ),
            title: Text(
              index == 0 ? 'Most recent' : 'Earlier ending ${index + 1}',
            ),
            subtitle: Text(switch (branch.edits) {
              1 => '1 edit after split',
              final n => '$n edits after split',
            }),
            onTap: () => Navigator.pop(context, branch.id),
          ),
      ],
    ),
  );
  return doc.branches.where((b) => identical(b.id, id)).firstOrNull;
}

class _EndingImage extends CustomPainter {
  const _EndingImage(this.branch);
  final _Ending branch;
  @override
  void paint(Canvas canvas, Size size) {
    final w = branch.width, h = branch.height;
    final pixels = branch.pixels!;
    final paint = Paint()..isAntiAlias = false;
    canvas.translate((size.width - w) / 2, (size.height - h) / 2);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w;) {
        final start = x;
        final color = pixels[y * w + x++];
        while (x < w && pixels[y * w + x] == color) {
          x++;
        }
        canvas.drawRect(
          Rect.fromLTWH(
            start.toDouble(),
            y.toDouble(),
            (x - start).toDouble(),
            1,
          ),
          paint..color = Color(color),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_EndingImage old) => branch != old.branch;
}
