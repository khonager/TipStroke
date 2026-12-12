import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/color_tools.dart';

void main() {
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
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async => results.add(
                    await chooseArtistColor(context, 0xff225588, shelf),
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
      expect(t.getRect(panel).top, greaterThan(420));
      await t.tap(find.byTooltip('Cancel color change'));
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
      final apply = find.widgetWithText(TextButton, 'Use color');
      expect(t.widget<TextButton>(apply).onPressed, isNull);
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
    'swatch source switches between labeled palette and history buttons',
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
      expect(find.byIcon(Icons.palette_outlined), findsOneWidget);
      expect(find.byTooltip('Drawing colors'), findsOneWidget);
      await t.tap(find.byTooltip('Drawing colors'));
      await t.pump();
      expect(find.byIcon(Icons.history), findsOneWidget);
      expect(find.byTooltip('Recent colors'), findsOneWidget);
      await t.tap(find.byTooltip('Recent colors'));
      await t.pump();
      expect(find.byIcon(Icons.palette_outlined), findsOneWidget);
    },
  );
}
