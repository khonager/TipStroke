import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/color_tools.dart';
import 'package:ink_lab/document_settings.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  final copies = <String>[];
  setUp(() {
    copies.clear();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        copies.add(call.arguments['text']);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  });
  testWidgets(
    'only a second tap copies the active representation and keeps the picker open',
    (t) async {
      final shelf = ArtistColors();
      await t.binding.setSurfaceSize(const Size(360, 740));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => chooseArtistColor(context, 0xffff0033, shelf),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      Future<void> tap(String tooltip) async {
        await t.tap(find.byTooltip(tooltip));
        await t.pumpAndSettle();
      }

      await tap('Wheel');
      expect(copies, ['hsv(348, 100%, 100%)']);
      await tap('Classic');
      expect(copies, hasLength(1));
      await tap('Classic');
      expect(copies.last, 'hsv(348, 100%, 100%)');
      await tap('Values');
      expect(copies, hasLength(2));
      final hex = find.widgetWithText(TextField, 'Hex');
      await t.enterText(hex, '883c4f');
      await t.pumpAndSettle();
      await tap('Values');
      expect(copies.last, 'rgb(136, 60, 79)');
      await tap('Copy hex color');
      expect(copies.last, '#883C4F');
      await tap('Harmony');
      expect(copies, hasLength(4));
      await tap('Harmony');
      expect(copies.last, '#883C4F');
      expect(shelf.mode, 'Harmony');
      await t.enterText(hex, 'ff');
      await t.pumpAndSettle();
      await tap('Copy hex color');
      expect(copies, hasLength(5));
      await tap('Harmony');
      expect(copies, hasLength(5));
      await tap('Close colors');
    },
  );

  testWidgets('paper picker preserves the displayed alpha in hex', (t) async {
    final doc = Sketch();
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDocumentSettings(context, doc, () {}),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Canvas background'));
    await t.pumpAndSettle();
    final hex = find.widgetWithText(TextField, 'Hex color');
    await t.enterText(hex, '801234ab');
    await t.pumpAndSettle();
    final copy = find.byTooltip('Copy hex color');
    await t.ensureVisible(copy);
    await t.tap(copy);
    await t.pumpAndSettle();
    expect(copies, ['#801234AB']);
    expect(doc.backgroundColor, 0xffffffff);
  });
}
