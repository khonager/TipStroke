import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gesture_options.dart';
import 'package:ink_lab/gesture_panel.dart';
import 'package:ink_lab/stylus_input.dart';
import 'package:ink_lab/tip_adjustments.dart';

void main() {
  testWidgets(
    'Drawing settings request only advertised Hz and restore system',
    (t) async {
      final bus =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final choices = <double>[];
      bus.setMockMethodCallHandler(StylusHost.channel, (call) async {
        expect(call.method, 'drawingRefresh');
        if (call.arguments != null) choices.add(call.arguments as double);
        return {
          'rates': [59.94, 120.0],
          'observed': 59.94,
          'selected': choices.isEmpty ? -1.0 : choices.last,
        };
      });
      addTearDown(() => bus.setMockMethodCallHandler(StylusHost.channel, null));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showGestureSettings(
                  context,
                  GestureOptions(),
                  TipAdjustments(),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String text) async {
        await t.tap(find.text(text));
        await t.pumpAndSettle();
      }

      await tap('Open');
      await tap('Drawing');
      final button = find.text('Drawing refresh rate');
      await t.scrollUntilVisible(
        button,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await tap('Drawing refresh rate');
      expect(find.text('90 Hz'), findsNothing);
      expect(find.textContaining('Android reported 59.94 Hz'), findsOneWidget);
      await t.ensureVisible(find.text('120 Hz'));
      await t.pumpAndSettle();
      await tap('120 Hz');
      await tap('Drawing refresh rate');
      expect(
        t.widget<ListTile>(find.widgetWithText(ListTile, '120 Hz')).selected,
        isTrue,
      );
      await t.ensureVisible(find.text('System default'));
      await t.pumpAndSettle();
      await tap('System default');
      expect(choices, [120.0, 0.0]);
    },
  );
}
