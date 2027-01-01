import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/sample_drawings.dart';

void main() {
  testWidgets(
    'Gallery cold and warm tip delivery validates before confirmation and preserves duplicates',
    (t) async {
      final dir = Directory.systemTemp.createTempSync('attachment-check-');
      addTearDown(() => dir.deleteSync(recursive: true));
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final store = GalleryStore(Directory('${dir.path}/flutter-ink-lab'));
      final capture = Platform.environment['CANVAS_CAPTURE'] == '1';
      final box = GlobalKey();
      await t.runAsync(() async {
        await store.initialize();
        await SampleLibrary(store).remove();
        if (capture) {
          for (final f in {
            'Capture': '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
            'MaterialIcons':
                'build/unit_test_assets/fonts/MaterialIcons-Regular.otf',
          }.entries) {
            final loader = FontLoader(f.key)
              ..addFont(
                File(f.value).readAsBytes().then((b) => b.buffer.asByteData()),
              );
            await loader.load();
          }
        }
      });
      final fixture = File('test/fixtures/flutter_custom.tipbrushpack')
          .readAsStringSync();
      final tip = jsonEncode(jsonDecode(fixture)['brushes'][0]);
      final staged = File('${dir.path}/incoming-2.tipbrush');
      final prefs = File('${store.root.path}/brushes.json');
      const channel = MethodChannel('dev.tipstroke/incoming-projects');
      final m = t.binding.defaultBinaryMessenger;
      bool pending = true;
      staged.writeAsStringSync(fixture);
      m.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'take');
        if (!pending) return null;
        pending = false;
        return staged.path;
      });
      Future<void> until(bool Function() ready) async {
        for (int n = 0; n < 750; n++) {
          await t.pump(const Duration(milliseconds: 30));
          if (ready()) {
            await t.pump(const Duration(milliseconds: 400));
            return;
          }
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        fail(
          'Gallery did not settle: ${t.widgetList<Text>(find.byType(Text)).map((w) => w.data)}',
        );
      }

      Future<void> warm(String body) async {
        staged.writeAsStringSync(body);
        pending = true;
        await m.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(const MethodCall('available')),
          (_) {},
        );
        await until(() => !pending && !staged.existsSync());
      }

      Future<void> settled() => until(
        () =>
            find.byType(LinearProgressIndicator).evaluate().isEmpty &&
            find.byType(AlertDialog).evaluate().isEmpty,
      );
      await t.pumpWidget(
        RepaintBoundary(
          key: box,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: capture
                ? tipStrokeTheme().copyWith(
                    textTheme: tipStrokeTheme().textTheme.apply(
                      fontFamily: 'Capture',
                    ),
                  )
                : tipStrokeTheme(),
            home: GalleryPage(
              supportDirectory: dir,
              incomingProjects: channel,
              editor: (_) => throw StateError('Not a painting'),
            ),
          ),
        ),
      );
      await until(() => find.text('My screen tones').evaluate().isNotEmpty);
      expect(staged.existsSync(), false);
      expect(find.text('Split tip'), findsOneWidget);
      if (capture)
        await t.runAsync(() async {
          final image =
              await (box.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          await File('/tmp/tip-intent.png').writeAsBytes(
            (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
                .asUint8List(),
          );
          image.dispose();
        });
      await t.tap(find.text('Cancel'));
      await settled();
      expect(prefs.existsSync(), false);
      for (final body in [fixture, fixture, tip]) {
        await warm(body);
        await until(() => find.text('Import tip?').evaluate().isNotEmpty);
        await t.tap(find.widgetWithText(FilledButton, 'Import'));
        await settled();
      }
      final saved = prefs.readAsBytesSync();
      BrushPreferences? reloaded;
      final loading = BrushPreferences.load(store.root)
          .then((p) => reloaded = p);
      await until(() => reloaded != null);
      final lib = await loading;
      final tips = lib.brushes.where((b) => b.name == 'Split tip');
      expect(tips.map((b) => b.id).toSet(), hasLength(3));
      expect(lib.categories['My screen tones'], contains('custom-split'));
      expect(
        lib.categories['My screen tones 2'],
        isNot(contains('custom-split')),
      );
      for (final body in [
        '{"other":true}',
        '{"format":"tipstroke-brush"}',
        '[' * 400,
        fixture.substring(0, 45),
      ]) {
        await warm(body);
        await settled();
        expect(find.textContaining('not a valid TipStroke'), findsOneWidget);
        expect(prefs.readAsBytesSync(), saved);
      }
      expect(await t.runAsync(() => store.list()), isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
}
