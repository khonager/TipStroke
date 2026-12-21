import 'dart:io';

import 'package:file_picker_linux/file_picker_linux.dart'
    show LinuxPlatformFile;
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/timeline_panel.dart';

import 'support/canvas_snapshot.dart';

class _MediaPicker extends FilePickerPlatform {
  _MediaPicker(this.path);
  final String path;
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
  }) async => LinuxPlatformFile.fromPath(path);
}

void main() {
  testWidgets(
    'Canvas actions, import, clip tools and Layers use the same timeline',
    (t) async {
      final view = CanvasSnapshot(t);
      final dir = Directory.systemTemp.createTempSync('timeline-import');
      addTearDown(() => dir.deleteSync(recursive: true));
      final photo = File('${dir.path}/Actor.png')
        ..writeAsBytesSync(img.encodePng(img.Image(width: 16, height: 16)));
      final previous = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _MediaPicker(photo.path);
      addTearDown(() => FilePickerPlatform.instance = previous);
      await view.open(Sketch(width: 64, height: 64));
      final doc = view.paper.widget.doc as Sketch;
      final panel = find.byType(TimelinePanel);
      Future<void> tap(Finder item) async {
        await t.ensureVisible(item);
        await t.pumpAndSettle();
        await t.tap(item);
        await t.pumpAndSettle();
      }

      await tap(find.byTooltip('Canvas actions'));
      await tap(find.text('Video clips'));
      for (
        int i = 0;
        i < 200 && find.byTooltip('Clip options').evaluate().isEmpty;
        i++
      ) {
        await view.cycle();
        await t.pump(const Duration(milliseconds: 25));
      }
      await t.pumpAndSettle();
      final id = doc.videoEdit!.clips.single.id;
      final timeline = t.state<TimelinePanelState>(panel);
      expect(timeline.selectedVideoId, id);
      expect(find.byKey(ValueKey('media-$id')), findsOneWidget);
      expect(find.byTooltip('Close clip tools'), findsNothing);
      await tap(find.byTooltip('Clip options'));
      await tap(find.text('Import and keyframes'));
      expect(find.text('Set transform key'), findsOneWidget);
      expect(find.byTooltip('Play video'), findsNothing);
      expect(find.text('Split here'), findsNothing);
      await tap(find.byTooltip('Close clip tools'));
      expect(timeline.selectedVideoId, id);
      await tap(find.byTooltip('Done'));
      await tap(find.byTooltip('Layers'));
      await tap(find.text('Media track'));
      expect(t.state(panel), same(timeline));
      expect(timeline.selectedVideoId, id);
      await tap(find.byTooltip('Done'));
      await tap(find.byTooltip('Canvas actions'));
      await tap(find.text('Video clips'));
      expect(t.state(panel), same(timeline));
      expect(find.byKey(ValueKey('media-$id')), findsOneWidget);
      expect(find.byTooltip('Close clip tools'), findsNothing);
      await view.close();
    },
  );

  testWidgets(
    'moving selected overlays keeps unselected media fixed and makes a single undo entry',
    (t) async {
      final asset = VideoAsset('p', 'Still', 'image', 'one.png', 1000000);
      final original = VideoEdit(
        {'p': asset},
        [
          VideoClip('main', 'p', 'Main', 0, 1000000),
          VideoClip('first', 'p', 'First', 0, 200000),
          VideoClip('second', 'p', 'Second', 0, 200000),
        ],
        overlayStarts: {'first': 100000, 'second': 500000},
      );
      final doc = Sketch(width: 32, height: 32)..setVideoEdit(original);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TimelinePanel(
              doc: doc,
              change: () {},
              preview: () {},
              playing: (_) {},
            ),
          ),
        ),
      );
      final state = t.state<TimelinePanelState>(find.byType(TimelinePanel));
      state.showVideoTrack('first');
      await t.pumpAndSettle();
      final a = find.byKey(const ValueKey('media-first'));
      final b = find.byKey(const ValueKey('media-second'));
      await t.longPress(a);
      await t.pumpAndSettle();
      await t.tap(b);
      await t.pumpAndSettle();
      await t.drag(a, const Offset(85, 0));
      await t.pumpAndSettle();
      final moved = doc.videoEdit!;
      expect(moved.startUs(0), 0);
      expect(moved.startUs(1), greaterThan(100000));
      expect(moved.startUs(2) - moved.startUs(1), 400000);
      doc.undo();
      expect(doc.videoEdit, same(original));
    },
  );
}
