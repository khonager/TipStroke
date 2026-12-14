import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/icon_legend.dart';
import 'package:ink_lab/icon_exchange.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/tip_icon.dart';

class _Chosen extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    if (!key.endsWith('catalog.json')) return rootBundle.load(key);
    final data = jsonDecode(await rootBundle.loadString(key)) as Map;
    data['final'] = {'duplicate': 'twin-pages.png'};
    return ByteData.sublistView(utf8.encode(jsonEncode(data)));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late IconLibrary library;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('tip-icon-share');
    library = IconLibrary(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('release assets match the legend and resolve to valid masks', () async {
    await library.loadUpdates();
    final known = legendIcons.map((item) => item.$2.iconId).toSet();
    final catalog =
        jsonDecode(await rootBundle.loadString('assets/icons/catalog.json'))
            as Map;
    for (final entry in (catalog['final'] as Map).entries) {
      expect(known, contains(entry.key));
      if (entry.value != 'original')
        expect(library.artwork(entry.key), isNotNull);
    }
    for (final group in library.entries.entries) {
      expect(known, contains(group.key));
      for (final entry in group.value) {
        final image = img.decodePng(entry.png)!;
        expect((image.width, image.height, image.numChannels), (240, 240, 4));
        expect(image.any((pixel) => pixel.a > 0), isTrue);
        expect(image.any((pixel) => pixel.a == 0), isTrue);
      }
    }
  });

  test(
    'personal choice takes priority until restored and never changes the release choice',
    () async {
      await library.loadUpdates(bundle: _Chosen());
      final chosen = library.artwork('duplicate');
      expect(chosen, isNotNull);
      final local = library.entries['laser']!.first.png;
      await library.apply('duplicate', local);
      expect(library.artwork('duplicate'), same(local));
      expect(library.isFinal('duplicate'), isTrue);
      await library.apply('duplicate', null);
      expect(library.artwork('duplicate'), same(chosen));
    },
  );

  Future<IconDraftFile> draft(int number) async {
    final (_, glyph, label) = legendIcons[number - 1];
    final file = library.draft(glyph.iconId);
    await file.parent.create(recursive: true);
    final doc = Sketch(width: 240, height: 240)
      ..tool = DrawingTool.pen
      ..size = 20;
    doc.start(const Offset(120, 120), 1, 0, 0);
    doc.finish();
    await SketchStore(file).save(doc);
    return (number: number, id: glyph.iconId, label: label, path: file.path);
  }

  test('single draft is a transparent numbered PNG without paper', () async {
    final file = await packageIcons([await draft(5)]);
    expect(file.name, 'tipstroke-005-laser.png');
    expect(file.mime, 'image/png');
    final decoded = img.decodePng(file.bytes)!;
    expect(decoded.getPixel(0, 0).a, 0);
    expect(decoded.getPixel(120, 120).a, 255);
  });

  testWidgets('share sends only the selected PNGs in a ZIP to the system', (
    t,
  ) async {
    await t.runAsync(() async {
      await draft(5);
      await draft(7);
      await draft(8);
    });
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    final messenger = t.binding.defaultBinaryMessenger;
    List<String>? names;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final file = File((call.arguments['paths'] as List).single as String);
      expect(file.path, endsWith('.zip'));
      expect(call.arguments['mimeTypes'], ['application/zip']);
      names = ZipDecoder()
          .decodeBytes(file.readAsBytesSync())
          .files
          .map((f) => f.name)
          .toList();
      return '';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await t.pumpWidget(
      IconScope(
        notifier: library,
        child: MaterialApp(
          home: Scaffold(body: IconLegend(editor: (_, _) => const SizedBox())),
        ),
      ),
    );
    await t.tap(find.text('Export drafts'));
    for (
      int i = 0;
      i < 200 && find.byType(CheckboxListTile).evaluate().length != 3;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pumpAndSettle();
    await t.tap(find.byType(CheckboxListTile).first);
    await t.tap(find.byType(CheckboxListTile).last);
    await t.pump();
    await t.tap(find.text('Share'));
    for (int i = 0; i < 450 && names == null; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 40));
    }
    expect(names, ['tipstroke-005-laser.png', 'tipstroke-008-duplicate.png']);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
