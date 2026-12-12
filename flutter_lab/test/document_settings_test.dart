import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/document_settings.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  testWidgets('paper picker previews on canvas and cancels without an edit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(560, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final doc = Sketch();
    var changed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  showDocumentSettings(context, doc, () => changed++),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Canvas background'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Hue and saturation wheel'), findsOneWidget);
    await tester.tap(find.byTooltip('Classic'));
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel('Saturation and brightness square'),
      findsOneWidget,
    );
    final hex = find.widgetWithText(TextField, 'Hex color');
    await tester.enterText(hex, '225588');
    await tester.pump();
    expect(doc.displayBackground, 0xff225588);
    expect(doc.backgroundColor, 0xffffffff);
    expect(doc.undoCount, 0);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(doc.displayBackground, 0xffffffff);
    expect(changed, 0);
  });

  testWidgets('edit layers and dimensions, and cancel a crop', (tester) async {
    final doc = Sketch();
    var changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  showDocumentSettings(context, doc, () => changes++),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2048 square'));
    await tester.pumpAndSettle();
    expect((doc.width, doc.height), (2048, 2048));
    await tester.tap(find.text('Add layer'));
    await tester.pumpAndSettle();
    expect((doc.layerCount, doc.activeLayer), (2, 1));
    await tester.tap(find.byTooltip('Hide layer 2'));
    await tester.pumpAndSettle();
    expect(doc.isLayerVisible(1), false);
    await tester.tap(find.text('1024 square'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((doc.width, doc.height), (2048, 2048));
    expect(changes, 3);
  });
}
