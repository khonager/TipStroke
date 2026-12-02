import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_shelf.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_exchange.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  late List<LibraryBrush> stock;
  setUp(
    () => stock = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    ),
  );
  testWidgets('Share tip hands the selected editable brush to the system', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('tipstroke-share-tip');
    addTearDown(() => dir.deleteSync(recursive: true));
    final brush = stock.first;
    final shelf = BrushPreferences(File('${dir.path}/brushes.json'), [brush]);
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    String? sharedId;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final file = File((call.arguments['paths'] as List).single as String);
      expect(file.path, endsWith('.tipbrush'));
      expect(call.arguments['mimeTypes'], ['application/json']);
      sharedId = decodeBrushFile(file.readAsBytesSync()).brushes.single.id;
      return '';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushShelf(library: shelf, active: brush),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Options for ${brush.name}'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share tip'));
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      if (sharedId != null &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty)
        break;
    }
    expect(sharedId, brush.id);
  });
  test(
    'custom shape and canvas grain round-trip in the Android tip and pack formats',
    () {
      final manga = stock.firstWhere((b) => b.id == 'manga-lines-v1').package();
      final stamp =
          Map<String, dynamic>.of(manga['stamp'] as Map<String, dynamic>)
            ..['shape'] = 'IMAGE'
            ..['shapeTexture'] = {
              'width': 2,
              'height': 2,
              'coverage': base64Encode([255, 0, 255, 0]),
            };
      final tip =
          LibraryBrush.fromPackage({
              ...manga,
              'id': 'custom-split',
              'name': 'Split tip',
              'stamp': stamp,
            })
            ..opacity = .5
            ..stabilization = .4;
      final single = decodeBrushFile(encodeBrushFile([tip])).brushes.single;
      expect(single.shapeAt(-.5, 0), 1);
      expect(single.shapeAt(.5, 0), 0);
      expect(single.textureAt(128, 128), 1);
      expect(single.textureAt(128, 131), 0);
      expect(single.opacity, .5);
      expect(single.stabilization, .4);
      final encoded = encodeBrushFile([single], group: 'My screen tones');
      final fixture = File('test/fixtures/flutter_custom.tipbrushpack');
      if (Platform.environment['TIPSTROKE_EXPORT_BRUSH_FIXTURE'] == '1') {
        fixture.parent.createSync(recursive: true);
        fixture.writeAsBytesSync(encoded);
      }
      expect(
        jsonDecode(utf8.decode(encoded)),
        jsonDecode(fixture.readAsStringSync()),
      );
      final parsed = decodeBrushFile(encoded);
      expect(parsed.group, 'My screen tones');
      final s = Sketch()
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..libraryBrush = parsed.brushes.single
        ..size = 32;
      s.start(const Offset(64, 64), 1, 0, 0);
      s.finish();
      expect(s.read(56, 64) >>> 24, greaterThan(0));
      expect(s.read(72, 64), 0);
    },
  );
  test(
    'a malformed texture rejects the entire import; repeated IDs never overwrite installed tips',
    () async {
      final template = stock.firstWhere((b) => b.mask != null).package();
      final stamp = Map<String, dynamic>.of(
        template['stamp'] as Map<String, dynamic>,
      )..['grainTexture'] = {'width': 128, 'height': 2, 'coverage': 'AA=='};
      final bytes = utf8.encode(
        jsonEncode([
          template,
          {...template, 'id': 'bad', 'stamp': stamp},
        ]),
      );
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      final prefs = BrushPreferences(File('${dir.path}/brushes.json'), stock);
      expect(() => prefs.importFile(bytes), throwsFormatException);
      expect(prefs.brushes.length, 15);
      expect(prefs.categories, isEmpty);
      final copy = prefs
          .importFile(encodeBrushFile([stock.first], group: 'My tips'))
          .single;
      expect(copy.id, isNot(stock.first.id));
      expect(prefs.categories['My tips'], contains(copy.id));
      prefs.favorites.add(copy.id);
      await prefs.save();
      final stored = jsonDecode(await prefs.file.readAsString()) as Map;
      expect(stored['favorites'], contains(copy.id));
      expect((stored['categories'] as Map)['My tips'], [copy.id]);
    },
  );
}
