import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/gallery_thumbnail.dart';
import 'package:ink_lab/prototype_board.dart';
import 'package:ink_lab/prototype_project.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

void main() {
  testWidgets(
    '22 layered pages use saved covers only and release them when offscreen',
    (t) async {
      final root = Directory.systemTemp.createTempSync('board-memory-');
      addTearDown(() => root.deleteSync(recursive: true));
      await t.binding.setSurfaceSize(const Size(1260, 920));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final book = (await t.runAsync(() async {
        final b = await PrototypeProject.create(
          root,
          'Flow',
          width: 320,
          height: 480,
        );
        for (var i = 0; i < 22; i++) {
          final p = i == 0
              ? b.pages.first
              : await b.add(
                  'Screen ${i + 1}',
                  Offset(228.0 * (i % 4), 302.0 * (i ~/ 4)),
                );
          final store = SketchStore(b.artwork(p.id));
          final doc = Sketch();
          expect(await store.open(doc), isTrue);
          doc
            ..selectLayer(0)
            ..color = 0xff334455 + i
            ..size = 24
            ..start(const Offset(125, 145), 1, 0, 0)
            ..finish();
          if (i == 0) expect(doc.addLayer(), isTrue);
          expect(doc.layerCount, 2);
          doc.selectLayer(1);
          doc
            ..color = 0xffcc5533 + i
            ..size = 28
            ..start(const Offset(215, 260), 1, 0, 0)
            ..finish();
          await store.save(doc);
          await saveGalleryThumbnail(doc, b.artwork(p.id));
        }
        return b;
      }))!;
      final board = PrototypeBoard(
        project: book,
        preferencesRoot: root,
        editor: (_) => throw StateError('Unexpected active editor'),
      );
      await t.pumpWidget(MaterialApp(theme: tipStrokeTheme(), home: board));
      final covers = find.descendant(
        of: find.byKey(const ValueKey('prototype-board')),
        matching: find.byType(RawImage),
      );
      List<RawImage> loaded() => t
          .widgetList<RawImage>(covers)
          .where((image) => image.image != null)
          .toList();
      for (var i = 0; i < 240 && loaded().length < 22; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump();
      }
      expect(loaded(), hasLength(22));
      var pixels = 0;
      for (final item in loaded()) {
        final image = item.image!;
        expect(image.width, lessThanOrEqualTo(144));
        expect(image.height, lessThanOrEqualTo(144));
        pixels += image.width * image.height;
      }
      expect(pixels, 22 * 96 * 144);
      final area = t.getRect(find.byKey(const ValueKey('prototype-board')));
      await t.dragFrom(
        area.topLeft + const Offset(10, 20),
        const Offset(2450, 0),
      );
      await t.pumpAndSettle();
      expect(loaded(), isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
