import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_log.dart';

void main() {
  testWidgets(
    'device log reads, copies, refreshes and clears only on request',
    (tester) async {
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var log = 'Previous drawing error', copied = '';
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'readEditorLog':
            return log;
          case 'clearEditorLog':
            log = 'No events recorded.';
            return null;
          case 'recordEditorError':
            log = call.arguments['event'] as String;
            return null;
          default:
            throw MissingPluginException();
        }
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData')
          copied = call.arguments['text'] as String;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: EditorLogDialog())),
      );
      await tester.pumpAndSettle();
      expect(find.text(log), findsOneWidget);
      expect(calls, ['readEditorLog']);
      await tester.tap(find.byTooltip('Copy log'));
      await tester.pump();
      expect(copied, log);
      await recordEditorError(
        'Saving sketch',
        StateError('Disk full'),
        StackTrace.empty,
      );
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Disk full'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear log'));
      await tester.pumpAndSettle();
      expect(find.text('No events recorded.'), findsOneWidget);
      expect(calls.last, 'readEditorLog');
    },
  );
}
