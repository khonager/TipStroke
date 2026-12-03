import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/main.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/tip_controls.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

final class _Photo extends PlatformFile {
  _Photo(this.bytes);
  final Uint8List bytes;
  @override
  String get name => 'Ocean.png';
  @override
  Future<int?> length() async => bytes.length;
  @override
  Future<Uint8List> readAsBytes() async => bytes;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Picker extends FilePickerPlatform {
  _Photo? result;
  int visits = 0;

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
    expect(type, FileType.image);
    visits++;
    return result;
  }
}

Future<void> waitFor(WidgetTester t, bool Function() ready) async {
  final deadline = Stopwatch()..start();
  while (!ready() && deadline.elapsed < const Duration(seconds: 25)) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump(const Duration(milliseconds: 30));
  }
  expect(ready(), isTrue);
}

void main() {
  testWidgets(
    'a picked photo can immediately be painted over from the canvas and reopened',
    (t) async {
      final directory = Directory.systemTemp.createTempSync('layer-import');
      addTearDown(() => directory.deleteSync(recursive: true));
      final previousPaths = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _Paths(directory.path);
      addTearDown(() => PathProviderPlatform.instance = previousPaths);
      final file = File('${directory.path}/sketch.bin');
      final store = SketchStore(file);
      await t.runAsync(() => store.save(Sketch(width: 128, height: 128)));
      final originalPicker = FilePickerPlatform.instance;
      final picker = _Picker();
      FilePickerPlatform.instance = picker;
      addTearDown(() => FilePickerPlatform.instance = originalPicker);

      await t.pumpWidget(
        MaterialApp(
          initialRoute: '/drawing',
          routes: {
            '/': (_) => const SizedBox(),
            '/drawing': (_) =>
                DrawingPage(sketchFile: file, brushDirectory: directory),
          },
        ),
      );
      final surface = find.byKey(const ValueKey('drawing-surface'));
      await waitFor(t, () => surface.evaluate().isNotEmpty);
      await t.pumpAndSettle();
      final doc = t.widget<TipControls>(find.byType(TipControls)).doc;
      final paint = doc.layerId(doc.activeLayer);
      final undoCount = doc.undoCount;
      await t.tap(find.byTooltip('Layers'));
      await t.pumpAndSettle();
      final importAction = find.text('Import photo');
      await t.tap(importAction);
      await waitFor(t, () => picker.visits == 1);
      await t.pumpAndSettle();
      expect(
        (doc.layerCount, doc.undoCount, doc.layerId(doc.activeLayer)),
        (1, undoCount, paint),
      );
      const ocean = 0xff2356aa;
      final bytes = img.encodePng(
        img.Image(width: 48, height: 48, numChannels: 4)
          ..clear(img.ColorRgba8(35, 86, 170, 255)),
      );
      picker.result = _Photo(bytes);
      await t.tap(importAction);
      await waitFor(t, () => doc.layerCount == 2);
      expect(picker.visits, 2);
      expect(find.text('Ocean.png'), findsOneWidget);
      expect(doc.layerId(doc.activeLayer), paint);
      expect(doc.compositePixel(64, 64), ocean);

      await t.tap(find.byTooltip('Close layers'));
      await t.pumpAndSettle();
      final pen = await t.startGesture(
        t.getCenter(surface),
        kind: PointerDeviceKind.stylus,
      );
      await t.pump();
      expect(doc.wetStroke, isTrue);
      await pen.moveBy(const Offset(6, 0));
      await pen.up();
      await t.pump();
      final ink = doc.layerPixel(doc.activeLayer, 64, 64);
      expect(ink >>> 24, 255);
      expect(ink, isNot(ocean));
      expect(doc.compositePixel(64, 64), ink);
      expect(doc.layerPixel(0, 64, 64), ocean);

      await t.tap(find.byType(BackButton));
      await waitFor(t, () => surface.evaluate().isEmpty);
      final reopened = Sketch();
      expect(await t.runAsync(() => store.open(reopened)), isTrue);
      expect(reopened.layerId(reopened.activeLayer), paint);
      expect(reopened.layerPhoto(0)!.original, orderedEquals(bytes));
      expect(reopened.compositePixel(64, 64), ink);
      expect(reopened.layerPixel(0, 64, 64), ocean);
      await t.pumpWidget(const SizedBox());
    },
  );
}
