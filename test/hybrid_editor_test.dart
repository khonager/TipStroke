import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:image/image.dart' as img;

import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/hybrid_editor.dart';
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

  static Future<_Editor> mount(WidgetTester t, Size size) async {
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
                  builder: (_) =>
                      HybridEditor(title: 'New drawing', directory: folder),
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

  Future<void> wait(bool Function() done) async {
    for (var i = 0; i < 1500; i++) {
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
      await e.press('Reset view');
      expect(e.state.center, Offset.zero);
      expect(e.state.zoom, 1);
      expect(e.book.length, 0);
      await e.close();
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
          expect(alpha(0, 25), greaterThan(0));
          expect(alpha(-100, -80), 0);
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
}
