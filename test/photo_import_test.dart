import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:ink_lab/resolution_dialog.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/photo_import.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';

class _CancelPicker extends FilePickerPlatform {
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
  }) async => null;
}

Uint8List photoBytes(int width, int height) => img.encodePng(
  img.Image(width: width, height: height, numChannels: 4)
    ..clear(img.ColorRgba8(30, 70, 120, 255)),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('photo size preview matches editable import and engine limits', () async {
    expect(photoDimensions(16000, 8000, 100), (8192, 4096));
    expect(photoDimensions(8, 24, 100), (16, 24));
    final bytes = photoBytes(201, 101);
    final sketch = await photoDrawingBytes(bytes, 'Photo', percent: 37);
    expect((sketch.width, sketch.height), (74, 37));
    expect(sketch.layerPhoto(0)!.original, bytes);
    expect(sketch.layerPhoto(0)!.scale, closeTo(37 / 101, .00001));
  });

  testWidgets('photo import previews dimensions before cancel or create', (tester) async {
    double? result;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () async {
        result = await chooseResolution(context, width: 201, height: 101,
          minimum: 16, maximum: 100, initial: 100,
          dimensions: (value) => photoDimensions(201, 101, value), importing: true);
      }, child: const Text('Import'),
    ))));
    for (final action in ['Cancel', 'Create']) {
      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(37);
      await tester.pumpAndSettle();
      expect(find.text('201 × 101 → 74 × 37 px'), findsOneWidget);
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(result, action == 'Cancel' ? isNull : equals(37));
    }
  });
  test('convert photo to paint keeps every frame and releases source on reopen', () async {
    final dir = Directory.systemTemp.createTempSync('convert-photo-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/sketch');
    final doc = await photoDrawingBytes(photoBytes(64, 64), 'Photo');
    final id = doc.layerId(0);
    doc.selectLayer(0);
    doc.setLayerLocked(0, true);
    expect(doc.convertPhotoToPaint(0), isFalse);
    doc.setLayerLocked(0, false);
    doc.setLayerOpacity(0, .6);
    final original = doc.layerPhoto(0)!;
    expect(doc.addFrame(duplicate: true), isTrue);
    final moved = original.positioned(48, 32, 1, 0);
    expect(await doc.placePhoto(0, moved), isTrue);
    final before = doc.compositePixel(32, 32);
    expect(doc.convertPhotoToPaint(0), isTrue);
    expect(doc.layerPhoto(0), isNull);
    expect(doc.compositePixel(32, 32), before);
    expect(doc.layerPixel(0, 4, 32), 0);
    doc.undo();
    expect(doc.photoAtFrame(0, 1), same(moved));
    expect(doc.photoAtFrame(0, 0)!.x, original.x);
    doc.redo();
    await SketchStore(file).save(doc);
    final opened = Sketch();
    await SketchStore(file).open(opened);
    expect(opened.layerId(0), id);
    expect(opened.layerOpacity(0), .6);
    expect(opened.layerPhoto(0), isNull);
    expect(opened.layerPixel(0, 4, 32), 0);
    opened.selectFrame(0);
    expect(opened.layerPhoto(0), isNull);
    expect(opened.layerPixel(0, 4, 32), 0xff1e4678);
    opened
      ..selectLayer(0)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..color = 0xffaa2420
      ..start(const Offset(32, 32), 1, 0, 0)
      ..finish();
    expect(opened.layerPixel(0, 32, 32), 0xffaa2420);
  });
  test(
    'duplicate photo layers share a single original after reopening',
    () async {
      final dir = Directory.systemTemp.createTempSync('photo-duplicates-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/sketch');
      final source = photoBytes(120, 80);
      final doc = await photoDrawingBytes(source, 'Original');
      doc.selectLayer(0);
      expect(doc.duplicateLayer(0), true);
      await SketchStore(file).save(doc);
      final opened = Sketch();
      await SketchStore(file).open(opened);
      expect(opened.layerPhoto(0)!.original, source);
      expect(
        opened.layerPhoto(1)!.original,
        same(opened.layerPhoto(0)!.original),
      );
      expect(opened.layerPhoto(0), isNot(same(opened.layerPhoto(1))));
      expect(opened.layerPixel(0, 60, 40), opened.layerPixel(1, 60, 40));
    },
  );

  test(
    'a gallery photo starts on an editable canvas at its source size',
    () async {
      final original = photoBytes(160, 92);
      final sketch = await photoDrawingBytes(original, 'Photo.png');
      expect((sketch.width, sketch.height), (160, 92));
      expect(sketch.layerPhoto(0)!.original, original);
      expect(sketch.activeLayer, 1);
      expect(sketch.undoCount, 0);
      sketch
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct
        ..color = 0xffaa2420
        ..start(const Offset(80, 46), 1, 0, 0)
        ..finish();
      expect(sketch.layerPixel(1, 80, 46), 0xffaa2420);
      expect(sketch.layerPixel(0, 80, 46), 0xff1e4678);
    },
  );
  test(
    'placed photo is centered, editable, and adds one undoable layer',
    () async {
      final doc = Sketch(width: 128, height: 128);
      final bytes = photoBytes(256, 64);
      final paintId = doc.layerId(0);
      expect(await importLayerPhotoBytes(doc, bytes, name: 'Beach.png'), true);
      expect(doc.layerCount, 2);
      expect((doc.activeLayer, doc.selectedLayerCount), (1, 1));
      expect(doc.layerId(1), paintId);
      expect(doc.layerName(0), 'Beach.png');
      final placed = doc.layerPhoto(0)!;
      expect((placed.x, placed.y, placed.scale), (64.0, 64.0, .5));
      expect(placed.original, orderedEquals(bytes));
      expect(doc.layerPixel(0, 64, 64), 0xff1e4678);
      expect(doc.layerPixel(0, 64, 40), 0);
      expect(doc.undoCount, 1);
      doc.undo();
      expect((doc.layerCount, doc.activeLayer), (1, 0));
      doc.redo();
      expect(
        (doc.layerCount, doc.activeLayer, doc.selectedLayerCount),
        (2, 1, 1),
      );
      expect(doc.compositePixel(64, 64), 0xff1e4678);
      void paintOverPhoto(Sketch drawing, double x) {
        drawing
          ..tool = DrawingTool.pen
          ..nib = InkNib.direct
          ..color = 0xffee2600
          ..start(Offset(x, 64), 1, 0, 0)
          ..finish();
        expect(drawing.layerPixel(1, x.toInt(), 64), 0xffee2600);
        expect(drawing.compositePixel(x.toInt(), 64), 0xffee2600);
        expect(drawing.layerPixel(0, x.toInt(), 64), 0xff1e4678);
      }

      paintOverPhoto(doc, 64);
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final store = SketchStore(File('${dir.path}/sketch.bin'));
      await store.save(doc);
      final reopened = Sketch();
      await store.open(reopened);
      expect(reopened.layerPhoto(0)!.original, orderedEquals(bytes));
      expect(reopened.layerId(reopened.activeLayer), paintId);
      expect(reopened.compositePixel(64, 64), 0xffee2600);
      paintOverPhoto(reopened, 80);
    },
  );

  test('small photo stays native size on the chosen animation frame', () async {
    final doc = Sketch(width: 128, height: 128)..addFrame();
    final bytes = photoBytes(6, 8);
    await importLayerPhotoBytes(doc, bytes, name: '');
    expect(doc.layerName(0), 'Imported image');
    expect(doc.layerPhoto(0)!.scale, 1);
    expect(doc.layerPixel(0, 64, 64), 0xff1e4678);
    doc.selectFrame(0);
    expect(doc.layerPixel(0, 64, 64), 0);
    doc.selectFrame(1);
    expect(doc.layerPhoto(0)?.original, orderedEquals(bytes));
    final pending = doc.insertPhotoLayer('Another', doc.layerPhoto(0)!);
    doc.selectFrame(0);
    expect(await pending, false);
    expect(doc.layerCount, 2);
    final reading = importLayerPhotoBytes(doc, bytes, name: 'Pending file');
    doc.selectFrame(1);
    await expectLater(reading, throwsFormatException);
    expect(doc.layerCount, 2);
  });

  test(
    'constrained selection reuses overlay or creates one in a single undo',
    () async {
      final doc = Sketch(width: 128, height: 128)..setLayerLocked(0, true);
      final oldUndo = doc.undoCount;
      final bytes = photoBytes(12, 12);
      await importLayerPhotoBytes(doc, bytes, name: 'First');
      expect(
        (doc.layerCount, doc.activeLayer, doc.selectedLayerCount),
        (3, 2, 1),
      );
      expect(doc.layerName(1), 'First');
      expect(doc.layerPhoto(2), isNull);
      expect(doc.undoCount, oldUndo + 1);
      doc.undo();
      expect((doc.layerCount, doc.activeLayer), (1, 0));
      doc.redo();
      final overlay = doc.layerId(2);
      doc.selectLayer(1);
      await importLayerPhotoBytes(doc, bytes, name: 'Second');
      expect(
        (doc.layerCount, doc.activeLayer, doc.selectedLayerCount),
        (4, 3, 1),
      );
      expect(doc.layerName(2), 'Second');
      expect(doc.layerId(3), overlay);
      doc.undo();
      expect((doc.layerCount, doc.activeLayer), (3, 1));
    },
  );

  test(
    'last slot preserves a usable existing paint target or leaves stack unchanged',
    () async {
      final doc = Sketch(width: 128, height: 128);
      while (doc.layerCount < Sketch.maxLayers - 1) {
        doc.addLayer();
      }
      doc.setLayerLocked(doc.activeLayer, true);
      final oldUndo = doc.undoCount;
      final bytes = photoBytes(4, 4);
      await expectLater(
        importLayerPhotoBytes(doc, bytes, name: 'No target'),
        throwsFormatException,
      );
      expect((doc.layerCount, doc.undoCount), (Sketch.maxLayers - 1, oldUndo));
      doc.selectLayer(doc.activeLayer - 1);
      final target = doc.layerId(doc.activeLayer);
      await importLayerPhotoBytes(doc, bytes, name: 'Fits');
      expect(doc.layerCount, Sketch.maxLayers);
      expect(doc.layerName(doc.activeLayer - 1), 'Fits');
      expect(doc.layerId(doc.activeLayer), target);
    },
  );

  testWidgets(
    'cancelled picker leaves the layer stack untouched',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      final doc = Sketch();
      final original = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _CancelPicker();
      addTearDown(() => FilePickerPlatform.instance = original);
      final context = tester.element(find.byType(SizedBox).first);
      expect(await tester.runAsync(() => importLayerPhoto(context, doc)), false);
    },
  );

  test(
    'invalid image data leaves the layer stack untouched',
    () async {
      final doc = Sketch();
      await expectLater(
        importLayerPhotoBytes(
          doc,
          Uint8List.fromList([1, 2, 3]),
          name: 'Broken.png',
        ),
        throwsFormatException,
      );
      expect((doc.layerCount, doc.activeLayer, doc.undoCount), (1, 0, 0));
    },
  );

  test(
    'full layer stack and a media gap reject photo imports atomically',
    () async {
      final bytes = photoBytes(2, 2);
      final full = Sketch();
      while (full.layerCount < Sketch.maxLayers) {
        full.addLayer();
      }
      final oldUndo = full.undoCount;
      await expectLater(
        importLayerPhotoBytes(full, bytes, name: 'No room.png'),
        throwsFormatException,
      );
      expect((full.layerCount, full.undoCount), (Sketch.maxLayers, oldUndo));
      final doc = Sketch()
        ..setFrameMediaTiming(0, sourceTimeUs: 0, durationUs: 100000);
      final asset = VideoAsset('a', 'A', 'video', 'a.mp4', 1000000);
      doc.setVideoEdit(
        VideoEdit({'a': asset}, [VideoClip('c', 'a', 'A', 0, 1000000)]),
      );
      doc.seekVideo(500000);
      expect(doc.mediaDrawingActive, false);
      final undoCount = doc.undoCount;
      await expectLater(
        importLayerPhotoBytes(doc, bytes, name: 'Gap.png'),
        throwsFormatException,
      );
      expect((doc.layerCount, doc.undoCount), (1, undoCount));
    },
  );
}
