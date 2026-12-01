import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/document_settings.dart';
import 'package:ink_lab/sketch.dart';

Future<void> openLayers(
  WidgetTester tester,
  Sketch doc,
  Size size, {
  Alignment anchor = Alignment.topRight,
  double textScale = 1,
  VoidCallback? change,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: anchor,
          child: Builder(
            builder: (context) => IconButton(
              tooltip: 'Layers',
              icon: const Icon(Icons.layers_outlined),
              onPressed: () {
                final box = context.findRenderObject()! as RenderBox;
                showLayersPanel(
                  context,
                  doc,
                  change ?? () {},
                  anchor: box.localToGlobal(Offset.zero) & box.size,
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byTooltip('Layers'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'a floating tablet palette leaves the canvas visible and applies layer changes',
    (t) async {
      final doc = Sketch(width: 100, height: 100);
      var changes = 0;
      await openLayers(t, doc, const Size(1050, 740), change: () => changes++);
      final palette = find.byKey(const ValueKey('layers-palette'));
      final rect = t.getRect(palette);
      expect(rect.width, lessThan(420));
      expect(rect.left, greaterThan(600));
      expect(
        rect.top,
        greaterThanOrEqualTo(
          t.getBottomLeft(find.byTooltip('Layers', skipOffstage: false)).dy,
        ),
      );
      expect(find.text('Add layer'), findsOneWidget);
      expect(find.text('Import photo'), findsOneWidget);
      expect(find.text('Layer 1'), findsOneWidget);
      expect(find.text('Active · Paint'), findsOneWidget);
      await t.tap(find.text('Add layer'));
      await t.pumpAndSettle();
      expect((doc.layerCount, doc.activeLayer), (2, 1));
      expect(find.text('Layers (2)'), findsOneWidget);
      await t.tap(find.byTooltip('Hide layer 2'));
      await t.pumpAndSettle();
      expect(doc.isLayerVisible(1), isFalse);
      await t.tap(find.text('Layer 1'));
      await t.pumpAndSettle();
      expect(doc.activeLayer, 0);
      await t.longPress(find.text('Layer 2'));
      await t.pumpAndSettle();
      expect(doc.selectedLayerCount, 2);
      expect(find.byTooltip('Duplicate 2 selected layers'), findsOneWidget);
      await t.tap(find.byTooltip('Options for Layer 1'));
      await t.pumpAndSettle();
      expect(find.text('Layer settings'), findsOneWidget);
      await t.tap(find.text('Layer settings'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Layer name'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await t.tapAt(const Offset(60, 300));
      await t.pumpAndSettle();
      expect(palette, findsNothing);
      expect(changes, greaterThanOrEqualTo(3));
    },
  );

  testWidgets(
    'the palette opens above a bottom anchor, scrolls to the primary layer and commits opacity once',
    (t) async {
      final doc = Sketch();
      for (var i = 1; i < 20; i++) doc.addLayer();
      doc.selectLayer(0);
      await openLayers(
        t,
        doc,
        const Size(360, 640),
        anchor: Alignment.bottomRight,
      );
      final rect = t.getRect(find.byKey(const ValueKey('layers-palette')));
      expect(rect.bottom, lessThan(600));
      expect(rect.width, lessThan(330));
      expect(t.getRect(find.text('Layer 1')).bottom, lessThan(rect.bottom));
      final steps = doc.undoCount;
      final slider = find.byType(Slider);
      final start = t.getCenter(slider);
      final gesture = await t.startGesture(start);
      await gesture.moveBy(const Offset(-35, 0));
      await t.pump();
      await gesture.moveBy(const Offset(14, 0));
      await gesture.up();
      await t.pumpAndSettle();
      expect(doc.layerOpacity(0), lessThan(1));
      expect(doc.undoCount, steps + 1);
      await t.tap(find.byTooltip('Close layers'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('layers-palette')), findsNothing);
    },
  );
  testWidgets(
    'short landscape surfaces can scroll the palette on large text without overflowing',
    (t) async {
      final doc = Sketch();
      await openLayers(t, doc, const Size(568, 300), textScale: 1.55);
      final palette = find.byKey(const ValueKey('layers-palette'));
      final rect = t.getRect(palette);
      expect(rect.bottom, lessThanOrEqualTo(300));
      expect(rect.left, greaterThan(0));
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.byTooltip('Active layer settings'),
        70,
        scrollable: find
            .descendant(of: palette, matching: find.byType(Scrollable))
            .first,
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
}
