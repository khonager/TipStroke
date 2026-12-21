import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/gallery_page.dart';

void main() {
  for (final slow in [false, true]) {
    testWidgets(
      'gallery startup ${slow ? 'shows progress for a slow load' : 'does not flash progress for a quick load'}',
      (tester) async {
        final root = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('tipstroke-startup'),
        ))!;
        addTearDown(() => root.delete(recursive: true));

        final width = Completer<int>();
        const channel = MethodChannel('dev.tipstroke/media');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) {
          expect(call.method, 'legacyGalleryCardWidth');
          return width.future;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

        await tester.pumpWidget(
          MaterialApp(
            home: GalleryPage(
              supportDirectory: root,
              editor: (_) => throw StateError('Editor should not open'),
            ),
          ),
        );
        final bar = find.byType(LinearProgressIndicator);
        expect(find.text('Drawings'), findsOneWidget);
        expect(bar, findsNothing);
        if (slow) {
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.widget<LinearProgressIndicator>(bar).value, isNull);
        }

        width.complete(156);
        for (var i = 0; i < 100; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
          if (!slow) expect(bar, findsNothing);
          if (find.byTooltip('Gallery options').evaluate().isNotEmpty) break;
        }
        expect(find.byTooltip('Gallery options'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 300));
        expect(bar, findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
