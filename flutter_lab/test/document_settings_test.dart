import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/document_settings.dart';
import 'package:ink_lab/sketch.dart';

void main() {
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
