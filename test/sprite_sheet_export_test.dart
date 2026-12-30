import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/sprite_sheet.dart';
import 'package:ink_lab/sprite_sheet_export.dart';
import 'package:ink_lab/sprite_sheet_preview.dart';

import 'support/canvas_snapshot.dart';
import 'support/editor_document.dart';

Sketch _animation() {
  final s = Sketch(width: 31, height: 18)
    ..configureImportedTimeline(
      [(id: 'a', exposure: 2), (id: 'b', exposure: 1), (id: 'c', exposure: 4)],
      fps: 60,
      mode: PlaybackMode.pingPong,
      selected: 0,
    )
    ..addImportedTiles(0, {0: Uint32List(Sketch.tilePixels)..[0] = 0x81e0070a})
    ..selectFrame(1)
    ..addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)
        ..[17 * Sketch.tileSize + 30] = 0xff1256dd,
    })
    ..addLayer()
    ..setTimelineBackground(1, true)
    ..addImportedTiles(1, {0: Uint32List(Sketch.tilePixels)..[1] = 0xff883322})
    ..addLayer()
    ..addImportedTiles(2, {0: Uint32List(Sketch.tilePixels)..[2] = 0xff00dd00})
    ..setLayerVisible(2, false)
    ..setSectionRepeat(0, 1, 3);
  return s;
}

class _Files extends FilePickerPlatform {
  Uint8List? saved;
  String? name;
  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    name = fileName;
    saved = bytes;
    return Uri.file('/picked/$fileName');
  }
}

Future<void> _until(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 400 && !done(); i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await t.pump(const Duration(milliseconds: 24));
  }
  expect(done(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('One transparent cell per drawing, not per playback tick, on all four page turns', () async {
    final s = _animation();
    final before = (
      s.selectedFrame,
      s.artworkRevision,
      s.undoCount,
      s.totalTicks,
    );
    final dir = Directory.systemTemp.createTempSync('sheets');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final turn in [0, 1, 2, 3]) {
      s.galleryRotationQuarterTurns = turn;
      final p = s.page;
      final w = p.displayWidth, h = p.displayHeight;
      final grid = SpriteGrid(
        cellWidth: w + 3,
        cellHeight: h + 2,
        frameWidth: w,
        frameHeight: h,
        columns: 2,
        count: 3,
        padding: 3,
      );
      final rgba = await renderSpriteFrames(s, grid, active: () => true);
      final png = encodeSpriteSheet(grid, rgba!, null);
      final data = decodeSpriteSheet(
        packSpriteSheet(png, grid, spriteTimingFor(s, 'Arc')),
      );
      expect(data.png, png);
      final t = data.timing!;
      expect(t.name, 'Arc');
      expect(t.exposures, [2, 1, 4]);
      expect(t.repeats, [(first: 0, last: 1, passes: 3)]);
      final file = SketchStore(File('${dir.path}/$turn'));
      final imported = importSpriteSheet(data, data.grid!, t);
      await file.save(imported);
      final d = Sketch();
      expect(await file.open(d), isTrue);
      expect(
        [d.width, d.height, d.frameCount, d.fps, d.totalTicks],
        [w, h, 3, 60, s.totalTicks],
      );
      expect(d.playbackMode, s.playbackMode);
      expect(d.backgroundOpacity, 0);
      for (int tick = 0; tick < 3 * s.totalTicks; tick++) {
        expect(d.frameAtPlaybackTick(tick), s.frameAtPlaybackTick(tick));
      }
      for (var f = 0; f < 3; f++) {
        d.selectFrame(f);
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            final pos = p.source(x, y);
            final expected = switch (pos) {
              (0, 0) when f == 0 => 0x81e0070a,
              (30, 17) when f == 1 => 0xff1256dd,
              (1, 0) => 0xff883322,
              _ => 0,
            };
            expect(
              d.layerPixel(0, x, y),
              expected,
              reason: 'turn $turn frame $f pixel $x,$y',
            );
          }
        }
      }
      expect((
        s.selectedFrame,
        s.artworkRevision,
        s.undoCount,
        s.totalTicks,
      ), before);
    }
  });

  test(
    'Early cancellation stops between frames without moving the playhead',
    () async {
      final s = _animation();
      final before = (s.selectedFrame, s.artworkRevision, s.undoCount);
      var n = 0;
      final result = await renderSpriteFrames(
        s,
        const SpriteGrid(cellWidth: 31, cellHeight: 18, columns: 2, count: 3),
        active: () => n < 1,
        progress: (i) => n = i,
      );
      expect(result, isNull);
      expect(n, 1);
      expect((s.selectedFrame, s.artworkRevision, s.undoCount), before);
    },
  );

  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.windows,
  ]) {
    testWidgets(
      'Editor > Export > Sprite sheet validates layout and saves timing via $platform',
      (t) async {
        final files = _Files();
        final old = FilePickerPlatform.instance;
        FilePickerPlatform.instance = files;
        debugDefaultTargetPlatformOverride = platform;
        const media = MethodChannel('dev.tipstroke/media');
        final messenger = t.binding.defaultBinaryMessenger;
        File? staged;
        Uint8List? delivered;
        messenger.setMockMethodCallHandler(media, (m) async {
          if (m.method != 'saveFileFromPath') return null;
          final args = m.arguments as Map;
          staged = File(args['path']);
          delivered = staged!.readAsBytesSync();
          expect(args['mime'], 'application/zip');
          expect(args['name'], 'Loop.zip');
          if (platform == TargetPlatform.android) {
            expect(args['verifyBytes'], delivered!.length);
          } else {
            expect(args.values.every((v) => v is String), isTrue);
          }
          return true;
        });
        addTearDown(() {
          FilePickerPlatform.instance = old;
          messenger.setMockMethodCallHandler(media, null);
          debugDefaultTargetPlatformOverride = null;
          t.view.reset();
          t.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final view = CanvasSnapshot(t);
        await view.open(_animation(), theme: tipStrokeTheme());
        final wide = platform == TargetPlatform.windows;
        final size = wide ? const Size(1190, 740) : const Size(375, 812);
        await t.binding.setSurfaceSize(size);
        await t.pumpAndSettle();
        final source = editorDocument(t);
        final before = (
          source.selectedFrame,
          source.artworkRevision,
          source.undoCount,
          source.layerCount,
        );
        await t.tap(find.byTooltip('Export'));
        await t.pumpAndSettle();
        expect(find.text('Export animation'), findsOneWidget);
        await t.tap(find.text('Sprite sheet'));
        await t.pump(const Duration(milliseconds: 300));
        final preview = find.byType(SpriteSheetPreview);
        await _until(t, () => preview.evaluate().isNotEmpty);
        final first = t.widget<SpriteSheetPreview>(preview).grid!;
        expect(first.count, 3);
        if (!wide) {
          t.platformDispatcher.textScaleFactorTestValue = 1.4;
          await t.binding.setSurfaceSize(size.flipped);
          await t.pump(const Duration(milliseconds: 400));
          expect(find.text('Cancel').hitTestable(), findsOneWidget);
          await t.binding.setSurfaceSize(size);
          t.platformDispatcher.clearTextScaleFactorTestValue();
          await t.pumpAndSettle();
        }
        Future<void> edit(String key, String value) async {
          final field = find.byKey(ValueKey('sheet-$key'));
          await t.ensureVisible(field);
          await t.enterText(field, value);
          await t.pump(const Duration(milliseconds: 220));
        }

        await edit('Cell width', '29');
        expect(find.textContaining('fit the entire frame'), findsOneWidget);
        expect(
          t
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
              .onPressed,
          isNull,
        );
        await edit('Cell width', '33');
        await edit('Columns', '2');
        await edit('Gap (px)', '2');
        await _until(t, () => preview.evaluate().isNotEmpty);
        expect(t.widget<SpriteSheetPreview>(preview).width, 68);
        final check = find.text('Include timing JSON');
        await t.ensureVisible(check);
        await t.pumpAndSettle();
        await t.tap(check);
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextFormField).last, 'Loop');
        await t.pumpAndSettle();
        await t.tap(find.widgetWithText(FilledButton, 'Save'));
        await _until(t, () => preview.evaluate().isEmpty);
        await t.pumpAndSettle();
        final bytes = wide ? files.saved! : delivered!;
        if (wide) expect(files.name, 'Loop.zip');
        if (!wide) expect(staged!.existsSync(), isFalse);
        final data = decodeSpriteSheet(bytes);
        expect(data.grid!.frameWidth, 31);
        expect(data.timing!.exposures, [2, 1, 4]);
        expect(data.timing!.name, 'Loop');
        expect((
          source.selectedFrame,
          source.artworkRevision,
          source.undoCount,
          source.layerCount,
        ), before);
        await view.close();
      },
    );
  }
}
