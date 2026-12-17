import 'support/arrange.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_shelf.dart';
import 'package:ink_lab/brush_library_panel.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/sketch.dart';

class _ChooserPreferences extends BrushPreferences {
  _ChooserPreferences(List<LibraryBrush> stock) : super(File('unused'), stock);

  @override
  Future<void> save() async {}
}

void main() {
  late List<LibraryBrush> stock;
  setUp(
    () => stock = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    ),
  );
  test('every stock tip can change style, round-trip and reset', () {
    for (final brush in stock) {
      final original = brush.package();
      final style = brush.style;
      for (final next in TipStyle.values) {
        brush.changeStyle(next);
        expect(brush.style, next);
        expect(brush.size, next == TipStyle.pixel
            ? (original['size'] as double).round().clamp(1, 32) : original['size']);
        final saved = LibraryBrush.fromPackage(original)
          ..restore(jsonDecode(jsonEncode(brush.preferences())));
        expect(saved.style, next);
        final copy = decodeBrushFile(encodeBrushFile([saved])).brushes.single;
        expect(copy.style, next);
        expect(copy.id, brush.id);
        expect(copy.package(), brush.package());
        brush.reset();
        expect(brush.package(), original);
        expect(brush.style, style);
      }
    }
  });

  test('a tuned factory tip reopens with its style and original reset', () async {
    final dir = Directory.systemTemp.createTempSync('studio-reopen');
    addTearDown(() => dir.deleteSync(recursive: true));
    final prefs = BrushPreferences(File('${dir.path}/brushes.json'), stock);
    final tip = stock.firstWhere((b) => b.id == 'jetpack-graphite-v1');
    final original = tip.package();
    tip.changeStyle(TipStyle.stamp);
    tip.shape = 'BRISTLES';
    tip.grainType = 'PAPER';
    await prefs.save();
    final library = await BrushPreferences.load(dir);
    final restored = library.brushes.singleWhere((b) => b.id == tip.id);
    expect(restored.package(), tip.package());
    restored.reset();
    expect(restored.package(), original);
  });

  test('replacing a default discards incompatible fields', () {
    final brush = stock.firstWhere((b) => b.style == TipStyle.stamp);
    brush.changeStyle(TipStyle.ink);
    brush.inkTexture = 'GRAPHITE';
    brush.saveDefault();
    brush.changeStyle(TipStyle.airbrush);
    brush.reset();
    expect(brush.graphite, isTrue);
    expect(brush.source.containsKey('stamp'), isFalse);
    expect(LibraryBrush.fromPackage(brush.source).style, TipStyle.ink);
  });

  testWidgets('switching styles keeps draft grain and Cancel restores the original', (t) async {
    final brush = stock.firstWhere((b) => b.id == 'manga-dots-10-v1');
    final original = brush.package();
    await t.pumpWidget(const MaterialApp(home: Scaffold()));
    final result = tuneLibraryBrush(
      t.element(find.byType(Scaffold)), brush, true, (_) {}, () {},
    );
    await t.pumpAndSettle();
    Future<void> choose(TipStyle style) async {
      await t.tap(find.byType(DropdownButtonFormField<TipStyle>));
      await t.pumpAndSettle();
      await t.tap(find.text(style.label).last);
      await t.pumpAndSettle();
      expect(brush.style, style);
    }
    brush.grainDepth = .31;
    await choose(TipStyle.pencil);
    await choose(TipStyle.stamp);
    expect(brush.grainDepth, .31);
    expect(brush.mask, isNotNull);
    await choose(TipStyle.ink);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(await result, isFalse);
    expect(brush.package(), original);
  });

  testWidgets('reopening a chooser restores the query and the other tool keeps its own section', (t) async {
    final prefs = BrushPreferences(File('unused'), stock);
    final drawing = TipChooserPosition('/pins'), eraser = TipChooserPosition(null);
    Future<void> open(TipChooserPosition position) async {
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(MaterialApp(home: Scaffold(body: BrushShelf(
        library: prefs, active: stock.first, position: position,
        forPin: position == drawing, erasing: position == eraser,
      ))));
    }
    await open(drawing);
    await t.tap(find.text('All'));
    await t.pump();
    await t.enterText(find.byType(TextField), 'Jetpack');
    await open(eraser);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    await open(drawing);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 'Jetpack');
    expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'All')).selected, isTrue);
    await t.tap(find.text('Pinned'));
    await t.pump();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('favorite and reorder a pinned tip without leaving the chooser', (t) async {
    final prefs = _ChooserPreferences(stock);
    final first = prefs.pinnedTips.first;
    final second = prefs.pinnedTips[1];
    var updates = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: BrushShelf(
      library: prefs, active: first, forPin: true, centered: true,
      onPinsChanged: () => updates++,
    ))));
    await t.tap(find.text('Pinned'));
    await t.pump();
    Future<void> choose(String action) async {
      await t.tap(find.byTooltip('Actions for ${first.name}'));
      await t.pumpAndSettle();
      await t.tap(find.text(action));
      await t.pumpAndSettle();

    }
    await choose('Add to favorites');
    expect(prefs.favorites, contains(first.id));
    await t.tap(find.byTooltip('Arrange pinned tips'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    expect(find.byType(Dialog), findsOneWidget);
    final from = find.byKey(ValueKey('pin-${first.id}'));
    final to = find.byKey(ValueKey('pin-${second.id}'));
    await t.dragFrom(t.getCenter(from), t.getCenter(to) - t.getCenter(from));
    await t.pumpAndSettle();
    expect(updates, 1);
    expect(prefs.pinnedTips[1].id, first.id);
    await t.tap(find.byTooltip('Done arranging'));
    await t.pumpAndSettle();
    expect(prefs.pinnedTips[1].id, first.id);
    await t.tap(find.text('Favorites'));
    await t.pump();
    await choose('Remove from favorites');
    expect(find.text('No matching brushes.'), findsOneWidget);
    expect(find.text('Choose drawing tip'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pinned tip chooser filters swatches and opens the full library', (tester) async {
    final prefs = BrushPreferences(File('unused'), stock);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: BrushShelf(
      library: prefs, active: stock.first, forPin: true, centered: true,
    ))));
    expect(find.text('Choose drawing tip'), findsOneWidget);
    expect(tester.getSize(find.byType(GridView)).width, lessThanOrEqualTo(640));
    expect(find.byType(GridView), findsOneWidget);
    expect(find.byTooltip('Create tip'), findsNothing);
    await tester.tap(find.text('All'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Jetpack Round');
    await tester.pump();
    expect(find.byType(ListTile), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Round'), findsOneWidget);
    await tester.tap(find.text('Library'));
    await tester.pump();
    expect(find.byTooltip('Create tip'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Jetpack Round'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'one Tip Studio creates different marks and saves only on Done',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('tip-templates');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), stock);
      final equipped = <LibraryBrush>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushShelf(
              library: prefs,
              active: stock.first,
              onTipSaved: equipped.add,
            ),
          ),
        ),
      );
      for (final (label, accept) in [
        ('Pencil', false),
        ('Shape & grain', true),
        ('Ink', true),
      ]) {
        await tester.tap(find.byTooltip('Create tip'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Tip Studio'), findsOneWidget);
        if (label != 'Shape & grain') {
          await tester.tap(find.byType(DropdownButtonFormField<TipStyle>));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(find.text(label).last);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        }
        final priorCount = equipped.length;
        await tester.tap(find.text(accept ? 'Done' : 'Cancel'));
        await tester.pump(const Duration(milliseconds: 400));
        for (
          int i = 0;
          i < 250 &&
              (tester.widget<IconButton>(find.byWidgetPredicate(
                    (w) => w is IconButton && w.tooltip == 'Create tip',
                  )).onPressed == null ||
                  (accept && equipped.length == priorCount));
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 4)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        if (!accept) {
          expect(prefs.custom, isEmpty);
          expect(equipped, isEmpty);
        } else {
          expect(equipped, hasLength(priorCount + 1));
          expect(equipped.last.id, prefs.custom.last);
        }
      }
      final saved = (await tester.runAsync(() => BrushPreferences.load(dir)))!;
      final tips = saved.brushes
          .where((b) => saved.custom.contains(b.id))
          .toList();
      expect(tips.map((b) => b.name), ['New tip', 'New tip']);
      expect(tips.first.dynamics, isNotNull);
      expect(tips.first.flow, .7);
      expect(tips.last.configurableInk, isTrue);
      expect(tips.every((b) => b.size == 32 && saved.ownsDefault(b)), isTrue);
    },
  );
  testWidgets(
    'studio preserves large imported sizes and reaches the native limits',
    (tester) async {
      final brush = stock.first..size = 2048;
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final result = tuneLibraryBrush(
        tester.element(find.byType(Scaffold)),
        brush,
        true,
        (_) {},
        () {},
      );
      await tester.pumpAndSettle();
      final slider = tester.widget<Slider>(find.byType(Slider).first);
      expect(slider.semanticFormatterCallback!(slider.value), '2048 pixels');
      slider.onChanged!(0);
      expect(brush.size, 2);
      slider.onChanged!(1);
      expect(brush.size, 65536);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await result, isFalse);
      expect(brush.size, 2048);
    },
  );
  testWidgets(
    'only accepting the owned tip default changes its reset across reopen',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('tip-default');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), stock);
      final brush = prefs.create('My pen', stock.first);
      final initial = brush.size;
      final altered = initial == 31 ? 32.0 : 31.0;
      expect(prefs.ownsDefault(stock.first), isFalse);
      expect(prefs.ownsDefault(brush), isTrue);
      expect(
        prefs.ownsDefault(prefs.importFile(encodeBrushFile([brush])).single),
        isFalse,
      );
      late BuildContext host;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              host = c;
              return const Scaffold();
            },
          ),
        ),
      );
      for (final accept in [false, true]) {
        brush.size = altered;
        final result = tuneLibraryBrush(
          host,
          brush,
          true,
          (_) {},
          () {},
          canReplaceDefault: prefs.ownsDefault(brush),
        );
        await tester.pumpAndSettle();
        final toggle = find.text('Use these settings as my default');
        await tester.scrollUntilVisible(
          toggle,
          260,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(toggle);
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        await tester.tap(find.text(accept ? 'Done' : 'Cancel'));
        await tester.pumpAndSettle();
        expect(await result, accept);
        brush.reset();
        expect(brush.size, accept ? altered : initial);
      }
      brush.size = 62;
      await tester.runAsync(() => prefs.save());
      final reopened = (await tester.runAsync(
        () => BrushPreferences.load(dir),
      ))!;
      final restored = reopened.brushes.singleWhere((b) => b.id == brush.id);
      expect(reopened.ownsDefault(restored), isTrue);
      expect(restored.size, 62);
      restored.reset();
      expect(restored.size, altered);
    },
  );
  test(
    'imported category names can match actions and retain order after rename',
    () async {
      final dir = Directory.systemTemp.createTempSync('tip-groups');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), stock);
      prefs.category('Ink');
      final added = prefs.importFile(
        encodeBrushFile([stock.first], group: ' /pins '),
      );
      final imported = BrushPreferences.categorySection('/pins');
      expect(prefs.brushesIn(imported), added);
      expect(prefs.brushesIn('/pins'), isNot(contains(added.single)));
      prefs.renameCategory('/pins', '/share');
      prefs.moveCategory('/share', -1);
      expect(
        () => prefs.renameCategory('/share', 'INK'),
        throwsFormatException,
      );
      await prefs.save();
      final reopened = await BrushPreferences.load(dir);
      expect(reopened.categories.keys, ['/share', 'Ink']);
      expect(
        reopened
            .brushesIn(BrushPreferences.categorySection('/share'))
            .single
            .id,
        added.single.id,
      );
    },
  );
  testWidgets(
    'tip name, author and description apply together and cancel cleanly',
    (tester) async {
      final tip = LibraryBrush.fromPackage(stock.first.package());
      final original = tip.name;
      late BuildContext host;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              host = context;
              return const Scaffold();
            },
          ),
        ),
      );
      for (final accept in [false, true]) {
        final result = tuneLibraryBrush(
          host,
          tip,
          true,
          (_) {},
          () {},
          editMetadata: true,
        );
        await tester.pumpAndSettle();
        final inputs = find.byType(TextFormField);
        await tester.enterText(inputs.at(0), 'Fine nib');
        await tester.enterText(inputs.at(1), 'A. Artist');
        await tester.drag(find.byType(ListView), const Offset(0, -160));
        await tester.pumpAndSettle();
        await tester.enterText(inputs.at(2), 'A fine everyday line.');
        tester.testTextInput.hide();
        final button = find.text(accept ? 'Done' : 'Cancel');
        expect(button.hitTestable(), findsOneWidget);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(await result, accept);
        expect(tip.name, accept ? 'Fine nib' : original);
        if (accept) {
          final saved = decodeBrushFile(encodeBrushFile([tip])).brushes.single;
          expect(saved.source['author'], 'A. Artist');
          expect(saved.source['description'], 'A fine everyday line.');
        }
      }
    },
  );
  testWidgets(
    'category member search keeps membership changes provisional until Done',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('brush-group-members');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(
        File('${dir.path}/brushes.json'),
        stock.take(4).toList(),
      );
      prefs.category('/share');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushShelf(library: prefs, active: stock.first),
          ),
        ),
      );
      await tester.ensureVisible(find.text('/share'));
      await tester.tap(find.text('/share'));
      await tester.pump();
      for (final accept in [false, true]) {
        await tester.tap(find.byTooltip('Manage /share'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose brushes'));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        final dialog = find.byType(AlertDialog);
        await tester.enterText(
          find.descendant(of: dialog, matching: find.byType(TextField)),
          stock.first.name,
        );
        await tester.pump();
        await tester.tap(
          find.descendant(
            of: dialog,
            matching: find.widgetWithText(CheckboxListTile, stock.first.name),
          ),
        );
        await tester.pump();
        expect(prefs.categories['/share'], isEmpty);
        await tester.tap(
          accept
              ? find.widgetWithText(FilledButton, 'Done')
              : find.widgetWithText(TextButton, 'Cancel'),
        );
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 4)),
          );
          if (find.byType(LinearProgressIndicator).evaluate().isEmpty) break;
        }
        expect(prefs.categories['/share'], accept ? [stock.first.id] : isEmpty);
      }
    },
  );
  test('pack import checks the category limit before installing any tips', () {
    final prefs = BrushPreferences(File('unused'), [...stock]);
    prefs.category('Studio');
    final members = prefs.categories['Studio']!;
    members.addAll(
      List.generate(maxBrushPackMembers - 1, (i) => 'existing-$i'),
    );
    final count = prefs.brushes.length;
    expect(
      () => prefs.importFile(
        encodeBrushFile(stock.take(2).toList(), group: 'Studio'),
      ),
      throwsFormatException,
    );
    expect(prefs.brushes.length, count);
    expect(prefs.custom, isEmpty);
    expect(members.length, maxBrushPackMembers - 1);
    final imported = prefs.importFile(
      encodeBrushFile([stock.first], group: 'Studio'),
    );
    expect(members.length, maxBrushPackMembers);
    expect(members.last, imported.single.id);
  });
  testWidgets('manage another tip without changing the selected brush', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('brush-membership');
    addTearDown(() => dir.deleteSync(recursive: true));
    final prefs = BrushPreferences(
      File('${dir.path}/brushes.json'),
      stock.take(2).toList(),
    );
    prefs.category('Inks');
    prefs.category('Studio');
    final members = prefs.categories['Studio']!;
    members.addAll(
      List.generate(maxBrushPackMembers - 1, (i) => 'existing-$i'),
    );
    members.add(stock.first.id);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushShelf(library: prefs, active: stock.first),
        ),
      ),
    );
    Future<void> open(LibraryBrush brush) async {
      await tester.tap(find.byTooltip('Categories for ${brush.name}'));
      await tester.pumpAndSettle();
    }

    Future<void> done() async {
      await tester.tap(find.widgetWithText(TextButton, 'Done'));
      await tester.pumpAndSettle();
    }

    Finder category(String name) => find.widgetWithText(CheckboxListTile, name);
    await open(stock[1]);
    expect(
      tester.widget<CheckboxListTile>(category('Studio')).onChanged,
      isNull,
    );
    await done();
    await open(stock.first);
    expect(tester.widget<CheckboxListTile>(category('Studio')).value, isTrue);
    await tester.tap(category('Studio'));
    await tester.pump();
    expect(members.length, maxBrushPackMembers - 1);
    await done();
    await open(stock[1]);
    await tester.tap(category('Studio'));
    await tester.pump();
    await tester.tap(category('Inks'));
    await tester.pump();
    expect(tester.widget<CheckboxListTile>(category('Studio')).value, isTrue);
    expect(tester.widget<CheckboxListTile>(category('Inks')).value, isTrue);
    await done();
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
      if (prefs.file.existsSync()) {
        final saved = jsonDecode(prefs.file.readAsStringSync());
        if ((saved['categories']['Inks'] as List).contains(stock[1].id)) break;
      }
    }
    final saved = jsonDecode(prefs.file.readAsStringSync());
    expect(saved['categories']['Studio'], contains(stock[1].id));
    expect(saved['categories']['Inks'], contains(stock[1].id));
    expect(members.last, stock[1].id);
    expect(
      tester.widget<ListTile>(find.byKey(ValueKey(stock.first.id))).selected,
      isTrue,
    );
  });
  testWidgets(
    'manage empty groups, reorder and change dock visibility without changing the open category',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('brush-groups');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), stock);
      prefs.category('Paint');
      prefs.categories['Paint']!.add(stock.first.id);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushShelf(
              library: prefs,
              active: stock.first,
              initialCategory: 'Paint',
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Manage brush categories'));
      await tester.pumpAndSettle();
      Future<void> waitForSave() async {
        final done = find.byWidgetPredicate(
          (w) => w is IconButton && w.tooltip == 'Done' && w.onPressed != null,
        );
        for (var i = 0; i < 80; i++) {
          await tester.pump(const Duration(milliseconds: 25));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 4)),
          );
          if (done.evaluate().isNotEmpty) break;
        }
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byTooltip('Create category'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.enterText(find.byType(TextFormField), 'Fine tips');
      await tester.tap(find.text('Save'));
      await waitForSave();
      expect(prefs.categories['Fine tips'], isEmpty);
      await tester.tap(find.byTooltip('Arrange categories'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await dragRow(tester, 1, 0);
      await tester.tap(find.byTooltip('Save order'));
      await waitForSave();
      await tester.tap(find.byTooltip('Hide Paint from dock'));
      await waitForSave();
      await tester.tap(find.byTooltip('Done'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Paint'))
            .selected,
        true,
      );
      final reopened = (await tester.runAsync(
        () => BrushPreferences.load(dir),
      ))!;
      expect(reopened.categories.keys, ['Fine tips', 'Paint']);
      expect(reopened.dockCategories, isEmpty);
      expect(reopened.categories['Paint'], [stock.first.id]);
    },
  );
  testWidgets('search finds an imported author and reports an empty result', (
    tester,
  ) async {
    final brush = LibraryBrush.fromPackage({
      ...stock.first.package(),
      'author': 'Studio Finch',
    });
    final dir = Directory.systemTemp.createTempSync('brush-search');
    addTearDown(() => dir.deleteSync(recursive: true));
    final prefs = BrushPreferences(File('${dir.path}/brushes.json'), [
      brush,
      stock.last,
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushShelf(library: prefs, active: brush),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), ' fINch ');
    await tester.pump();
    expect(find.byKey(ValueKey(brush.id)), findsOneWidget);
    expect(find.text('Studio Finch'), findsOneWidget);
    expect(find.byKey(ValueKey(stock.last.id)), findsNothing);
    await tester.enterText(find.byType(TextField), ' tipSTROKE ');
    await tester.pump();
    expect(find.byKey(ValueKey(stock.last.id)), findsOneWidget);
    expect(find.byKey(ValueKey(brush.id)), findsNothing);
    expect(find.text('TipStroke'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'no such author');
    await tester.pump();
    expect(find.text('No matching brushes.'), findsOneWidget);
  });
  testWidgets(
    'compact landscape can scroll filters away to reach brush previews',
    (tester) async {
      tester.view.physicalSize = const Size(640, 280);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dir = Directory.systemTemp.createTempSync('brush-landscape');
      addTearDown(() => dir.deleteSync(recursive: true));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushShelf(
              library: BrushPreferences(
                File('${dir.path}/brushes.json'),
                stock,
              ),
              active: stock.first,
            ),
          ),
        ),
      );
      final search = find.byType(TextField);
      expect(search.hitTestable(), findsOneWidget);
      await tester.dragFrom(tester.getCenter(search), const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(search.hitTestable(), findsNothing);
      expect(find.byTooltip('Create tip').hitTestable(), findsOneWidget);
      expect(find.byType(ListTile).hitTestable(), findsWidgets);
      await tester.tap(find.byTooltip('Find a brush'));
      await tester.pumpAndSettle();
      expect(search.hitTestable(), findsOneWidget);
      expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [390.0, 800.0]) {
    testWidgets(
      'hold and drag reorders and saves the brush library at ${width}px',
      (tester) async {
        tester.view.physicalSize = Size(width, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final dir = Directory.systemTemp.createTempSync('brush-order');
        addTearDown(() => dir.deleteSync(recursive: true));
        final items = stock.where((b) => b.id != 'hard-airbrush-v1').take(4).toList();
        final prefs = BrushPreferences(File('${dir.path}/brushes.json'), items);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: BrushShelf(library: prefs, active: items.first),
            ),
          ),
        );
        final from = find.byKey(ValueKey(items[0].id));
        final wide = width >= 688;
        final targetIndex = wide ? 3 : 2;
        final to = find.byKey(ValueKey(items[targetIndex].id));
        final start = tester.getCenter(from), end = tester.getCenter(to);
        if (wide) {
          expect(end.dx, greaterThan(start.dx + 320));
          expect(end.dy, greaterThan(start.dy + 80));
        } else {
          expect(end.dx, start.dx);
        }
        final drag = await tester.startGesture(start);
        await tester.pump(const Duration(milliseconds: 600));
        await drag.moveBy(const Offset(0, 4));
        await tester.pump();
        for (var step = 1; step <= 12; step++) {
          await drag.moveTo(
            Offset.lerp(start, end + const Offset(0, 25), step / 12)!,
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        await tester.pump(const Duration(milliseconds: 300));
        await drag.up();
        await tester.pump(const Duration(milliseconds: 400));
        for (
          var i = 0;
          i < 50 && prefs.brushesIn(null).first.id == items[0].id;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(prefs.brushesIn(null).map((b) => b.id), [
          items[1].id,
          items[2].id,
          if (wide) items[3].id,
          items[0].id,
          if (!wide) items[3].id,
        ]);
        for (var i = 0; !prefs.file.existsSync() && i < 100; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        final saved = jsonDecode(prefs.file.readAsStringSync());
        expect(saved['libraryOrder'], prefs.brushesIn(null).map((b) => b.id));
      },
    );
  }
  testWidgets(
    'a tablet brush drag scrolls to later tips and releases outside without reordering',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dir = Directory.systemTemp.createTempSync('brush-grid-edge');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), stock);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushShelf(library: prefs, active: stock.first),
          ),
        ),
      );
      final scroll = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      final original = prefs.brushesIn(null).map((b) => b.id).toList();
      final finder = find.byKey(ValueKey(stock.first.id));
      final drag = await tester.startGesture(tester.getCenter(finder));
      await tester.pump(const Duration(milliseconds: 600));
      await drag.moveTo(
        tester.getBottomRight(find.byType(CustomScrollView)) -
            const Offset(36, 2),
      );
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(scroll.controller!.offset, greaterThan(160));
      await drag.moveTo(const Offset(2, 2));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(prefs.brushesIn(null).map((b) => b.id), original);
      expect(tester.takeException(), isNull);
    },
  );
  test(
    'favorite, category and pinned orders move independently and reopen',
    () async {
      final dir = Directory.systemTemp.createTempSync('tipstroke-brush-order');
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = await BrushPreferences.load(dir);
      final ids = stock.take(3).map((b) => b.id).toList();
      prefs.favorites.addAll(ids);
      prefs.category('Ink');
      prefs.categories['Ink']!.addAll(ids);
      expect(prefs.moveInShelf('/stars', ids.first, ids.last), isTrue);
      expect(prefs.brushesIn('/stars').map((b) => b.id), [
        ids[1],
        ids[2],
        ids[0],
      ]);
      expect(prefs.brushesIn('Ink').map((b) => b.id), ids);
      expect(prefs.moveInShelf('Ink', ids.last, ids.first), isTrue);
      expect(prefs.brushesIn('Ink').map((b) => b.id), [ids[2], ids[0], ids[1]]);
      expect(prefs.brushesIn(null).take(3).map((b) => b.id), ids);
      final pins = prefs.pinnedTips;
      expect(prefs.moveInShelf('/pins', pins.first.id, pins.last.id), isTrue);
      expect(prefs.pinnedTips, [...pins.skip(1), pins.first]);
      prefs.moveInShelf(null, ids[0], ids[2]);
      await prefs.save();
      final reopened = await BrushPreferences.load(dir);
      for (final section in [null, '/stars', '/pins', 'Ink']) {
        expect(
          reopened.brushesIn(section).map((b) => b.id),
          prefs.brushesIn(section).map((b) => b.id),
        );
      }
    },
  );
  test(
    'previous pixel favorites, category and dock assignments resolve on upgrade',
    () async {
      final dir = Directory.systemTemp.createTempSync('pixel-upgrade');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/brushes.json');
      await file.writeAsString(
        jsonEncode({
          'favorites': ['pixel-dither-v1'],
          'categories': {
            'Pixel art': ['pixel-line-v1'],
          },
          'pins': ['pixel-pencil-v1'],
        }),
      );
      final prefs = await BrushPreferences.load(dir);
      expect(
        prefs.pixelTool(prefs.brushesIn('/stars').single),
        PixelTip.dither,
      );
      expect(
        prefs.pixelTool(prefs.brushesIn('Pixel art').single),
        PixelTip.line,
      );
      expect(prefs.pixelTool(prefs.pinnedTips.first), PixelTip.pencil);
      final pencil = prefs.pinnedTips.first;
      final pack = encodeBrushFile([pencil], group: 'Pixel art');
      expect(prefs.importFile(pack).single, same(pencil));
      expect(prefs.importFile(pack).single, same(pencil));
      expect(prefs.categories['Pixel art'], [
        'pixel-line-v1',
        'pixel-pencil-v1',
      ]);
      expect(prefs.custom, isEmpty);
      // Older Flutter versions allowed a custom import to own this ID.
      await file.writeAsString(
        jsonEncode({
          'custom': [
            {
              ...stock.first.package(),
              'id': 'pixel-dither-v1',
              'name': 'My brush',
            },
          ],
        }),
      );
      final upgraded = await BrushPreferences.load(dir);
      final custom = upgraded.brushes.singleWhere(
        (b) => b.id == 'pixel-dither-v1',
      );
      expect(custom.name, 'My brush');
      expect(upgraded.pixelTool(custom), isNull);
    },
  );
  testWidgets('Share tip hands the selected editable brush to the system', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('tipstroke-share-tip');
    addTearDown(() => dir.deleteSync(recursive: true));
    final brush = stock.first;
    final shelf = BrushPreferences(File('${dir.path}/brushes.json'), [brush]);
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    String? sharedId;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final file = File((call.arguments['paths'] as List).single as String);
      expect(file.path, endsWith('.tipbrush'));
      expect(call.arguments['mimeTypes'], ['application/json']);
      sharedId = decodeBrushFile(file.readAsBytesSync()).brushes.single.id;
      return '';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushShelf(library: shelf, active: brush),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Options for ${brush.name}'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share tip'));
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      if (sharedId != null &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty)
        break;
    }
    expect(sharedId, brush.id);
  });
  test(
    'custom shape and canvas grain round-trip in the Android tip and pack formats',
    () {
      final manga = stock.firstWhere((b) => b.id == 'manga-lines-v1').package();
      final stamp =
          Map<String, dynamic>.of(manga['stamp'] as Map<String, dynamic>)
            ..['shape'] = 'IMAGE'
            ..['shapeTexture'] = {
              'width': 2,
              'height': 2,
              'coverage': base64Encode([255, 0, 255, 0]),
            };
      final tip =
          LibraryBrush.fromPackage({
              ...manga,
              'id': 'custom-split',
              'name': 'Split tip',
              'stamp': stamp,
            })
            ..opacity = .5
            ..stabilization = .4;
      final single = decodeBrushFile(encodeBrushFile([tip])).brushes.single;
      expect(single.shapeAt(-.5, 0), 1);
      expect(single.shapeAt(.5, 0), 0);
      expect(single.textureAt(128, 128), 1);
      expect(single.textureAt(128, 131), 0);
      expect(single.opacity, .5);
      expect(single.stabilization, .4);
      final encoded = encodeBrushFile([single], group: 'My screen tones');
      final fixture = File('test/fixtures/flutter_custom.tipbrushpack');
      if (Platform.environment['TIPSTROKE_EXPORT_BRUSH_FIXTURE'] == '1') {
        fixture.parent.createSync(recursive: true);
        fixture.writeAsBytesSync(encoded);
      }
      expect(
        jsonDecode(utf8.decode(encoded)),
        jsonDecode(fixture.readAsStringSync()),
      );
      final parsed = decodeBrushFile(encoded);
      expect(parsed.group, 'My screen tones');
      final s = Sketch()
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..libraryBrush = parsed.brushes.single
        ..size = 32;
      s.start(const Offset(64, 64), 1, 0, 0);
      s.finish();
      expect(s.read(56, 64) >>> 24, greaterThan(0));
      expect(s.read(72, 64), 0);
    },
  );
  test(
    'a malformed texture rejects the entire import; repeated IDs never overwrite installed tips',
    () async {
      final template = stock.firstWhere((b) => b.mask != null).package();
      final stamp = Map<String, dynamic>.of(
        template['stamp'] as Map<String, dynamic>,
      )..['grainTexture'] = {'width': 128, 'height': 2, 'coverage': 'AA=='};
      final bytes = utf8.encode(
        jsonEncode([
          template,
          {...template, 'id': 'bad', 'stamp': stamp},
        ]),
      );
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), stock);
      expect(() => prefs.importFile(bytes), throwsFormatException);
      expect(prefs.brushes.length, 15);
      expect(prefs.categories, isEmpty);
      final copy = prefs
          .importFile(encodeBrushFile([stock.first], group: 'My tips'))
          .single;
      expect(copy.id, isNot(stock.first.id));
      expect(prefs.categories['My tips'], contains(copy.id));
      prefs.favorites.add(copy.id);
      await prefs.save();
      final stored = jsonDecode(await prefs.file.readAsString()) as Map;
      expect(stored['favorites'], contains(copy.id));
      expect((stored['categories'] as Map)['My tips'], [copy.id]);
    },
  );
}
