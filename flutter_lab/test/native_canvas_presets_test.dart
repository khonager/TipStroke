import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/canvas_presets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final android in [true, false]) {
    test(
      'native paper sizes, default and pin order survive migration and deletion (Android = $android)',
      () async {
        final dir = await Directory.systemTemp.createTemp();
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/presets');
        const channel = MethodChannel('dev.tipstroke/media');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        var reads = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'legacyCanvasPresets');
          reads++;
          final pins = [
            'customA',
            'uhd-4k',
            'missing',
            'customB',
            'customA',
            'screen',
          ];
          return {
            'custom': jsonEncode([
              {'id': 'customA', 'name': 'Square', 'width': 900, 'height': 900},
              {
                'id': 'customB',
                'name': 'Postcard',
                'width': 800,
                'height': 600,
              },
              {
                'id': 'damaged',
                'name': 'Oversize',
                'width': 10000,
                'height': 40,
              },
            ]),
            'favorites': android ? jsonEncode(pins) : pins,
            'default': 'customA',
          };
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        final prefs = CanvasPresets(file);
        await prefs.load();
        expect(prefs.custom.map((p) => p.name), [
          'Square (900 × 900)',
          'Postcard',
        ]);
        expect(prefs.defaultName, 'Square (900 × 900)');
        expect(prefs.favorites, [
          'Square (900 × 900)',
          '4K UHD',
          'Postcard',
          'Screen size',
        ]);
        prefs.custom.removeLast();
        prefs.favorites.remove('Postcard');
        await prefs.save();
        final reopened = CanvasPresets(file);
        await reopened.load();
        expect(reopened.custom, prefs.custom);
        expect(reopened.favorites, prefs.favorites);
        expect(reads, 1);

        await file.writeAsString(
          jsonEncode({
            'default': 'Full HD',
            'favorites': [],
            'custom': [
              {'name': 'Postcard', 'width': 640, 'height': 480},
            ],
          }),
        );
        final existing = CanvasPresets(file);
        await existing.load();
        expect(existing.defaultName, 'Full HD');
        expect(existing.favorites, isEmpty);
        expect(existing.custom.map((p) => p.name), [
          'Postcard',
          'Square (900 × 900)',
          'Postcard (800 × 600)',
        ]);
      },
    );
  }
}
