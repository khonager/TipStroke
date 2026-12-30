import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/drawing_time.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/gallery_page.dart';
import 'package:ink_lab/gallery_store.dart';
import 'package:ink_lab/main.dart' show DrawingPage;
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/sprite_sheet.dart';
import 'package:ink_lab/sprite_sheet_preview.dart';

import 'support/editor_document.dart';
import 'support/editor_io.dart';
import 'support/photo_picker.dart' show waitFor;

final class _File extends PlatformFile {
  _File(this.name, this.data, {this.reportedLength, this.chunks = 1});
  @override
  final String name;
  final Uint8List data;
  final int? reportedLength;
  final int chunks;
  int reads = 0;

  @override
  Future<int?> length() async => reportedLength;

  @override
  Stream<Uint8List> readAsByteStream() async* {
    for (var i = 0; i < chunks; i++) {
      reads++;
      yield data;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Picker extends FilePickerPlatform {
  _File? result;
  int calls = 0;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    expect(type, FileType.custom);
    expect(allowedExtensions, ['png', 'zip']);
    calls++;
    return result;
  }
}

// A non-square 2 × 2 atlas with a one-pixel gutter. The last cell is painted
// to prove that excluding it is an explicit count, not an alpha heuristic.
Uint8List _atlas() {
  final sheet = img.Image(width: 9, height: 7, numChannels: 4);
  for (final (i, color) in [
    [255, 0, 0, 255],
    [0, 255, 0, 128],
    [0, 0, 255, 255],
    [255, 255, 0, 255],
  ].indexed) {
    sheet.setPixelRgba(
      (i % 2) * 5 + 2,
      (i ~/ 2) * 4 + 1,
      color[0],
      color[1],
      color[2],
      color[3],
    );
  }
  return img.encodePng(sheet);
}

class _Gallery {
  _Gallery(this.t);
  final WidgetTester t;
  final picker = _Picker();
  final support = Directory.systemTemp.createTempSync('sheet-gallery-');
  late final store = GalleryStore(Directory('${support.path}/flutter-ink-lab'));
  GalleryProject? opened;
  DrawingTime? clock;

  Future<void> open(Size size) async {
    final previous = FilePickerPlatform.instance;
    FilePickerPlatform.instance = picker;
    addTearDown(() async {
      FilePickerPlatform.instance = previous;
      await t.binding.setSurfaceSize(null);
      // Windows can retain the last thumbnail read handle briefly after
      // unmount. Only retry ERROR_SHARING_VIOLATION on this disposable root.
      for (var attempt = 0; ; attempt++) {
        try {
          await support.delete(recursive: true);
          break;
        } on FileSystemException catch (error) {
          if (!Platform.isWindows ||
              error.osError?.errorCode != 32 ||
              attempt >= 8) {
            rethrow;
          }
          await Future<void>.delayed(
            Duration(milliseconds: 25 << (attempt > 3 ? 3 : attempt)),
          );
        }
      }
    });
    await t.binding.setSurfaceSize(size);
    await t.pumpWidget(
      MaterialApp(
        theme: tipStrokeTheme(),
        home: GalleryPage(
          supportDirectory: support,
          editor: (project) {
            opened = project;
            return DrawingPage(
              sketchFile: project.sketchFile,
              drawingTime: clock = DrawingTime(project.sketchFile.parent),
              title: project.name,
              brushDirectory: store.root,
            );
          },
        ),
      ),
    );
    await idle();
  }

  Future<void> idle() async {
    await waitFor(t, () {
      final dynamic state = t.state(find.byType(GalleryPage));
      return state.initialized && !state.busy;
    });
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> pick(_File? file, {bool dialog = true}) async {
    final before = picker.calls;
    picker.result = file;
    await t.tap(find.byTooltip('Import'));
    await t.pumpAndSettle();
    final item = find.text('Sprite sheet');
    await t.ensureVisible(item);
    await t.pumpAndSettle();
    await t.tap(item);
    await t.pump(const Duration(milliseconds: 400));
    await waitFor(t, () => picker.calls != before);
    if (!dialog) return idle();
    await waitFor(
      t,
      () => find.byType(SpriteSheetPreview).evaluate().isNotEmpty,
    );
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> tap(Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pump();
  }

  Future<void> enter(String field, String value) async {
    final finder = find.byKey(ValueKey('sheet-$field'));
    await t.ensureVisible(finder);
    await t.enterText(finder, value);
    await t.pump();
  }

  Finder get submit => find.byKey(const ValueKey('sheet-import'));
  bool get valid => t.widget<FilledButton>(submit).onPressed != null;

  Future<Sketch> importAndOpen() async {
    await tap(submit);
    await waitFor(
      t,
      () => find.byKey(const ValueKey('drawing-surface')).evaluate().isNotEmpty,
    );
    await t.pumpAndSettle();
    return editorDocument(t);
  }

  Future<void> close() async {
    final dynamic editor = opened == null
        ? null
        : t.state(find.byType(DrawingPage));
    if (opened != null) {
      await t.tap(find.byType(BackButton).first);
      await t.pump();
      await waitFor(t, () => find.byType(DrawingPage).evaluate().isEmpty);
      await idle();
    }
    await t.pumpWidget(const SizedBox());
    if (editor != null) {
      // Back can finish navigation before the editor's dispose writes drain.
      await pumpUntilSaved(
        t,
        Future.wait<void>([
          if (clock case final current?) current.pause(),
          if (editor.writing case final Future<void> save) save,
          editor.preferenceWrite as Future<void>,
          if (editor.recording != null)
            editor.recording.drained as Future<void>,
          if (editor.brushPrefs != null)
            editor.brushPrefs.drained as Future<void>,
        ]).then<void>((_) {}),
      );
    }
  }
}

void main() {
  testWidgets(
    'Gallery imports a gapped PNG on a phone and saves editable row-major cels',
    (t) async {
      final app = _Gallery(t);
      await app.open(const Size(374, 760));
      await app.pick(_File('sheet.png', _atlas()));
      final preview = find.byType(SpriteSheetPreview);
      final raw = find.descendant(of: preview, matching: find.byType(RawImage));
      await waitFor(t, () => t.widget<RawImage>(raw).image != null);
      expect(t.widget<RawImage>(raw).filterQuality, FilterQuality.none);
      final image = t.widget<RawImage>(raw).image;
      await app.enter('title', 'Run');
      await app.enter('Cell width', '4');
      expect(app.valid, isFalse);
      await app.enter('Cell height', '3');
      await app.enter('Gap', '1');
      expect(t.widget<SpriteSheetPreview>(preview).grid!.count, 4);
      await app.enter('Frames', '2');
      expect(app.valid, isFalse);
      await app.enter('Frames', '3');
      await app.enter('FPS', '61');
      expect(app.valid, isFalse);
      await app.enter('FPS', '24');
      expect(app.valid, isTrue);
      final grid = t.widget<SpriteSheetPreview>(preview).grid!;
      expect([grid.columns, grid.rows, grid.count, grid.padding], [2, 2, 3, 1]);
      expect(t.widget<RawImage>(raw).image, same(image));

      final doc = await app.importAndOpen();
      expect(app.opened!.name, 'Run');
      expect([doc.width, doc.height, doc.frameCount, doc.fps], [4, 3, 3, 24]);
      expect(doc.backgroundOpacity, 0);
      expect(doc.read(2, 1), 0xffff0000);
      expect(doc.isLayerLocked(0), isFalse);
      expect(doc.layerPhoto(0), isNull);
      expect(find.byTooltip('Play animation'), findsOneWidget);
      await app.close();
      final copy = Sketch();
      await t.runAsync(() async {
        await SketchStore(app.opened!.sketchFile).open(copy);
        for (final (i, color) in [0xffff0000, 0x8000ff00, 0xff0000ff].indexed) {
          await copy.prepareFrame(i, () => true);
          copy.selectFrame(i);
          expect(copy.read(2, 1), color);
          expect(copy.read(0, 0), 0);
          expect(copy.frameExposure(i), 1);
        }
      });
    },
  );

  testWidgets(
    'timed ZIP restores source dimensions, holds, repeats and playback',
    (t) async {
      final app = _Gallery(t);
      await app.open(const Size(1180, 820));
      const grid = SpriteGrid(
        cellWidth: 7,
        cellHeight: 6,
        frameWidth: 3,
        frameHeight: 2,
        columns: 2,
        count: 3,
        padding: 2,
      );
      final zip = encodeSpriteSheet(
        grid,
        [
          for (int i = 1; i <= 3; i++)
            Uint8List(24)..setRange(0, 4, [20, i, 15, 255]),
        ],
        SpriteTiming(
          name: 'Blink',
          fps: 30,
          mode: PlaybackMode.pingPong,
          exposures: [2, 3, 1],
          repeats: [(first: 0, last: 1, passes: 2)],
        ),
      );
      await app.pick(_File('renamed.zip', zip, reportedLength: zip.length));
      expect(find.text('Blink'), findsOneWidget);
      expect(find.textContaining('30 FPS'), findsOneWidget);
      expect(find.textContaining('repeat sections'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      final doc = await app.importAndOpen();
      expect(app.opened!.name, 'Blink');
      expect([doc.width, doc.height, doc.frameCount, doc.fps], [3, 2, 3, 30]);
      expect(doc.read(0, 0), 0xff14010f);
      expect(doc.playbackMode, PlaybackMode.pingPong);
      expect(List.generate(3, doc.frameExposure), [2, 3, 1]);
      expect(doc.playbackFrames, [0, 1, 0, 1, 2]);
      await app.close();
    },
  );

  testWidgets(
    'short screen cancel, broken PNG and overstated or unknown stream leave gallery unchanged',
    (t) async {
      final app = _Gallery(t);
      await app.open(const Size(740, 350));
      await app.pick(null, dialog: false);
      await app.pick(_File('sheet.png', _atlas()));
      await app.tap(find.text('Cancel'));
      await app.idle();
      final known = _File(
        'big.png',
        Uint8List(1),
        reportedLength: spriteSheetByteLimit + 1,
      );
      final streamed = _File('stream.png', Uint8List(1024 * 1024), chunks: 30);
      for (final file in [known, streamed, _File('bad.png', Uint8List(16))]) {
        await app.pick(file, dialog: false);
        expect(find.byType(MaterialBanner), findsOneWidget);
        await app.tap(find.text('Dismiss'));
      }
      expect(known.reads, 0);
      expect(streamed.reads, spriteSheetByteLimit ~/ streamed.data.length + 1);
      expect(app.opened, isNull);
      expect((await t.runAsync(() => app.store.list()))!, isEmpty);
      await app.close();
    },
  );
}
