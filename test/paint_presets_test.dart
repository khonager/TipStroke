import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_specimen.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/paint_presets.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/starter_tip_groups.dart';
import 'package:ink_lab/tip_group_picker.dart';

import 'studio_texture_test.dart' show pixels;
import 'support/canvas_snapshot.dart';
import 'wet_paint_test.dart' show stroke, stripe;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'existing Paint, custom IDs, pins and edits survive the one-time addition',
    () async {
      final dir = Directory.systemTemp.createTempSync('paint-upgrade');
      addTearDown(() => dir.deleteSync(recursive: true));
      final custom = paintPresets().first.package()..['name'] = 'My custom tip';
      File('${dir.path}/brushes.json').writeAsStringSync(
        jsonEncode({
          'starterTipGroupsAdded': true,
          'custom': [custom],
          'categories': {
            'Paint': ['ink-v1'],
            'Mine': ['pencil-v1'],
          },
          'favorites': ['ink-v1'],
          'pinnedAutomatic': ['\u0000favorites'],
          'penId': 'ink-v1',
          'presets': {
            'ink-v1': {'size': 17},
          },
        }),
      );
      final shelf = await BrushPreferences.load(dir);
      expect(shelf.categories.keys, ['Paint', 'Mine', 'Paint 2']);
      expect(shelf.categories['Paint'], ['ink-v1']);
      expect(shelf.categories['Paint 2'], starterTipGroups['Paint']!.skip(1));
      expect(shelf.favorites, ['ink-v1']);
      expect(shelf.toolbarGroups.keys, ['Paint', 'Mine', '\u0000favorites']);
      expect(shelf.groupRows()['Paint 2'], starterTipGroups['Paint']!.skip(1));
      expect(shelf.penId, 'ink-v1');
      expect(shelf.brushes.singleWhere((b) => b.id == 'ink-v1').size, 17);
      expect(
        shelf.brushes.singleWhere((b) => b.id == custom['id']).name,
        'My custom tip',
      );
      shelf.categories.remove('Paint 2');
      shelf.brushes
              .singleWhere((b) => b.id == 'paint-wash-v1')
              .dynamics!
              .values['charge'] =
          .27;
      await shelf.save();
      final restored = await BrushPreferences.load(dir);
      expect(restored.categories.keys, ['Paint', 'Mine']);
      expect(
        restored.brushes
            .singleWhere((b) => b.id == 'paint-wash-v1')
            .dynamics!
            .value('charge'),
        .27,
      );
    },
  );

  test('factory brushes transport pigment, exchange and replay without changing pixels', () async {
    final brushes = paintPresets();
    final pack = decodeBrushFile(encodeBrushFile(brushes, group: 'Paint'));
    expect(pack.group, 'Paint');
    final previews = <String>{};
    for (final (i, b) in brushes.indexed) {
      expect(b.dynamics!.wetPaint, true);
      expect(b.stampPreview, false);
      final preview = await renderBrushSample(b);
      expect(preview.any((v) => v != 0), true);
      previews.add(base64Encode(preview));
      final doc = stroke(b);
      final expected = pixels(doc);
      final tail = [for (int y = 40; y <= 56; y++) doc.read(128, y) & 255];
      expect(tail.any((v) => v > 0), true, reason: b.name);
      expect(pixels(stroke(pack.brushes[i])), expected);
      final edit = doc.editLastStroke()!;
      expect(await edit.preview(), true);
      expect(pixels(doc), expected);
      edit.cancel();
      doc.undo();
      expect(pixels(doc), pixels(stripe()));
      doc.redo();
      expect(pixels(doc), expected);
      b.dynamics!.values['pull'] = 0;
      expect(stroke(b).read(128, 48) & 255, 0);
      b.dynamics!.wetPaint = false;
      expect(pixels(stroke(b)), isNot(expected));
    }
    expect(previews, hasLength(4));
  });

  for (final size in [const Size(390, 844), const Size(1180, 800)]) {
    testWidgets('Paint opens and mixes on the drawing layer at $size', (
      t,
    ) async {
      final view = CanvasSnapshot(t);
      await view.open(stripe());
      final dynamic editor = t.state(find.byType(DrawingPage));
      for (int i = 0; i < 180 && editor.brushPrefs == null; i++) {
        await view.cycle();
      }
      final shelf = editor.brushPrefs as BrushPreferences;
      expect(shelf.categories['Paint'], starterTipGroups['Paint']);
      await t.binding.setSurfaceSize(size);
      await t.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      final first = find.byKey(
        const ValueKey('tip-button-category:Pens & Pencils'),
      );
      await tap(first);
      if (find.byType(TipGroupPicker).evaluate().isEmpty) await tap(first);
      await tap(find.byTooltip('Open tip library'));
      final list = t.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      list.scrollController!.jumpTo(
        list.scrollController!.position.maxScrollExtent,
      );
      await t.pumpAndSettle();
      final chosen = find.byKey(
        const ValueKey('expanded-Paint-paint-mixer-v1'),
      );
      await t.ensureVisible(chosen);
      await t.pumpAndSettle();
      await tap(chosen);
      await tap(find.byTooltip('Collapse library'));
      await tap(find.byKey(const ValueKey('tip-button-category:Paint')));
      expect(find.byType(TipGroupPicker), findsNothing);
      final Sketch doc = editor.doc;
      expect(doc.activeBrush!.id, 'paint-mixer-v1');
      doc
        ..size = 20
        ..color = 0xffff0000;
      final pen = await t.startGesture(
        view.screen(50, 48),
        kind: PointerDeviceKind.stylus,
      );
      for (int i = 1; i <= 16; i++) {
        await pen.moveTo(view.screen(50 + 10.0 * i, 48));
        await t.pump(const Duration(milliseconds: 16));
      }
      await pen.up();
      await t.pumpAndSettle();
      expect(doc.read(128, 48) & 255, greaterThan(0));
      doc.undo();
      expect(doc.read(128, 48), 0);
      await view.close();
    });
  }
}
