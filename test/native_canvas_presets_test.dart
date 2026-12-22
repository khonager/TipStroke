import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/canvas_presets.dart';

void main() {
  test('fresh defaults and earlier Flutter size pairs survive preset changes', () async {
    final root = await Directory.systemTemp.createTemp('flutter-presets');
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/presets.json');
    final fresh = CanvasPresets(file);
    await fresh.load();
    expect(fresh.custom, isEmpty);
    expect(fresh.defaultName, 'Max one-layer square');
    await file.writeAsString('[[640,480]]');
    final saved = CanvasPresets(file);
    await saved.load();
    expect(saved.custom.single.width, 640);
    saved.favorites.add(saved.custom.single.name);
    saved.defaultName = 'Full HD';
    await saved.save();
    final reopened = CanvasPresets(file);
    await reopened.load();
    expect(reopened.custom, saved.custom);
    expect(reopened.favorites, saved.favorites);
    expect(reopened.defaultName, 'Full HD');
  });
}
