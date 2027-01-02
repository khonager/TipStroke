import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart'
    show MethodCall, MethodChannel, PlatformException;
import 'package:image/image.dart' as img;

import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/tip_adjustment_stamp.dart';
import 'package:ink_lab/hybrid_editor.dart';
import 'package:ink_lab/hybrid_export_preview.dart';
import 'package:ink_lab/world/world_book.dart';
import 'package:ink_lab/world/world_pad.dart';

class _Folder extends FilePickerPlatform {
  _Folder(this.uri);
  final Uri uri;
  @override
  Future<Uri?> pickDirectory({
    String? dialogTitle,
    String? initialDirectory,
    AndroidOptions androidOptions = const AndroidOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => uri;
}

class _Editor {
  _Editor(this.t, this.folder);
  final WidgetTester t;
  final Directory folder;

  static Future<_Editor> mount(
    WidgetTester t,
    Size size, {
    bool adaptive = false,
  }) async {
    final folder = (await t.runAsync(
      () => Directory.systemTemp.createTemp('ink-hybrid-editor-'),
    ))!;
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(() async {
      t.view.resetDevicePixelRatio();
      t.view.resetPhysicalSize();
      if (await folder.exists()) await folder.delete(recursive: true);
    });
    await t.pumpWidget(
      MaterialApp(
        theme: tipStrokeTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => HybridEditor(
                    title: 'New drawing',
                    directory: folder,
                    adaptive: adaptive,
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    return _Editor(t, folder);
  }

  Finder get canvas => find.byType(WorldPad);
  WorldPad get pad => t.widget<WorldPad>(canvas);
  WorldPadState get state => t.state<WorldPadState>(canvas);
  WorldBook get book => pad.book;
  Offset get center => t.getCenter(canvas);
  Offset get headerGap {
    final left = t.getRect(find.byTooltip('Export visible canvas')).right;
    final right = t.getRect(find.bySemanticsIdentifier('editor-layers')).left;
    expect(right - left, greaterThan(8));
    return Offset((left + right) / 2, t.getCenter(find.byType(BackButton)).dy);
  }

  Future<void> wait(bool Function() done, {int attempts = 1500}) async {
    for (var i = 0; i < attempts; i++) {
      await t.pump(const Duration(milliseconds: 14));
      if (done()) return;
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
    }
    fail('Timed out waiting for Hybrid editor I/O.');
  }

  Future<void> open() async {
    await t.tap(find.text('Open'));
    await wait(() => canvas.evaluate().isNotEmpty && !state.refreshing);
    await t.pumpAndSettle();
    expect(find.byType(CanvasHeader), findsOneWidget);
  }

  Future<void> close() async {
    final current = book;
    await t.tap(find.byType(BackButton));
    await wait(
      () => current.isClosed && find.text('Open').evaluate().isNotEmpty,
    );
    await t.pumpAndSettle();
  }

  Future<void> draw(Offset start, Offset end, {bool cancel = false}) async {
    final n = book.length;
    final gesture = await t.startGesture(
      center + start,
      kind: ui.PointerDeviceKind.stylus,
    );
    await gesture.moveTo(center + (start + end) / 2);
    await gesture.moveTo(center + end);
    if (cancel) {
      await gesture.cancel();
    } else {
      await gesture.up();
    }
    await wait(() => !state.pending && !state.refreshing && !book.busy);
    expect(book.length, n + (cancel ? 0 : 1));
  }

  Future<void> press(String tooltip) async {
    await t.tap(find.byTooltip(tooltip));
    await t.pumpAndSettle();
  }

  Future<int> alphaAt(int x, int y) async {
    final current = book;
    return (await t.runAsync(() async {
      final picture = await current.view(
        const Rect.fromLTWH(-64, -64, 128, 128),
        1,
      );
      try {
        final image = await picture.toImage(128, 128);
        try {
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          return bytes.getUint8((128 * (y + 64) + x + 64) * 4 + 3);
        } finally {
          image.dispose();
        }
      } finally {
        picture.dispose();
      }
    }))!;
  }
}

void main() {
  testWidgets(
    'Layer opacity applies once to overlapping marks, blocked ink and cancel are safe',
    (t) async {
      final e = await _Editor.mount(t, const Size(390, 844), adaptive: true);
      await e.open();
      await e.draw(const Offset(-60, 0), const Offset(60, 0));
      await e.draw(const Offset(0, -60), const Offset(0, 60));
      final initial = await e.alphaAt(0, 0);
      expect(initial, 255);
      Future<void> panel() async {
        await t.tap(find.bySemanticsIdentifier('editor-layers'));
        await e.wait(
          () => find.text('Apply').hitTestable().evaluate().isNotEmpty,
        );
        await t.pumpAndSettle();
      }

      Future<void> apply() async {
        await t.tap(find.text('Apply'));
        await e.wait(
          () =>
              find.text('Apply').evaluate().isEmpty &&
              !e.state.refreshing &&
              !e.book.busy &&
              find.byType(LinearProgressIndicator).evaluate().isEmpty,
        );
        await t.pumpAndSettle();
      }

      await panel();
      final slider = find.descendant(
        of: find.byKey(const ValueKey('plane-paths')),
        matching: find.byType(Slider),
      );
      await t.tapAt(t.getCenter(slider));
      await t.pumpAndSettle();
      await apply();
      expect(e.book.layers.paths.opacity, closeTo(.5, .03));
      expect(await e.alphaAt(0, 0), closeTo(128, 7));
      await panel();
      await e.press('Hide layer 2');
      await apply();
      expect(await e.alphaAt(0, 0), 0);
      await t.tapAt(e.center, kind: ui.PointerDeviceKind.stylus);
      await t.pump();
      expect(e.book.length, 2);
      expect(e.state.pending, isFalse);
      await e.close();
      await e.open();
      expect(e.book.layers.paths.visible, isFalse);
      expect(e.book.layers.paths.opacity, closeTo(.5, .03));
      await panel();
      await e.press('Show layer 2');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(e.book.layers.paths.visible, isFalse);
      await e.close();
    },
  );

  testWidgets(
    'Adaptive shares the zoomed Pixel width preview without leaving ink',
    (t) async {
      final e = await _Editor.mount(t, const Size(430, 880), adaptive: true);
      await e.open();
      final a = await t.startGesture(e.center - const Offset(35, 0));
      final b = await t.startGesture(e.center + const Offset(35, 0));
      await a.moveTo(e.center - const Offset(70, 0));
      await b.moveTo(e.center + const Offset(70, 0));
      await a.up();
      await b.up();
      await e.wait(() => !e.state.refreshing);
      expect(e.state.zoom, closeTo(2, .01));
      final slider = find.byKey(const ValueKey('hybrid-width'));
      for (final brush in ['pen', 'wash']) {
        await t.tap(find.byKey(ValueKey('hybrid-$brush')));
        await t.pumpAndSettle();
        final drag = await t.startGesture(t.getCenter(slider));
        await drag.moveBy(const Offset(-12, 0));
        await t.pump();
        final guide = find.byType(TipAdjustmentPreview);
        expect(guide, findsOneWidget);
        final view = t.widget<TipAdjustmentPreview>(guide);
        expect(view.canvasScale, closeTo(2, .01));
        expect(view.doc.size, e.pad.width);
        expect(view.readout, contains('canvas'));
        expect(view.readout, contains((2 * e.pad.width).round().toString()));
        if (brush == 'wash') {
          expect(view.doc.libraryBrush?.name, 'Watercolor Wash');
          expect(find.byType(TipAdjustmentStamp), findsOneWidget);
          await e.wait(
            () => find
                .descendant(
                  of: find.byType(TipAdjustmentStamp),
                  matching: find.byWidgetPredicate(
                    (w) => w is CustomPaint && w.painter != null,
                  ),
                )
                .evaluate()
                .isNotEmpty,
          );
          await drag.cancel();
        } else {
          expect(view.geometry, isTrue);
          await drag.up();
        }
        await t.pumpAndSettle();
        expect(guide, findsNothing);
        expect(e.book.length, 0);
        expect(e.book.paintedCells, 0);
      }
      await e.close();
    },
  );

  testWidgets(
    'Hybrid editor previews held wash over saved pigment at two zoom levels',
    (t) async {
      final e = await _Editor.mount(t, const Size(980, 660));
      await e.open();
      await e.press('Watercolor Wash');
      Future<void> color(String hex) async {
        await e.press('Colors');
        await t.enterText(
          find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.labelText == 'Hex',
          ),
          hex,
        );
        t.testTextInput.hide();
        await t.pump();
        await e.press('Use color');
      }

      Future<int> centerPixel() async {
        final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
        return (await t.runAsync(() async {
          final image = await layer.toImage(
            Rect.fromCenter(center: e.center, width: 4, height: 4),
          );
          try {
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.rawStraightRgba,
            ))!;
            return data.getUint32(40);
          } finally {
            image.dispose();
          }
        }))!;
      }

      await color('002AFF');
      await e.draw(const Offset(0, -112), const Offset(0, 112));
      await e.close();
      await e.open();
      expect(e.pad.wash, isTrue);
      await color('FF2400');
      for (final zoomed in [false, true]) {
        if (zoomed) {
          final right = await t.startGesture(
            e.center + const Offset(55, 0),
            pointer: 42,
          );
          final left = await t.startGesture(
            e.center - const Offset(55, 0),
            pointer: 41,
          );
          await right.moveBy(const Offset(55, 0));
          await left.moveBy(const Offset(-55, 0));
          await left.up();
          await right.up();
          await e.wait(() => !e.state.refreshing);
          expect(e.state.zoom, closeTo(2, .01));
        }
        final original = await centerPixel();
        final base = await t.runAsync(() => e.book.readPixel(0, 0));
        expect(original & 0xff00, 0xff00);
        expect(base, greaterThan(0));
        final red = await t.startGesture(
          e.center - const Offset(120, 0),
          kind: ui.PointerDeviceKind.stylus,
        );
        await red.moveBy(const Offset(142, 0));
        await e.wait(() => e.state.liveWashReady);
        final preview = await centerPixel();
        expect(e.state.drawing, isTrue);
        expect(e.book.length, 1);
        expect(await t.runAsync(() => e.book.readPixel(0, 0)), base);
        expect(preview >>> 24, greaterThan(original >>> 24));
        expect(preview & 0xff00, lessThan(original & 0xff00));
        await red.moveBy(const Offset(96, 0));
        await e.wait(() => e.state.liveWashReady);
        final held = await centerPixel();
        if (!zoomed) {
          await red.cancel();
          await e.wait(() => !e.state.pending);
          expect(await centerPixel(), original);
          expect(e.book.length, 1);
        } else {
          await red.up();
          await e.wait(
            () => !e.state.pending && !e.state.refreshing && !e.book.busy,
          );
          expect(e.book.length, 2);
          expect(await centerPixel(), held);
          await e.close();
          await e.open();
          expect(e.book.length, 2);
          expect(await centerPixel(), held);
          expect(e.state.zoom, closeTo(2, .01));
        }
      }
      await e.close();
    },
  );

  testWidgets('Hybrid fills the window while only its islands intercept input', (
    t,
  ) async {
    const phone = Size(390, 844);
    t.view.padding = const FakeViewPadding(top: 28, bottom: 24);
    t.view.viewPadding = const FakeViewPadding(top: 28, bottom: 24);
    addTearDown(t.view.resetViewPadding);
    addTearDown(t.view.resetPadding);
    final e = await _Editor.mount(t, phone);
    await e.open();
    expect(t.getRect(e.canvas), Offset.zero & phone);
    expect(e.state.visibleArea.size, phone);
    Future<void> noticeClearsDock() async {
      final messenger = ScaffoldMessenger.of(t.element(e.canvas));
      messenger.showSnackBar(const SnackBar(content: Text('Saved notice')));
      await t.pumpAndSettle();
      final panel = find
          .ancestor(
            of: find.text('Saved notice'),
            matching: find.byType(Material),
          )
          .first;
      final dock = find
          .ancestor(
            of: find.byKey(const ValueKey('hybrid-width')),
            matching: find.byType(ChromeIsland),
          )
          .first;
      expect(t.getTopLeft(dock).dy - t.getBottomLeft(panel).dy, closeTo(15, 1));
      messenger.removeCurrentSnackBar();
      await t.pumpAndSettle();
    }

    await noticeClearsDock();
    expect(t.getRect(find.byType(BackButton)).top, greaterThanOrEqualTo(28));
    expect(
      t.getRect(find.byKey(const ValueKey('hybrid-width'))).bottom,
      lessThanOrEqualTo(phone.height - 24),
    );

    // Disabled controls and noninteractive parts of the dock still shield ink.
    await t.tapAt(t.getCenter(find.byTooltip('Undo')));
    await t.tapAt(t.getCenter(find.textContaining('Scalable')));
    await e.press('Rectangle');
    await e.press('Round pen');
    await t.pumpAndSettle();
    expect(e.book.length, 0);
    expect(e.state.pending || e.state.drawing, isFalse);

    // Between the two groups at the top, a pen still reaches the artwork.
    final gap = e.headerGap;
    await e.draw(gap - e.center, gap - e.center + const Offset(0, 54));
    final a = await t.startGesture(const Offset(125, 12));
    final b = await t.startGesture(const Offset(225, 12));
    await b.moveBy(const Offset(50, 12));
    await b.up();
    await a.up();
    await e.wait(() => !e.state.refreshing);
    final camera = (e.state.zoom, e.state.center);
    expect(camera.$1, greaterThan(1));
    expect(camera.$2, isNot(Offset.zero));
    t.view.padding = const FakeViewPadding(left: 38, right: 8, bottom: 14);
    t.view.viewPadding = const FakeViewPadding(left: 38, right: 8, bottom: 14);
    for (final size in const [
      Size(844, 390),
      Size(1152, 720),
      Size(1440, 900),
    ]) {
      t.view.physicalSize = size;
      await t.pumpAndSettle();
      expect(t.getRect(e.canvas), Offset.zero & size);
      expect((e.state.zoom, e.state.center), camera);
      expect(e.state.visibleArea.width, closeTo(size.width / camera.$1, .001));
      expect(
        e.state.visibleArea.height,
        closeTo(size.height / camera.$1, .001),
      );
      expect(t.getRect(find.byType(BackButton)).left, greaterThanOrEqualTo(38));
      await noticeClearsDock();
    }
    final mouse = await t.startGesture(
      const Offset(104, 850),
      kind: ui.PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(50, 0));
    await mouse.up();
    await e.wait(() => !e.state.pending && !e.state.refreshing && !e.book.busy);
    expect(e.book.length, 2);
    await e.close();
    await e.open();
    expect((e.state.zoom, e.state.center), camera);
    expect(e.book.length, 2);
    await e.close();
  });

  testWidgets(
    'Phone uses shared controls, retains scalable outlines, pigment and redo',
    (t) async {
      final e = await _Editor.mount(t, const Size(360, 770));
      await e.open();
      expect(e.book.persistent, isTrue);
      expect(find.textContaining('Scalable'), findsOneWidget);
      await e.draw(Offset.zero, const Offset(60, 0), cancel: true);
      await e.draw(const Offset(-20, -45), const Offset(20, -45));
      await e.press('Rectangle');
      await e.draw(const Offset(-30, -20), const Offset(30, 20));
      expect(await e.alphaAt(0, -45), greaterThan(0));
      expect(await e.alphaAt(0, -20), greaterThan(0));
      expect(await e.alphaAt(30, 0), greaterThan(0));
      expect(await e.alphaAt(0, 0), 0);
      expect(e.book.paintedCells, 0);
      await e.press('Watercolor Wash');
      expect(find.textContaining('Hybrid'), findsOneWidget);
      await e.draw(const Offset(-60, 0), const Offset(60, 0));
      final wet = await t.runAsync(() => e.book.readPixel(0, 0));
      expect(wet, greaterThan(0));
      expect(e.book.paintedCells, greaterThan(1));
      await t.tap(find.byTooltip('Undo'));
      await e.wait(() => e.book.length == 2 && !e.state.refreshing);
      expect(await t.runAsync(() => e.book.readPixel(0, 0)), 0);
      await e.close();
      final cover = File('${e.folder.path}/cover.png');
      expect(await t.runAsync(() => cover.length()), greaterThan(0));
      await e.open();
      expect(e.book.length, 2);
      expect(e.pad.wash, isTrue);
      expect(await e.alphaAt(0, -20), greaterThan(0));
      await t.tap(find.byTooltip('Redo'));
      await e.wait(() => e.book.length == 3 && !e.state.refreshing);
      expect(await t.runAsync(() => e.book.readPixel(0, 0)), wet);
      await e.close();
    },
  );

  testWidgets(
    'Desktop colors and width, resize, navigation and camera restore without ink',
    (t) async {
      final e = await _Editor.mount(t, const Size(1100, 770));
      await e.open();
      await e.press('Colors');
      final hex = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Hex',
      );
      await t.enterText(hex, 'DA5030');
      t.testTextInput.hide();
      await t.pump();
      await e.press('Use color');
      expect(e.pad.color, 0xffda5030);
      final initial = e.pad.width;
      await t.tap(find.byKey(const ValueKey('hybrid-width')));
      await t.pumpAndSettle();
      final width = e.pad.width;
      expect(width, greaterThan(initial));
      await e.press('Watercolor Wash');
      expect(e.pad.width, 54);
      await e.press('Round pen');
      expect(e.pad.width, width);
      final a = await t.startGesture(e.center - const Offset(35, 0));
      final b = await t.startGesture(e.center + const Offset(35, 0));
      await b.moveBy(const Offset(70, 0));
      await b.up();
      await a.up();
      await e.wait(() => !e.state.refreshing);
      final camera = (e.state.zoom, e.state.center);
      expect(find.byTooltip('Reset view'), findsNothing);
      expect(camera.$1, closeTo(2, 0.01));
      expect(camera.$2, isNot(Offset.zero));
      t.view.physicalSize = const Size(320, 520);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(e.book.length, 0);
      await e.close();
      await e.open();
      expect((e.state.zoom, e.state.center), camera);
      expect(e.pad.color, 0xffda5030);
      expect(e.pad.width, width);
      expect(find.byTooltip('Reset view'), findsNothing);
      expect(find.byIcon(Icons.center_focus_strong), findsNothing);
      expect(find.bySemanticsIdentifier('editor-layers').hitTestable(), findsOneWidget);
      final left = await t.startGesture(e.center - const Offset(90, 0));
      final right = await t.startGesture(e.center + const Offset(90, 0));
      await left.moveTo(e.center - const Offset(20, 0),
          timeStamp: const Duration(milliseconds: 50));
      await right.moveTo(e.center + const Offset(20, 0),
          timeStamp: const Duration(milliseconds: 75));
      await right.up(timeStamp: const Duration(milliseconds: 90));
      await left.up(timeStamp: const Duration(milliseconds: 96));
      await e.wait(() => !e.state.refreshing);
      expect(e.state.center, Offset.zero);
      expect(e.state.zoom, 1);
      expect(e.book.length, 0);
      await e.close();
    },
  );

  for (final (menu, cancel) in const [
    (false, true),
    (true, true),
    (false, false),
  ]) {
    testWidgets(
      'Pending wash opens export immediately (menu=$menu, cancel=$cancel)',
      (t) async {
        final e = await _Editor.mount(t, const Size(390, 700));
        final out = (await t.runAsync(() => e.folder.createTemp('waiting ')))!;
        final picker = FilePickerPlatform.instance;
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        FilePickerPlatform.instance = _Folder(out.uri);
        try {
          await e.open();
          await e.press('Watercolor Wash');
          final stroke = await t.startGesture(
            e.center - const Offset(60, 0),
            kind: ui.PointerDeviceKind.stylus,
          );
          await stroke.moveTo(e.center);
          await stroke.moveTo(e.center + const Offset(60, 0));
          await stroke.up();
          expect(e.book.busy, isTrue);
          // Pump UI frames only, leaving real disk/worker I/O pending.
          Future<void> animate() async {
            await t.pump();
            await t.pump(const Duration(milliseconds: 400));
            await t.pump();
          }

          if (menu) {
            await t.tap(find.byTooltip('More'));
            await animate();
            await t.tap(find.text('Export visible canvas'));
          } else {
            await t.tap(find.byKey(const ValueKey('hybrid-export')));
          }
          await animate();
          expect(find.text('390 × 700 px · PNG'), findsOneWidget);
          await t.tap(find.byKey(const ValueKey('hybrid-save-png')));
          await t.pump();
          expect(find.text('Finishing strokes before export…'), findsOneWidget);
          expect(find.byType(HybridExportPreview), findsNothing);
          if (!cancel) {
            await e.wait(() => find.byType(AlertDialog).evaluate().isEmpty);
            final pixel = await t.runAsync(() => e.book.readPixel(0, 0));
            expect(pixel! >>> 24, greaterThan(0));
            final png = img.decodePng(
              (out.listSync().single as File).readAsBytesSync(),
            )!;
            expect(png.getPixel(195, 350).a, pixel >>> 24);
            await e.close();
            return;
          }
          if (menu) {
            await t.binding.handlePopRoute();
          } else {
            await t.tap(find.text('Cancel'));
          }
          await animate();
          expect(find.byType(AlertDialog), findsNothing);
          expect(e.book.busy, isTrue);
          await e.wait(() => !e.book.busy && !e.state.pending);
          expect(e.book.length, 1);
          expect(out.listSync(), isEmpty);
          final pixel = await t.runAsync(() => e.book.readPixel(0, 0));
          expect(pixel! >>> 24, greaterThan(0));
          await e.close();
          await e.open();
          expect(await t.runAsync(() => e.book.readPixel(0, 0)), pixel);
          await e.press('Export visible canvas');
          await t.tap(find.byKey(const ValueKey('hybrid-save-png')));
          await e.wait(() => find.byType(AlertDialog).evaluate().isEmpty);
          final png = img.decodePng(
            (out.listSync().single as File).readAsBytesSync(),
          )!;
          expect(png.getPixel(195, 350).a, pixel >>> 24);
          await e.close();
        } finally {
          FilePickerPlatform.instance = picker;
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }

  testWidgets(
    'Cancel after real visible tiles keeps the drawing and destination intact',
    (t) async {
      final e = await _Editor.mount(t, const Size(390, 700));
      final out = (await t.runAsync(() => e.folder.createTemp('abort ')))!;
      final picker = FilePickerPlatform.instance;
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      FilePickerPlatform.instance = _Folder(out.uri);
      try {
        await e.open();
        await e.draw(const Offset(-135, -270), const Offset(135, 225));
        await e.press('Watercolor Wash');
        await e.draw(const Offset(92, -252), const Offset(-138, 208));
        final version = e.book.revision;
        await e.press('Export visible canvas');
        await t.tap(find.text('4×'));
        await t.pumpAndSettle();
        expect(find.textContaining('Time unknown'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('hybrid-save-png')));
        final view = find.byType(HybridExportPreview);
        await e.wait(
          () =>
              view.evaluate().isNotEmpty &&
              t.widget<HybridExportPreview>(view).job.completed >= 10,
        );
        final job = t.widget<HybridExportPreview>(view).job;
        expect(job.completed, lessThan(job.total));
        expect(job.rgba.any((v) => v != 0), isTrue);
        await t.pump(const Duration(milliseconds: 165));
        expect(find.textContaining('Rendering ·'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('hybrid-export-progress-image')),
          findsOneWidget,
        );
        await t.tap(find.text('Cancel'));
        await e.wait(() => view.evaluate().isEmpty && out.listSync().isEmpty);
        await t.pumpAndSettle();
        expect(job.completed, lessThan(job.total));
        expect(e.book.revision, version);
        expect(e.book.length, 2);
        await e.close();
      } finally {
        FilePickerPlatform.instance = picker;
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  for (final desktop in [false, true]) {
    testWidgets(
      'Export visible Hybrid artwork on ${desktop ? "desktop" : "Android"} through normal controls',
      (t) async {
        final e = await _Editor.mount(t, const Size(360, 650));
        final out = (await t.runAsync(
          () => e.folder.createTemp('destination é '),
        ))!;
        final picker = FilePickerPlatform.instance;
        const media = MethodChannel('dev.tipstroke/media');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        if (desktop) {
          debugDefaultTargetPlatformOverride = TargetPlatform.windows;
          FilePickerPlatform.instance = _Folder(out.uri);
        }
        final sent = <Uint8List>[];
        int? observedSize;
        String? path;
        messenger.setMockMethodCallHandler(media, (call) async {
          if (call.method != 'saveFileFromPath') return null;
          path = call.arguments['path'];
          observedSize = call.arguments['verifyBytes'];
          sent.add(File(path!).readAsBytesSync());
          return true;
        });
        try {
          await e.open();
          expect(e.state.visibleArea.size, const Size(360, 650));
          // Behind Export at the top and inside the bottom toolbar's row.
          // The pen starts outside each island and travels under the control.
          final gap = e.headerGap.dx - e.center.dx;
          await e.draw(Offset(gap, -300), const Offset(-145, -300));
          await e.draw(const Offset(-110, 322), const Offset(-110, 265));
          await e.draw(const Offset(-40, -30), const Offset(40, -30));
          await e.press('Watercolor Wash');
          await e.draw(const Offset(-60, 25), const Offset(60, 25));
          final bounds = e.state.visibleArea;
          final wet = await t.runAsync(() => e.book.readPixel(0, 25));
          expect(wet, greaterThan(0));
          final version = e.book.revision;
          await e.press('Export visible canvas');
          await t.tap(find.text('Cancel'));
          await t.pumpAndSettle();
          expect(sent, isEmpty);
          expect(out.listSync(), isEmpty);
          await e.press('Export visible canvas');
          final scale = desktop ? 2 : 4;
          await t.tap(find.text('$scale×'));
          await t.pumpAndSettle();
          expect(find.text('Recompute watercolor'), findsOneWidget);
          if (desktop) {
            await t.tap(find.text('Recompute watercolor'));
            await t.pumpAndSettle();
            expect(
              find.textContaining('Remixes at export size'),
              findsOneWidget,
            );
          }
          await t.tap(find.byKey(const ValueKey('hybrid-save-png')));
          if (!desktop) {
            await e.wait(() => find.text('Files').evaluate().isNotEmpty);
            await t.pump(const Duration(milliseconds: 350));
            await t.tap(find.text('Files'));
          }
          await e.wait(
            () =>
                find.byType(AlertDialog).evaluate().isEmpty ||
                find.textContaining('Could not save').evaluate().isNotEmpty,
          );
          expect(find.textContaining('Could not save'), findsNothing);
          await t.pumpAndSettle();
          if (desktop) {
            final file = out.listSync().single as File;
            expect(file.path.endsWith('.png'), isTrue);
            sent.add(file.readAsBytesSync());
          } else {
            expect(observedSize, sent.single.length);
            expect(File(path!).existsSync(), isFalse);
          }
          final png = img.decodePng(sent.single)!;
          expect(png.width, (bounds.width * scale).ceil());
          expect(png.height, (bounds.height * scale).ceil());
          int alpha(int x, int y) => png
              .getPixel(
                ((x - bounds.left) * scale).floor(),
                ((y - bounds.top) * scale).floor(),
              )
              .a
              .toInt();
          expect(alpha(0, -30), greaterThan(0));
          expect(alpha(-115, -300), greaterThan(0));
          expect(alpha(-110, 292), greaterThan(0));
          expect(alpha(115, 292), 0);
          expect(alpha(0, 25), greaterThan(0));
          expect(alpha(-100, -80), 0);
          await e.press('Export visible canvas');
          if (desktop) {
            expect(find.textContaining('Time unknown'), findsOneWidget);
            await t.tap(find.text('2×'));
            await t.pumpAndSettle();
            await t.tap(find.text('Recompute watercolor'));
            await t.pumpAndSettle();
          }
          expect(find.textContaining('PNG estimate'), findsOneWidget);
          await t.tap(find.text('Cancel'));
          await t.pumpAndSettle();
          expect(e.book.revision, version);
          expect(await t.runAsync(() => e.book.readPixel(0, 25)), wet);
          await e.close();
        } finally {
          FilePickerPlatform.instance = picker;
          debugDefaultTargetPlatformOverride = null;
          messenger.setMockMethodCallHandler(media, null);
        }
      },
    );
  }
  testWidgets(
    'iOS Hybrid preserves the finalized PNG for Photos, Files and cancellation',
    (t) async {
      final e = await _Editor.mount(t, const Size(762, 1390));
      const media = MethodChannel('dev.tipstroke/media');
      final messenger = t.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      var reply = Completer<Object?>();
      messenger.setMockMethodCallHandler(media, (call) {
        calls.add(call);
        return reply.future;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(media, null));
      await e.open();
      // Reproduce the fractional-height visible camera in the iPad report.
      final chrome = 1390 - e.state.visibleArea.height;
      t.view.devicePixelRatio = 2;
      t.view.physicalSize = Size(1524, 2537 + 2 * chrome);
      await t.pumpAndSettle();
      expect(e.state.visibleArea.size, const Size(762, 1268.5));
      await e.draw(const Offset(-40, -30), const Offset(40, -30));
      await e.press('Watercolor Wash');
      await e.draw(const Offset(-60, 25), const Offset(60, 25));
      final version = e.book.revision;
      final wet = await t.runAsync(() => e.book.readPixel(0, 25));
      expect(wet, greaterThan(0));

      Future<void> save(int scale, String destination) async {
        await e.press('Export visible canvas');
        if (scale == 4) {
          await t.tap(find.text('4×'));
          await t.pumpAndSettle();
          await t.tap(find.text('Recompute watercolor'));
          await t.pumpAndSettle();
          expect(find.text('3048 × 5074 px · PNG'), findsOneWidget);
          expect(find.textContaining('Remixes at export size'), findsOneWidget);
        }
        await t.tap(find.byKey(const ValueKey('hybrid-save-png')));
        await e.wait(() => find.text(destination).evaluate().isNotEmpty);
        await t.pump(const Duration(milliseconds: 450));
        await t.tap(find.text(destination));
      }

      Future<File> staged(String method) async {
        await e.wait(() => calls.isNotEmpty, attempts: 7500);
        final call = calls.removeAt(0);
        expect(call.method, method);
        // Swift casts the whole dictionary to [String: String] on both paths.
        final args = call.arguments as Map;
        expect(args.keys, unorderedEquals(['name', 'mime', 'path']));
        expect(args.values, everyElement(isA<String>()));
        expect(args['mime'], 'image/png');
        expect(args['name'], endsWith('.png'));
        final file = File(args['path'] as String);
        expect(file.lengthSync(), greaterThan(0));
        expect(file.path, endsWith('.png'));
        await t.pump(const Duration(seconds: 2));
        expect(file.existsSync(), isTrue);
        return file;
      }

      void complete(Object? value) {
        final pending = reply;
        reply = Completer<Object?>();
        pending.complete(value);
      }

      Future<void> cleaned(File file) async {
        await e.wait(
          () =>
              !file.parent.existsSync() &&
              find.byType(LinearProgressIndicator).evaluate().isEmpty,
        );
        await t.pumpAndSettle();
        expect(e.book.revision, version);
        expect(await t.runAsync(() => e.book.readPixel(0, 25)), wet);
      }

      await save(1, 'Photos');
      final photo = await staged('saveToLibrary');
      await t.runAsync(() => _checkHybridPng(photo, 1));
      complete(null);
      await cleaned(photo);
      expect(find.text('Export visible canvas'), findsNothing);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();

      await save(4, 'Photos');
      final full = await staged('saveToLibrary');
      await t.runAsync(() => _checkHybridPng(full, 4));
      final rejected = reply;
      reply = Completer<Object?>();
      rejected.completeError(
        PlatformException(code: 'permission', message: 'Photos access denied'),
      );
      await e.wait(() => find.text('Save to Files').evaluate().isNotEmpty);
      await t.pump(const Duration(milliseconds: 450));
      expect(find.text('Photos access denied'), findsOneWidget);
      await t.tap(find.text('Save to Files'));
      expect((await staged('saveFileFromPath')).path, full.path);
      complete(true);
      await cleaned(full);
      expect(find.text('Export visible canvas'), findsNothing);

      await save(1, 'Files');
      final cancelled = await staged('saveFileFromPath');
      complete(false);
      await cleaned(cancelled);
      expect(find.text('Save PNG').hitTestable(), findsOneWidget);
      expect(find.textContaining('Could not save'), findsNothing);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await e.close();
      await e.open();
      expect(await t.runAsync(() => e.book.readPixel(0, 25)), wet);
      await e.close();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'Android Hybrid reuses the verified PNG if Files has a stale size or a short copy',
    (t) async {
      final e = await _Editor.mount(t, const Size(1152, 650));
      const media = MethodChannel('dev.tipstroke/media');
      final messenger = t.binding.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      var reply = Completer<Object?>();
      messenger.setMockMethodCallHandler(media, (call) {
        calls.add(call);
        return reply.future;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(media, null));
      await e.open();
      const area = Size(1152, 553);
      t.view.physicalSize = Size(
        1152,
        650 - e.state.visibleArea.height + area.height,
      );
      await t.pumpAndSettle();
      expect(e.state.visibleArea.size, area);
      await e.draw(const Offset(-40, -30), const Offset(40, -30));
      await e.press('Watercolor Wash');
      await e.draw(const Offset(-60, 25), const Offset(60, 25));
      final revision = e.book.revision;
      final wet = await t.runAsync(() => e.book.readPixel(0, 25));
      expect(wet, greaterThan(0));

      void complete(Object value) {
        final pending = reply;
        reply = Completer<Object?>();
        if (value is PlatformException) {
          pending.completeError(value);
        } else {
          pending.complete(value);
        }
      }

      for (final (scale, direct) in const [
        (1, false),
        (1, true),
        (2, false),
        (4, false),
      ]) {
        await e.press('Export visible canvas');
        if (scale > 1) {
          await t.tap(find.text('$scale×'));
          await t.pumpAndSettle();
          await t.tap(find.text('Recompute watercolor'));
          await t.pumpAndSettle();
          expect(find.textContaining('Remixes at export size'), findsOneWidget);
        }
        expect(
          find.text('${1152 * scale} × ${553 * scale} px · PNG'),
          findsOneWidget,
        );
        await t.tap(find.byKey(const ValueKey('hybrid-save-png')));
        await e.wait(() => find.text('Files').evaluate().isNotEmpty);
        await t.pump(const Duration(milliseconds: 350));
        expect(find.text('Gallery'), findsOneWidget);
        expect(find.text('Downloads/TipStroke'), findsOneWidget);
        await t.tap(find.text(direct ? 'Save to Downloads' : 'Files'));
        await e.wait(() => calls.isNotEmpty, attempts: 7500);
        final request = calls.removeAt(0);
        expect(
          request.method,
          direct ? 'saveDownloadFromPath' : 'saveFileFromPath',
        );
        final file = File(request.arguments['path'] as String);
        final length = file.lengthSync();
        expect(request.arguments['verifyBytes'], length);
        expect(request.arguments['mime'], 'image/png');
        await t.runAsync(() => _checkHybridPng(file, scale, area: area));
        if (direct) {
          complete({'name': 'direct.png', 'bytes': length});
          await e.wait(() => !file.parent.existsSync());
          await t.pumpAndSettle();
          expect(
            find.text('Saved to Downloads/TipStroke/direct.png'),
            findsOneWidget,
          );
          expect(calls, isEmpty);
          await t.pump(const Duration(seconds: 5));
        } else if (scale == 1) {
          complete(false);
          await e.wait(
            () =>
                !file.parent.existsSync() &&
                find.byType(LinearProgressIndicator).evaluate().isEmpty,
          );
          expect(find.text('Save to Downloads'), findsNothing);
          await t.tap(find.text('Cancel'));
        } else {
          if (scale == 2) {
            complete({'verifiedBytes': length, 'reportedBytes': 0});
          } else {
            complete(
              PlatformException(code: 'export_file', message: 'Short read'),
            );
          }
          await e.wait(
            () => find.text('Save to Downloads').evaluate().isNotEmpty,
          );
          await t.pump(const Duration(milliseconds: 350));
          expect(file.lengthSync(), length);
          expect(
            t
                .getSize(
                  find
                      .ancestor(
                        of: find.text(
                          scale == 2
                              ? 'File size differs'
                              : 'Could not verify the PNG',
                        ),
                        matching: find.byType(Material),
                      )
                      .first,
                )
                .width,
            lessThanOrEqualTo(440),
          );
          if (scale == 2) {
            expect(
              find.textContaining('$length bytes matched'),
              findsOneWidget,
            );
            expect(
              find.textContaining('Files reports 0 bytes'),
              findsOneWidget,
            );
            await t.tap(find.text('Close'));
          } else {
            expect(find.text('Could not verify the PNG'), findsOneWidget);
            final before = file.readAsBytesSync();
            await t.tap(find.text('Save to Downloads'));
            await e.wait(() => calls.isNotEmpty);
            final recovery = calls.removeAt(0);
            expect(recovery.method, 'saveDownloadFromPath');
            expect(recovery.arguments, request.arguments);
            expect(file.readAsBytesSync(), orderedEquals(before));
            complete({'name': 'copy.png', 'bytes': length});
          }
          await e.wait(() => !file.parent.existsSync());
        }
        await t.pumpAndSettle();
        expect(calls, isEmpty);
        expect(e.book.revision, revision);
        expect(await t.runAsync(() => e.book.readPixel(0, 25)), wet);
        expect(find.textContaining('PNG saved'), findsNothing);
        expect(find.textContaining('Could not save'), findsNothing);
      }
      expect(
        find.text('Saved to Downloads/TipStroke/copy.png'),
        findsOneWidget,
      );
      await e.close();
      await e.open();
      expect(await t.runAsync(() => e.book.readPixel(0, 25)), wet);
      await e.close();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}

// Verify the RGBA samples without allocating a 15-megapixel test bitmap.
// The streaming world encoder emits PNG filter 0 on each scanline.
Future<void> _checkHybridPng(
  File png,
  int scale, {
  Size area = const Size(762, 1268.5),
}) async {
  final width = (area.width * scale).ceil(),
      height = (area.height * scale).ceil();
  final bytes = await png.readAsBytes();
  final data = ByteData.sublistView(bytes);
  expect([data.getUint32(16), data.getUint32(20)], [width, height]);
  expect([bytes[24], bytes[25]], [8, 6]);
  Stream<List<int>> payload() async* {
    for (int i = 8; i < bytes.length;) {
      final n = data.getUint32(i);
      if (data.getUint32(i + 4) == 0x49444154) {
        yield Uint8List.sublistView(bytes, i + 8, i + 8 + n);
      }
      i += 12 + n;
    }
  }

  final stride = width * 4 + 1;
  int index(int y) =>
      ((area.height / 2 + y) * scale).floor() * stride +
      (area.width / 2 * scale).floor() * 4 +
      4;
  final alpha = <int, int>{};
  var cursor = 0;
  await for (final row in zlib.decoder.bind(payload())) {
    for (final y in [-80, -30, 25]) {
      final p = index(y) - cursor;
      if (p >= 0 && p < row.length) alpha[y] = row[p];
    }
    cursor += row.length;
  }
  expect(cursor, stride * height);
  expect(alpha[-80], 0);
  expect(alpha[-30], greaterThan(0));
  expect(alpha[25], inInclusiveRange(1, 254));
  print(
    'Verified mobile bridge PNG ${width}x$height with ${bytes.length} bytes and alpha $alpha',
  );
}
