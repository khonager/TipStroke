import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';

import 'support/grouped_library.dart';
import 'support/studio.dart';

import 'package:ink_lab/editor_chrome.dart' show tipStrokeTheme;

import 'package:ink_lab/brush_specimen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late BrushPreferences shelf;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync('studio-factory');
    shelf = await BrushPreferences.load(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'native stamp copies preserve source presets and remain portable',
    () async {
      for (final source in shelf.brushes.where((b) => b.supportsTexture)) {
        final before = jsonEncode(source.package());
        final copy = source.stampCopy();
        expect(copy.usesStamps, true, reason: source.name);
        expect(copy.style, TipStyle.stamp);
        copy.opacity = .23;
        expect(jsonEncode(source.package()), before);
        final parent =
            shelf.brushes
                .firstWhere((b) => b.name == 'Manga hatching')
                .stampCopy()
              ..secondary = copy;
        final decoded = decodeBrushFile(encodeBrushFile([parent]))
            .brushes
            .single;
        expect(decoded.secondary!.package(), copy.package());
        expect(() => parent.stampCopy(), throwsFormatException);
      }
    },
  );

  Future<void> startDraft(WidgetTester t) async {
    await libraryAction(t, 'Create tip');
    // The menu loads the template asynchronously from the Flutter asset bundle.
    for (
      int i = 0;
      i < 100 && find.text('Start from tip').evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pumpAndSettle();
  }

  testWidgets('create a dual brush from native tips, replace, undo and save', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1024, 760);
    addTearDown(t.view.reset);
    final originals = {
      for (final b in shelf.brushes) b.id: jsonEncode(b.package()),
    };
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: tipStrokeTheme(),
        home: Scaffold(
          body: libraryMenu(library: shelf, active: shelf.brushes.first),
        ),
      ),
    );
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    Future<void> pick(String action, String name) async {
      await tap(find.text(action));
      for (int i = 0; i < 100 && find.byType(Dialog).evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump(const Duration(milliseconds: 40));
      }
      await t.pumpAndSettle();
      await t.enterText(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(TextField),
            )
            .last,
        name,
      );
      await t.pumpAndSettle();
      await tap(
        find
            .descendant(of: find.byType(Dialog), matching: find.text(name))
            .last,
      );
    }

    await startDraft(t);
    await pick('Start from tip', 'Manga hatching');
    await t.enterText(
      find.widgetWithText(TextFormField, 'Tip name'),
      'Screen weave',
    );
    await tapStudio(t, 'dual-brush');
    await pick('Add second tip', 'Manga dots 50%');
    await tapStudio(t, 'combineMode-Darken');
    await tap(find.byTooltip('Show sample stroke'));
    expect(
      t.widget<StudioSurface>(find.byType(StudioSurface)).doc.tiles,
      isNotEmpty,
    );
    await pick('Replace second tip', 'Calligraphy');
    expect(find.text('Calligraphy'), findsWidgets);
    await tap(find.text('Remove second tip'));
    expect(find.text('Add second tip'), findsOneWidget);
    await tap(find.byTooltip('Undo setting change'));
    await tap(find.byTooltip('Undo setting change'));
    await tap(find.text('Done'));
    final saved = shelf.brushes.last;
    expect(saved.name, 'Screen weave');
    expect(saved.secondary!.name, 'Manga dots 50%');
    expect(saved.combineMode, 19);
    expect(saved.independentMask, isTrue);
    for (final b in shelf.brushes.where((b) => originals.containsKey(b.id))) {
      expect(jsonEncode(b.package()), originals[b.id]);
    }
    await settleWrites(t, shelf);
    await t.runAsync(() async {
      final reopened = (await BrushPreferences.load(dir)).brushes
          .singleWhere((b) => b.id == saved.id);
      final portable = decodeBrushFile(encodeBrushFile([saved])).brushes.single;
      expect(reopened.package(), portable.package());
      expect(
        await renderBrushSample(reopened),
        await renderBrushSample(portable),
      );
    });
  });
}
