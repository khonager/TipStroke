import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/tip_adjustments.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/procreate_import.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/hybrid_editor.dart';
import 'package:ink_lab/hybrid_projects.dart';
import 'package:ink_lab/sample_drawings.dart';
import 'package:ink_lab/world/world_pad.dart';
import 'package:ink_lab/tip_group_picker.dart';
import 'package:ink_lab/tip_controls.dart';

import 'support/prototype_cleanup.dart';

Finder _key(String name) => find.byKey(ValueKey(name));

Future<void> _wait(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 1500; i++) {
    await t.pump(const Duration(milliseconds: 20));
    if (done()) return;
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  fail('Timed out waiting for a gallery transition or adaptive canvas I/O.');
}

Future<void> _ready(WidgetTester t, Finder target) async {
  await _wait(t, () {
    final matches = target.evaluate();
    if (matches.length != 1) return false;
    final route = ModalRoute.of(matches.single);
    return route?.isCurrent == true &&
        route?.animation?.isCompleted == true &&
        find.byType(LinearProgressIndicator).evaluate().isEmpty;
  });
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  test('Adaptive remembers subpixel sizes without changing Pixel limits', () {
    final saved = {'sizes': {'brush': .375}};
    expect((TipAdjustments()..restore(saved)).sizes, isEmpty);
    final adaptive = TipAdjustments()..restore(saved, minimumSize: .25);
    expect(adaptive.sizes['brush'], .375);
  });
  late Directory support;
  late GalleryStore gallery;
  late HybridProjects projects;

  setUp(() {
    support = Directory.systemTemp.createTempSync(
      'tipstroke-adaptive-gallery-',
    );
    gallery = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
    projects = HybridProjects(gallery.root);
  });

  tearDown(() {
    if (support.existsSync()) support.deleteSync(recursive: true);
  });

  test(
    'adaptive IDs stay outside legacy discovery and reject mismatched metadata',
    () async {
      await gallery.initialize();
      final legacy = await projects.create('Old canvas');
      final legacyMeta = File('${legacy.canvas.parent.path}/project.json');
      final before = await legacyMeta.readAsBytes();
      final created = await projects.create('', adaptive: true);
      expect(created.adaptive, isTrue);
      expect(legacy.adaptive, isFalse);
      expect(created.title, 'Adaptive Hybrid');
      final oldId = RegExp(r'^h-[0-9a-f]{32}$');
      expect(oldId.hasMatch(created.id), isFalse);
      expect(oldId.hasMatch(legacy.id), isTrue);
      await projects.rename(created.id, 'Red study');
      final updated = await HybridProjects(gallery.root).open(created.id);
      expect(updated.title, 'Red study');
      expect(updated.adaptive, isTrue);

      final meta = File('${created.canvas.parent.path}/project.json');
      final valid = await meta.readAsString();
      final fields = jsonDecode(valid) as Map;
      fields.remove('format');
      await meta.writeAsString(jsonEncode(fields));
      expect((await projects.list()).single.id, legacy.id);
      await expectLater(projects.open(created.id), throwsFormatException);
      await expectLater(projects.delete(created.id), throwsFormatException);
      expect(await created.canvas.exists(), isTrue);

      await meta.writeAsString(valid);
      await projects.delete(created.id);
      expect(await created.canvas.exists(), isFalse);
      expect(await legacyMeta.readAsBytes(), before);
      expect((await projects.list()).single.id, legacy.id);
    },
  );

  testWidgets(
    'gallery opt-in, wash and pen, zoomed screen-size PNG and reopen',
    (t) async {
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = const Size(780, 1688);
      addTearDown(t.view.reset);
      await t.runAsync(() async {
        await gallery.initialize();
        await SampleLibrary(gallery).remove();
      });
      await t.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          home: GalleryPage(
            supportDirectory: support,
            editor: (_) => throw StateError('Entered the ordinary editor'),
          ),
        ),
      );
      await _ready(t, find.text('No drawings yet'));
      await t.tap(find.byTooltip('New drawing'));
      await _ready(t, find.text('Pixel'));
      await t.tap(find.text('Pixel'));
      await t.pumpAndSettle();
      expect(find.text('Hybrid · open canvas'), findsNothing);
      await t.tap(find.text('Hybrid').last);
      await t.pumpAndSettle();
      expect(find.textContaining('working resolution'), findsOneWidget);
      final field = find.widgetWithText(TextField, 'Drawing name');
      expect(t.widget<TextField>(field).controller!.text, 'Adaptive Hybrid');
      await t.enterText(field, 'Wash study');
      await t.tap(find.text('Create'));
      await _ready(t, _key('hybrid-ready'));
      expect(_key('adaptive-tip-shelf'), findsOneWidget);
      expect(t.widget<CanvasDock>(find.byType(CanvasDock)).vertical, isFalse);
      expect(_key('tip-Opacity'), findsOneWidget);
      expect(_key('tip-Size'), findsOneWidget);
      expect(find.byType(TipDockReadout), findsWidgets);
      expect(_key('hybrid-rectangle'), findsNothing);
      expect(_key('hybrid-pen'), findsOneWidget);
      expect(_key('hybrid-wash'), findsOneWidget);
      final pad = find.byType(WorldPad);
      WorldPadState state() => t.state<WorldPadState>(pad);
      final book = t.widget<WorldPad>(pad).book;
      expect(book.adaptive, isTrue);
      expect(
        t.widget<HybridEditor>(find.byType(HybridEditor)).adaptive,
        isTrue,
      );
      final center = t.getCenter(pad);
      Future<void> ink(double y, int count) async {
        final book = t.widget<WorldPad>(pad).book;
        final center = t.getCenter(pad);
        final gesture = await t.startGesture(
          center + Offset(-64, y),
          kind: PointerDeviceKind.stylus,
        );
        await gesture.moveTo(center + Offset(0, y));
        await gesture.moveTo(center + Offset(64, y));
        await gesture.up();
        await _wait(
          t,
          () => !state().pending && !state().refreshing && !book.busy,
        );
        expect(book.length, count);
      }

      // Install with the same converter and shelf API Pixel uses. The
      // Adaptive picker must see the exact recipe without rewriting Pixel.
      final shelf = File('${gallery.root.path}/brushes.json');
      // The dock has already requested the shared asset/activity futures
      // in the widget zone. Blocking that zone with runAsync while awaiting
      // the same futures deadlocks the fixture. Pump until installation ends.
      List<int>? saved;
      late Set<String> seaIds;
      Future<void> install() async {
        final prefs = await BrushPreferences.load(gallery.root);
        final imported = await convertProcreate(
          'DepthModes.brushset',
          await File('test/fixtures/procreate/DepthModes.brushset')
              .readAsBytes(),
        );
        prefs.installCollection(imported.pack);
        prefs.installCollection((
          group: 'Sea study',
          brushes: imported.pack.brushes,
        ));
        seaIds = prefs.categories['Sea study']!;
        await prefs.save();
        saved = await shelf.readAsBytes();
      }

      final installing = install();
      await _wait(t, () => saved != null);
      await installing;
      await t.tap(_key('hybrid-stamp'));
      await _ready(t, find.byTooltip('Search tips'));
      await t.tap(find.byTooltip('Search tips'));
      await t.pumpAndSettle();
      await t.enterText(_key('tip-library-query'), 'Pair Sea study');
      await _wait(
        t,
        () => find.text('Pixel only · Dual stamp').evaluate().isNotEmpty,
      );
      expect(
        t.widget<InkWell>(find.widgetWithText(InkWell, 'Pair').first).onTap,
        isNull,
      );
      await t.tap(find.text('Pair'));
      await t.pump();
      expect(find.byType(Dialog), findsOneWidget);
      await t.enterText(_key('tip-library-query'), 'Moving Sea study');
      await t.pumpAndSettle();
      await t.tap(find.text('Moving').first);
      await t.pumpAndSettle();
      expect(t.widget<WorldPad>(pad).brush?.name, 'Moving');
      expect(_key('hybrid-opacity'), findsOneWidget);
      expect(find.textContaining('Moving · Adaptive'), findsOneWidget);
      final moving = t.widget<WorldPad>(pad).brush!.id;
      expect(seaIds, contains(moving));
      await _wait(
        t,
        () =>
            _key('adaptive-quick-$moving').hitTestable().evaluate().isNotEmpty,
      );
      await t.tap(_key('adaptive-quick-$moving'));
      await _ready(t, find.byType(CompactTipPages));
      expect(_key('group-tip-$moving'), findsOneWidget);
      await t.tap(_key('group-tip-$moving'));
      await _ready(t, _key('hybrid-ready'));
      expect(t.widget<WorldPad>(pad).brush!.id, moving);
      final stamp = await t.startGesture(
        center - const Offset(60, -90),
        kind: PointerDeviceKind.stylus,
      );
      await stamp.moveTo(center + const Offset(60, 90));
      await _wait(t, () => state().liveWashReady);
      expect(book.length, 0);
      await stamp.up();
      await _wait(
        t,
        () => !state().pending && !state().refreshing && !book.busy,
      );
      expect(book.length, 1);
      await t.tap(find.byTooltip('Undo'));
      await _wait(
        t,
        () => book.length == 0 && !book.busy && !state().refreshing,
      );
      await t.tap(_key('hybrid-pen'));
      await t.pumpAndSettle();
      await t.longPress(_key('hybrid-pen'));
      await t.pumpAndSettle();
      expect(_key('tip-Size'), findsNothing);
      await t.longPress(_key('hybrid-pen'));
      await t.pumpAndSettle();
      final held = await t.startGesture(t.getCenter(_key('hybrid-pen')));
      await t.pump(const Duration(milliseconds: 600));
      await held.moveTo(t.getCenter(_key('tip-Opacity')));
      await t.pump();
      expect(t.widget<WorldPad>(pad).color >>> 24, inInclusiveRange(130, 139));
      await held.up();
      await t.pump();
      expect(book.length, 0);
      await ink(-80, 1);
      await t.tap(_key('hybrid-wash'));
      await t.pumpAndSettle();
      expect(find.textContaining('Watercolor Wash · Adaptive'), findsOneWidget);
      await t.tap(_key('tip-Opacity'));
      await t.pump();
      final wetOpacity = t.widget<WorldPad>(pad).pigmentTip.opacity;
      expect(wetOpacity, closeTo(.525, .02));
      await ink(0, 2);
      Future<void> chord(int n, {bool cancel = false}) async {
        final fingers = [
          for (var i = 0; i < n; i++)
            await t.startGesture(center + Offset(i * 30.0, 0)),
        ];
        if (cancel) await fingers.removeLast().cancel();
        for (final f in fingers) await f.up();
        await _wait(
          t,
          () => !state().pending && !book.busy && !state().refreshing,
        );
      }

      await chord(2, cancel: true);
      expect(book.length, 2);
      await chord(2);
      await _wait(
        t,
        () => book.length == 1 && !book.busy && !state().refreshing,
      );
      await chord(3);
      await _wait(
        t,
        () => book.length == 2 && !book.busy && !state().refreshing,
      );
      final beforeLock = t.widget<WorldPad>(pad).width;
      await t.tap(_key('hybrid-adjust'));
      await t.pumpAndSettle();
      await t.tap(_key('lock-screen'));
      await t.pumpAndSettle();
      expect(t.widget<WorldPad>(pad).screenWidth, isTrue);
      expect(
        t.widget<WorldPad>(pad).width / state().zoom,
        closeTo(beforeLock, 1e-6),
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      final a = await t.startGesture(center - const Offset(96, 0), pointer: 41);
      final b = await t.startGesture(center + const Offset(96, 0), pointer: 42);
      await a.moveTo(center - const Offset(24, 0));
      await b.moveTo(center + const Offset(24, 0));
      await a.up();
      await b.up();
      await _wait(t, () => !state().refreshing);
      expect(state().zoom, closeTo(.25, 1e-6));
      expect(book.length, 2);

      await t.tap(_key('hybrid-export'));
      await t.pumpAndSettle();
      expect(find.text('780 × 1688 px · PNG'), findsOneWidget);
      expect(find.textContaining('1× uses screen pixels'), findsOneWidget);
      await t.tap(find.text('4×'));
      await t.pumpAndSettle();
      expect(find.text('3120 × 6752 px · PNG'), findsOneWidget);
      expect(find.text('Recompute watercolor'), findsNothing);
      await t.tap(find.text('1×'));
      await t.pumpAndSettle();
      const media = MethodChannel('dev.tipstroke/media');
      final messenger = t.binding.defaultBinaryMessenger;
      Uint8List? output;
      messenger.setMockMethodCallHandler(media, (call) async {
        if (call.method != 'saveFileFromPath') return null;
        output = File(call.arguments['path']).readAsBytesSync();
        expect(call.arguments['verifyBytes'], output!.length);
        return true;
      });
      try {
        await t.tap(_key('hybrid-save-png'));
        // A progress indicator remains behind the destination chooser.
        await _wait(t, () => find.text('Files').evaluate().isNotEmpty);
        await t.pump(const Duration(milliseconds: 350));
        await t.tap(find.text('Files'));
        await _wait(
          t,
          () => output != null && find.byType(AlertDialog).evaluate().isEmpty,
        );
      } finally {
        messenger.setMockMethodCallHandler(media, null);
      }
      final png = img.decodePng(output!)!;
      expect((png.width, png.height), (780, 1688));
      expect(png.getPixel(0, 0).a, 0);
      expect(png.getPixel(390, 804).a, greaterThan(0));
      expect(png.getPixel(390, 844).a, greaterThan(0));
      expect(book.length, 2);
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await _ready(t, find.byTooltip('Gallery options'));
      final item = (await t.runAsync(() => projects.list()))!.single;
      expect(item.title, 'Wash study');
      expect(item.adaptive, isTrue);
      expect(item.cover?.lengthSync(), greaterThan(0));
      expect(await t.runAsync(() => gallery.list()), isEmpty);

      // Reenter with a desktop mouse and a different viewport.
      t.view.physicalSize = const Size(2400, 1600);
      await t.pumpAndSettle();
      final card = _key('gallery-hybrid:${item.id}');
      await _ready(t, card);
      expect(_key('gallery-hybrid'), findsNothing);
      await t.tap(card, kind: PointerDeviceKind.mouse);
      await _ready(t, _key('hybrid-ready'));
      final restored = t.widget<WorldPad>(pad).book;
      await _wait(t, () => !state().refreshing);
      expect(restored.adaptive, isTrue);
      expect(t.widget<CanvasDock>(find.byType(CanvasDock)).vertical, isTrue);
      expect(t.widget<WorldPad>(pad).pigmentTip.opacity, wetOpacity);
      expect(restored.length, 2);
      expect(t.widget<WorldPad>(pad).wash, isTrue);
      expect(t.widget<WorldPad>(pad).screenWidth, isTrue);
      expect(
        t.widget<WorldPad>(pad).width / state().zoom,
        closeTo(beforeLock * 4, 1e-6),
      );
      expect(state().zoom, closeTo(.25, 1e-6));
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await _wait(t, () => restored.length == 1 && !restored.busy);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Redo'), kind: PointerDeviceKind.mouse);
      await _wait(
        t,
        () => restored.length == 2 && !restored.busy && !state().refreshing,
      );
      await t.pumpAndSettle();
      await t.tap(_key('hybrid-stamp'), kind: PointerDeviceKind.mouse);
      await _ready(t, find.byTooltip('Search tips'));
      await t.tap(find.byTooltip('Search tips'));
      await t.pumpAndSettle();
      await t.enterText(_key('tip-library-query'), 'Moving Sea study');
      await _wait(
        t,
        () => find.text('Moving').first.evaluate().isNotEmpty,
      );
      await t.tap(
        find.text('Moving').first,
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      await t.tap(_key('hybrid-opacity'), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      await t.tapAt(
        t.getCenter(_key('hybrid-width')) + const Offset(0, 42),
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      final savedWidth = t.widget<WorldPad>(pad).width;
      final savedOpacity = t.widget<WorldPad>(pad).brush!.opacity;
      expect(savedOpacity, closeTo(.525, .03));
      await ink(70, 3);
      await t.binding.handlePopRoute();
      await _ready(t, card);
      await t.tap(card);
      await _ready(t, _key('hybrid-ready'));
      expect(t.widget<WorldPad>(pad).brush?.name, 'Moving');
      expect(t.widget<WorldPad>(pad).book.length, 3);
      expect(t.widget<WorldPad>(pad).width, savedWidth);
      expect(t.widget<WorldPad>(pad).brush!.opacity, savedOpacity);
      expect(await t.runAsync(shelf.readAsBytes), saved);
      await _wait(t, () => !state().refreshing);
      final baseline = state().zoom;
      await t.tap(_key('hybrid-pen'));
      await t.pumpAndSettle();
      expect(state().zoom, baseline);
      final fixedPoint = state().center;
      final slider = _key('hybrid-width');
      final finger = await t.startGesture(t.getCenter(slider));
      await finger.moveBy(const Offset(0, 320));
      await t.pump();
      await t.pump(const Duration(milliseconds: 220));
      expect(state().zoom, greaterThan(baseline));
      expect(state().center, fixedPoint);
      expect(t.widget<WorldPad>(pad).width * state().zoom, closeTo(12, .01));
      // CAPTURE_ADAPTIVE
      final retained = state().zoom;
      await finger.cancel();
      await _wait(t, () => !state().refreshing);
      expect(state().zoom, retained);
      expect(t.widget<WorldPad>(pad).book.length, 3);
      await ink(0, 4);
      expect(t.widget<WorldPad>(pad).book.length, 4);
      await t.binding.handlePopRoute();
      await _ready(t, card);
      await disposePrototypeFixture(t, support);
    },
  );
}
