import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/color_tools.dart';
import 'package:ink_lab/tip_icon.dart';

void main() {
  testWidgets(
    'personal Average stays visible and press feedback stays in its button',
    (t) async {
      final directory = Directory.systemTemp.createTempSync('average-icon');
      addTearDown(() => directory.deleteSync(recursive: true));
      final library = IconLibrary(directory);
      const average = TipIcon(Icons.blur_on);
      await t.runAsync(() async {
        final mask = await rootBundle.load('assets/icons/light-pen.png');
        await library.apply(average.iconId, Uint8List.sublistView(mask));
      });
      final shelf = ArtistColors()..configureSlots(3);
      final key = GlobalKey();
      await t.pumpWidget(
        IconScope(
          notifier: library,
          child: MaterialApp(
            home: Center(
              child: RepaintBoundary(
                key: key,
                child: Material(
                  color: Colors.black,
                  child: StatefulBuilder(
                    builder: (_, update) => QuickColorShelf(
                      colors: shelf,
                      drawn: const [],
                      selected: 0xff223344,
                      openPicker: () {},
                      onSourceChanged: () => update(shelf.switchSource),
                      onSelected: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final target = find.byTooltip('Average');
      final raw = find.descendant(of: target, matching: find.byType(RawImage));
      final glyph = find.descendant(
        of: target,
        matching: find.byType(RichText),
      );
      // Show the stock glyph during a cold decode, then the personal mask.
      expect(glyph, findsOneWidget);
      final image = t.widget<Image>(
        find.descendant(of: target, matching: find.byType(Image)),
      );
      await t.runAsync(() => precacheImage(image.image, t.element(target)));
      await t.pump();
      expect(t.widget<RawImage>(raw).image, isNotNull);
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      expect(glyph, findsNothing);
      final bounds = t.getRect(target).shift(-t.getTopLeft(find.byKey(key)));
      Future<List<int>> outside() async => (await t.runAsync(() async {
        final frame = await boundary.toImage();
        final pixels = (await frame.toByteData())!;
        frame.dispose();
        return [
          for (int y = 0; y < boundary.size.height.floor(); y++)
            for (int x = 0; x < boundary.size.width.floor(); x++)
              if (!bounds.contains(Offset(x.toDouble(), y.toDouble())))
                pixels.getUint32(4 * (y * boundary.size.width.ceil() + x)),
        ];
      }))!;
      final baseline = await outside();
      for (var i = 0; i < 8; i++) {
        await t.tap(find.byTooltip(i.isEven ? 'Average' : 'Recent colors'));
        await t.pump(const Duration(milliseconds: 32));
        expect(shelf.useRecent, i.isEven);
        final pixels = await outside();
        expect(
          listEquals(pixels, baseline),
          isTrue,
          reason: 'Paint escaped the source switch on tap $i',
        );
      }
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'color overlay leaves artwork visible and works with a short keyboard',
    (t) async {
      final shelf = ArtistColors();
      final results = <int?>[];
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetViewInsets);
      Future<void> open() async {
        await t.tap(find.text('Choose'));
        await t.pumpAndSettle();
      }

      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () async => results.add(
                    await chooseArtistColor(context, 0xff225588, shelf, anchor: context),
                  ),
                  child: const Text('Choose'),
                ),
              ),
            ),
          ),
        ),
      );
      t.view.physicalSize = const Size(1024, 768);
      await t.pumpAndSettle();
      await open();
      final panel = find.byKey(const ValueKey('color-palette'));
      expect(t.getRect(panel).left, greaterThan(512));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(results, [null]);
      t.view.physicalSize = const Size(390, 844);
      await t.pumpAndSettle();
      await open();
      expect(t.getRect(panel).top - t.getRect(find.text('Choose')).bottom, inInclusiveRange(0, 40));
      expect(find.text('Use color'), findsNothing);
      await t.tap(find.byTooltip('Close colors'));
      await t.pumpAndSettle();
      expect(results, [null, null]);
      await open();
      await t.enterText(find.byType(TextField), '3366BB');
      await t.tapAt(const Offset(20, 100));
      await t.pumpAndSettle();
      expect(results.last, 0xff3366bb);
      expect(shelf.previousPickerColor, 0xff225588);
      t.view.physicalSize = const Size(690, 320);
      await t.pumpAndSettle();
      await open();
      await t.tap(find.byType(TextField));
      t.view.viewInsets = const FakeViewPadding(bottom: 190);
      await t.pumpAndSettle();
      expect(t.getRect(panel).bottom, lessThanOrEqualTo(130));
      await t.enterText(find.byType(TextField), 'invalid');
      await t.pump();
      expect(find.text('Enter six hex digits'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'A74572');
      await t.pump();
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await t.pumpAndSettle();
      expect(results.last, 0xffa74572);
      expect(panel, findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'swatch source switches between labeled Average and history buttons',
    (t) async {
      final shelf = ArtistColors();
      await t.pumpWidget(
        MaterialApp(
          home: Material(
            child: StatefulBuilder(
              builder: (_, update) => QuickColorShelf(
                colors: shelf,
                drawn: const [0xff775544],
                selected: 0xff223344,
                openPicker: () {},
                onSourceChanged: () => update(shelf.switchSource),
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.blur_on), findsOneWidget);
      expect(find.byTooltip('Average'), findsOneWidget);
      await t.tap(find.byTooltip('Average'));
      await t.pump();
      expect(find.byIcon(Icons.history), findsOneWidget);
      expect(find.byTooltip('Recent colors'), findsOneWidget);
      await t.tap(find.byTooltip('Recent colors'));
      await t.pump();
      expect(find.byIcon(Icons.blur_on), findsOneWidget);
    },
  );
}
