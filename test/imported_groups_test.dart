import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show FontLoader;

import 'package:flutter/rendering.dart';

import 'dart:convert';

import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/file_drops.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/editor_chrome.dart';

import 'support/grouped_library.dart';

void main() {
  late BrushPreferences prefs;
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('collection-test');
    prefs = BrushPreferences(
      File('${dir.path}/brushes.json'),
      LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      ),
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));
  test(
    'picker creates case-insensitive independent collections and nested groups',
    () async {
      final stock = prefs.brushes.first;
      final pack = (group: 'Pens', brushes: [stock]);
      prefs.category('pens');
      expect(prefs.installCollection(pack), 'Pens 2');
      expect(prefs.installCollection(pack), 'Pens 3');
      expect(prefs.categories['pens'], isEmpty);
      expect(
        prefs.categories['Pens 2']!.single,
        isNot(prefs.categories['Pens 3']!.single),
      );
      expect(prefs.favorites, isEmpty);
      final nested = LibraryBrush.fromPackage({
        ...stock.package(),
        'importedSet': 'Chalk',
        'id': 'c1',
      });
      prefs.installCollection((group: 'Ink', brushes: [stock, nested]));
      expect(prefs.categories['Chalk · Ink'], contains('c1'));
      expect(prefs.categories['Ink'], hasLength(1));
      final before = prefs.custom.length;
      while (prefs.categories.length < 63) {
        prefs.category('Test ${prefs.categories.length}');
      }
      prefs.installCollection((group: 'Ink', brushes: [stock, nested]));
      expect(prefs.custom.length, before + 2);
      expect(prefs.categories, hasLength(65));
      await prefs.save();
      final restored = await BrushPreferences.load(dir);
      expect(restored.categories, prefs.categories);
    },
  );
  test(
    'drop into a full old shelf preserves originals and isolates copies',
    () async {
      final base = prefs.brushes.first;
      final originals = [
        for (var i = 0; i < 200; i++)
          {...base.package(), 'id': 'old-$i', 'name': 'Old $i'},
      ];
      prefs.file.writeAsStringSync(
        jsonEncode({
          'custom': originals,
          'presets': {
            'old-0': {'size': 43.0},
          },
          'categories': {'Original': originals.map((b) => b['id']).toList()},
          'penId': 'old-0',
          'favorites': ['old-0'],
        }),
      );
      final shelf = await BrushPreferences.load(dir);
      final file = File('${dir.path}/Original.tipbrushpack')
        ..writeAsBytesSync(encodeBrushFile([shelf.penTip!], group: 'Original'));
      expect(await DroppedFile(file).install(shelf), 1);
      expect(await DroppedFile(file).install(shelf), 1);
      final restored = await BrushPreferences.load(dir);
      expect(restored.custom, hasLength(202));
      expect(restored.penTip!.size, 43);
      expect(restored.penTip!.source['size'], base.source['size']);
      expect(restored.favorites, ['old-0']);
      expect(restored.categories['Original'], hasLength(200));
      expect({
        'old-0',
        restored.categories['Original 2']!.single,
        restored.categories['Original 3']!.single,
      }, hasLength(3));
    },
  );
  test(
    'one undo restores order, memberships, default, pen, eraser and favorites',
    () {
      final stock = prefs.brushes.first;
      final a = prefs.create('A', stock), b = prefs.create('B', stock);
      prefs.category('Set');
      prefs.categories['Set']!.addAll([a.id, stock.id, b.id]);
      prefs.categoryDefaults['Set'] = a.id;
      prefs.favorites.add(b.id);
      prefs.penId = a.id;
      prefs.eraserId = b.id;
      final undo = prefs.removeTips({a.id, b.id, stock.id}, group: 'Set');
      expect(prefs.brushes, contains(stock));
      expect(prefs.custom, isEmpty);
      expect(prefs.penId, isNull);
      expect(undo(), true);
      expect(undo(), false);
      expect(prefs.categories['Set']!.toList(), [a.id, stock.id, b.id]);
      expect(prefs.categoryDefaults['Set'], a.id);
      expect(prefs.favorites, contains(b.id));
      expect(prefs.penId, a.id);
      expect(prefs.eraserId, b.id);
      final stale = prefs.removeTips({a.id});
      prefs.category('New');
      expect(stale(), false);
      expect(prefs.categories.containsKey('New'), true);
    },
  );
  testWidgets(
    'stationary hold, drag, selection and move persist independently',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 760);
      addTearDown(t.view.reset);
      final stock = prefs.brushes.first;
      final a = prefs.create('Sunrise', stock);
      for (final n in ['Sketch', 'Keep', 'Ink']) prefs.category(n);
      prefs.categories['Sketch']!.addAll([a.id, stock.id]);
      prefs.categories['Keep']!.add(a.id);
      final capture = Platform.environment['TIP_CAPTURE'] == '1';
      if (capture)
        await t.runAsync(() async {
          for (final f in {
            'Capture': '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
            'MaterialIcons':
                'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
          }.entries) {
            final loader = FontLoader(f.key)
              ..addFont(
                File(f.value).readAsBytes().then((b) => b.buffer.asByteData()),
              );
            await loader.load();
          }
        });
      final key = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: capture
              ? tipStrokeTheme().copyWith(
                  textTheme: tipStrokeTheme().textTheme.apply(
                    fontFamily: 'Capture',
                  ),
                )
              : tipStrokeTheme(),
          home: RepaintBoundary(
            key: key,
            child: Scaffold(
              body: libraryMenu(
                library: prefs,
                active: stock,
                initialCategory: 'Sketch',
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Finder handle(String n) => find.byKey(ValueKey('hold-group-$n'));
      await libraryAction(t, 'Manage tips');
      await t.longPress(handle('Sketch'));
      await t.pumpAndSettle();
      await tap(handle('Keep'));
      expect(find.text('2 groups'), findsOneWidget);
      if (capture) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 500)),
        );
        await t.pumpAndSettle();
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        await t.runAsync(() async {
          final img = await boundary.toImage(pixelRatio: 2);
          File('${Directory.systemTemp.path}/manage-tips.png').writeAsBytesSync(
            (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer
                .asUint8List(),
          );
          img.dispose();
        });
      }
      await tap(find.byTooltip('Remove selected groups'));
      await tap(find.text('Cancel'));
      expect(prefs.categories.length, 3);
      await tap(find.byTooltip('Remove selected groups'));
      await tap(find.text('Remove groups only'));
      expect(prefs.categories.keys, ['Ink']);
      expect(prefs.custom, contains(a.id));
      await tap(find.text('Undo'));
      await settleWrites(t, prefs);
      await libraryAction(t, 'Manage tips');
      final g = await t.startGesture(t.getCenter(handle('Sketch')));
      await t.pump(const Duration(milliseconds: 600));
      await g.moveTo(t.getCenter(handle('Keep')));
      await t.pump();
      await g.up();
      await t.pumpAndSettle();
      expect(prefs.categories.keys, ['Keep', 'Sketch', 'Ink']);
      expect(prefs.categories['Sketch'], contains(a.id));
      await tap(find.byKey(ValueKey('expanded-Sketch-${a.id}')));
      await tap(find.byKey(ValueKey('expanded-Sketch-${stock.id}')));
      expect(
        t
            .widget<TextButton>(find.widgetWithText(TextButton, 'Delete 2'))
            .onPressed,
        isNull,
      );
      await tap(find.byTooltip('Add or move tips'));
      await tap(find.text('Move').last);
      await settleWrites(t, prefs);
      final r = (await t.runAsync(() => BrushPreferences.load(dir)))!;
      expect(r.categories.keys, ['Keep', 'Sketch', 'Ink']);
      expect(r.categories['Keep'], contains(a.id));
      expect(r.categories['Sketch'], isEmpty);
      expect(r.categories['Ink'], containsAll([a.id, stock.id]));
    },
  );
  for (final size in [const Size(360, 760), const Size(1120, 820)]) {
    testWidgets(
      'bulk, cancel, undo and remove group protect stock and shared tips at $size',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.reset);
        final stock = prefs.brushes.first,
            a = prefs.create('One', stock),
            b = prefs.create('Two', stock);
        prefs.category('Sketch');
        prefs.category('Keep');
        prefs.categories['Sketch']!.addAll([stock.id, a.id, b.id]);
        prefs.categories['Keep']!.add(b.id);
        prefs.favorites.add(a.id);
        await t.pumpWidget(
          MaterialApp(
            theme: tipStrokeTheme(),
            builder: (_, child) => MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(1.35),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: libraryMenu(
                library: prefs,
                active: stock,
                initialCategory: 'Sketch',
              ),
            ),
          ),
        );
        Future<void> tap(Finder f) async {
          await t.ensureVisible(f.first);
          await t.pumpAndSettle();
          await t.tap(f.first);
          await t.pumpAndSettle();
        }

        await libraryAction(t, 'Manage tips');
        await tap(find.byKey(ValueKey('expanded-Sketch-${a.id}')));
        expect(find.text('Delete 1'), findsOneWidget);
        await tap(find.byTooltip('Select all in Sketch'));
        await tap(find.text('Delete 2'));
        await tap(find.text('Cancel'));
        expect(prefs.custom, hasLength(2));
        await tap(find.text('Delete 2'));
        await tap(find.widgetWithText(FilledButton, 'Delete 2'));
        expect(prefs.custom, isEmpty);
        await tap(find.text('Undo'));
        await settleWrites(t, prefs);
        expect(prefs.custom, hasLength(2));
        expect(prefs.favorites, contains(a.id));
        await libraryAction(t, 'Manage tips');
        await tap(find.byTooltip('Remove Sketch'));
        await tap(find.text('Cancel'));
        expect(prefs.categories.containsKey('Sketch'), true);
        await tap(find.byTooltip('Remove Sketch'));
        await tap(
          find.widgetWithText(FilledButton, 'Delete group and 1 custom tip'),
        );
        await settleWrites(t, prefs);
        final restored = (await t.runAsync(() => BrushPreferences.load(dir)))!;
        expect(restored.categories.containsKey('Sketch'), false);
        expect(restored.categories['Keep'], contains(b.id));
        expect(restored.custom, contains(b.id));
        expect(restored.custom, isNot(contains(a.id)));
        expect(restored.brushes.any((tip) => tip.id == stock.id), true);
        await libraryAction(t, 'Manage tips');
        await tap(find.byTooltip('Remove Keep'));
        await tap(find.text('Remove group only'));
        await settleWrites(t, prefs);
        expect(prefs.categories, isEmpty);
        expect(prefs.custom, contains(b.id));
      },
    );
  }
}
