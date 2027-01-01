import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'hybrid_projects.dart';
import 'paint_presets.dart';
import 'sketch.dart' show RevealPoint;
import 'world/paint_patch.dart';
import 'world/world_book.dart';

// Only invoked by an explicit Samples action. No title matching or replacement.
// A duplicate retains its source marker but has a different project identity.
Future<HybridProject> openAdaptiveStudy(HybridProjects projects) async {
  const marker = 'wash-study-v1';
  for (final item in await projects.list()) {
    if (!item.adaptive) continue;
    final file = File('${item.canvas.path}/$marker');
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
            FileSystemEntityType.file &&
        await file.length() == item.id.length &&
        await file.readAsString() == item.id) return item;
  }
  return projects.create('Wash study · 24 / 48', adaptive: true,
    initialize: (folder, id) async {
      final book = await WorldBook.open(folder, adaptive: true);
      try {
        const area = Rect.fromLTWH(0, 0, 256, 256);
        final brush = paintPresets().singleWhere((t) => t.id == 'paint-wash-v1');
        for (final row in [0, 1]) {
          final width = row == 0 ? 24.0 : 48.0;
          for (final pass in [0, 1]) {
            final points = <RevealPoint>[
              for (int i = 0; i <= 48; i++)
                (
                  point: Offset(32 + i * 4.0, 66 + 120.0 * row +
                    (pass == 0 ? 1 : -1) * 23 * math.sin(i * math.pi / 24)),
                  pressure: .55 + .4 * math.sin(i * math.pi / 48),
                  tilt: .15, direction: .8, speed: 12.0, micros: i * 10000,
                ),
            ];
            await book.wash(WorldStroke(brush: brush, samples: points,
              width: width, seed: 31 + pass,
              color: pass == 0 ? 0xff007c92 : 0xffed4b36),
              window: AdaptiveWindow.fit(area, 1, width));
          }
        }
        final pic = await book.view(area, 1);
        try {
          final image = await pic.toImage(256, 256);
          try {
            final png = (await image.toByteData(format: ImageByteFormat.png))!;
            await File('${folder.path}/cover.png').writeAsBytes(
              png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),flush:true);
          } finally { image.dispose(); }
        } finally { pic.dispose(); }
        await File('${folder.path}/view.json').writeAsString(jsonEncode({
          'x':128, 'y':128, 'zoom':1, 'tool':'wash', 'wash':24,
        }),flush:true);
        await File('${folder.path}/$marker').writeAsString(id,flush:true);
      } finally { await book.close(); }
    });
}
