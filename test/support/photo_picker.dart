import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:image/image.dart' as img;

class FixturePaths extends PathProviderPlatform {
  FixturePaths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

final class FixturePhoto extends PlatformFile {
  FixturePhoto(this.bytes, [this.name = 'Ocean.png']);
  final Uint8List bytes;
  @override
  final String name;
  @override
  Future<int?> length() async => bytes.length;
  @override
  Future<Uint8List> readAsBytes() async => bytes;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FixturePicker extends FilePickerPlatform {
  FixturePhoto? result;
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
    expect(
      type,
      dialogTitle == 'Import palette' ? FileType.any : FileType.image,
    );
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

FixturePicker setupPicker(String path) {
  final original = FilePickerPlatform.instance;
  final paths = PathProviderPlatform.instance;
  final picker = FixturePicker();
  FilePickerPlatform.instance = picker;
  PathProviderPlatform.instance = FixturePaths(path);
  addTearDown(() {
    FilePickerPlatform.instance = original;
    PathProviderPlatform.instance = paths;
  });
  return picker;
}

Uint8List twoColors() {
  final image = img.Image(width: 128, height: 64);
  for (final p in image) {
    p.setRgb(p.x < 64 ? 255 : 0, 0, p.x < 64 ? 0 : 255);
  }
  return img.encodePng(image);
}

Future<void> cropLeftHalf(WidgetTester t) async {
  await waitFor(t, () => find.text('Quick crop').evaluate().isNotEmpty);
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  final rect = t.getRect(
    find.descendant(of: find.byType(Dialog), matching: find.byType(RawImage)),
  );
  await t.dragFrom(rect.centerRight, Offset(-rect.width / 2, 0));
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  expect(find.text('64 × 64 px'), findsOneWidget);
}
