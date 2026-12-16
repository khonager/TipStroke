import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/brush_shelf.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';

class _TestShelf extends BrushPreferences {
  _TestShelf(List<LibraryBrush> brushes) : super(File('unused'), brushes);
  @override
  Future<void> save() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('nibs can sit between presets after sorting and reopening', () async {
    final dir = Directory.systemTemp.createTempSync('tip-order');
    addTearDown(() => dir.deleteSync(recursive: true));
    final prefs = await BrushPreferences.load(dir);
    const nibs = [DrawingTool.pencil, InkNib.direct];
    final order = prefs.drawingOrder(nibs);
    final firstBrush = order[2] as LibraryBrush;
    prefs.arrangeDrawingTips(nibs, [
      firstBrush,
      InkNib.direct,
      DrawingTool.pencil,
    ]);
    await prefs.save();
    final restored = await BrushPreferences.load(dir);
    final next = restored.drawingOrder(nibs);
    expect((next.first as LibraryBrush).id, firstBrush.id);
    expect(next[1], InkNib.direct);
    expect(next[2], DrawingTool.pencil);
  });
  test(
    'hide, reorder and restore preserve pins, groups and hidden built-in nibs',
    () async {
      final dir = Directory.systemTemp.createTempSync('hidden-tips');
      addTearDown(() => dir.deleteSync(recursive: true));
      final p = await BrushPreferences.load(dir);
      final first = p.pinnedTips.first;
      p.category('Keep');
      p.categories['Keep']!.add(first.id);
      p.favorites.add(first.id);
      p.setHidden(first, true);
      p.setHidden(InkNib.direct, true);
      expect(p.brushesIn(null), isNot(contains(first)));
      expect(p.brushesIn('/stars'), isNot(contains(first)));
      expect(p.brushesIn('/pins'), isNot(contains(first)));
      expect(p.brushesIn('Keep'), isEmpty);
      expect(p.assignPin(0, 'jetpack-soft-v1'), isTrue);
      expect(p.pinnedTips.first.id, 'jetpack-soft-v1');
      final all = p.brushesIn(null);
      p.moveInShelf(null, all.last.id, all.first.id);
      await p.save();
      final restored = await BrushPreferences.load(dir);
      expect(restored.isHidden(InkNib.direct), isTrue);
      expect(restored.brushesIn(null).first.id, all.last.id);
      final hidden = restored.brushesIn(BrushPreferences.hiddenSection).single;
      expect(hidden.id, first.id);
      restored.setHidden(hidden, false);
      expect(restored.pinnedTips.first, hidden);
      expect(restored.brushesIn('Keep'), [hidden]);
      expect(restored.brushesIn('/stars'), contains(hidden));
    },
  );
  test(
    'only the bundled outline upgrades to soap, preserving pressure and size',
    () async {
      final dir = Directory.systemTemp.createTempSync('bubbles-upgrade');
      addTearDown(() => dir.deleteSync(recursive: true));
      final p = await BrushPreferences.load(dir);
      final tip = p.brushes.firstWhere((b) => b.name == 'Bubbles');
      tip.changeStyle(TipStyle.bubble);
      tip.size = 88;
      tip.minWidth = .31;
      final copy = p.create('Custom outline', tip);
      await p.save();
      final data = jsonDecode(p.file.readAsStringSync()) as Map;
      data.remove('soapBubble');
      data['bubbleOutline'] = true;
      p.file.writeAsStringSync(jsonEncode(data));
      final next = await BrushPreferences.load(dir);
      final upgraded = next.brushes.firstWhere((b) => b.id == tip.id);
      expect(upgraded.style, TipStyle.soap);
      expect(upgraded.size, 88);
      expect(upgraded.minWidth, .31);
      expect(
        next.brushes.firstWhere((b) => b.id == copy.id).style,
        TipStyle.bubble,
      );
    },
  );
  testWidgets('hide and restore from quick chooser', (t) async {
    final p = _TestShelf(
      LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      ),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushShelf(
            library: p,
            active: null,
            position: TipChooserPosition(null),
            builtIns: const {InkNib.direct: 'Direct round'},
          ),
        ),
      ),
    );
    for (final name in ['Hide tip', 'Show tip']) {
      await t.tap(find.byTooltip('Actions for Direct round'));
      await t.pumpAndSettle();
      await t.tap(find.text(name));
      await t.pumpAndSettle();
      if (name == 'Hide tip') {
        expect(find.text('Direct round'), findsNothing);
        final chip = find.widgetWithText(ChoiceChip, 'Hidden');
        await t.ensureVisible(chip);
        await t.tap(chip);
        await t.pumpAndSettle();
      }
      expect(find.text('Direct round'), findsOneWidget);
    }
    await t.pumpWidget(const SizedBox.shrink());
  });
}
