import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/motion_export.dart';
import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/timeline_panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Sketch sample() {
    final doc = Sketch(width: 32, height: 32);
    for (var i = 1; i < 5; i++) {
      doc.addFrame();
    }
    doc.selectFrame(0);
    return doc;
  }

  test('three passes reuse held cels and round trip through editable files and export', () async {
    final doc = sample()..setFrameDurations(2, 2, 2);
    final ids = List.generate(5, doc.frameId);
    expect(doc.setSectionRepeat(1, 3, 3), isTrue);
    expect(doc.setSectionRepeat(2, 4, 2), isFalse);
    void verify(Sketch s) {
      expect(s.frameCount, 5);
      expect(List.generate(s.frameCount, s.frameId), ids);
      expect(s.totalTicks, 14);
      expect(List.generate(6, s.tickAtFrame), [0, 1, 2, 4, 13, 14]);
      expect(List.generate(14, s.frameAtPlaybackTick), [
        0,
        1,
        2,
        2,
        3,
        1,
        2,
        2,
        3,
        1,
        2,
        2,
        3,
        4,
      ]);
    }

    verify(doc);
    verify(Sketch()..restoreFromDisk(doc.snapshotForDisk()));
    final dir = Directory.systemTemp.createTempSync('repeat');
    addTearDown(() => dir.deleteSync(recursive: true));
    final pack = File('${dir.path}/test.tipstroke');
    writeNativePackages(pack, [(name: 'Loop', drawing: doc.snapshotForDisk())]);
    verify((await openNativePackage(pack)).single.sketch);
    final clip = timelineSource(doc);
    expect(
      [
        for (var i = 0; i < clip.count; i++)
          (await clip.frame(i)).selectedFrame,
      ],
      [0, 1, 2, 3, 1, 2, 3, 1, 2, 3, 4],
    );
    expect(List.generate(clip.count, clip.ticks).reduce((a, b) => a + b), 14);
    doc.setPlaybackMode(PlaybackMode.pingPong);
    final back = timelineSource(doc);
    final ticks = <int>[];
    for (var i = 0; i < back.count; i++) {
      ticks.addAll(
        List.filled(back.ticks(i), (await back.frame(i)).selectedFrame),
      );
    }
    expect(ticks, List.generate(26, doc.frameAtPlaybackTick));
  });
  test('separate repeats follow edits and undo without copying drawings', () {
    final s = sample()
      ..setSectionRepeat(0, 1, 2)
      ..setSectionRepeat(2, 4, 3);
    expect(s.totalTicks, 13);
    s.setFrameDurations(2, 2, 4);
    expect(s.totalTicks, 22);
    s.undo();
    expect(s.totalTicks, 13);
    s.deleteFrames({s.frameId(4)});
    expect(s.totalTicks, 6);
    s.undo();
    expect(s.totalTicks, 13);
    s.setSectionRepeat(2, 4, 1);
    expect(s.totalTicks, 7);
    s.undo();
    expect(s.totalTicks, 13);
  });
  for (final width in [360.0, 1024.0]) {
    testWidgets(
      'tools open above fixed previews, select and repeat at $width',
      (t) async {
        await t.binding.setSurfaceSize(Size(width, 640));
        addTearDown(() => t.binding.setSurfaceSize(null));
        final s = sample();
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: TimelinePanel(
                  doc: s,
                  change: () {},
                  preview: () {},
                  playing: (_) {},
                  bottomDocked: true,
                ),
              ),
            ),
          ),
        );
        await t.tap(find.byTooltip('Expand timeline'));
        await t.pumpAndSettle();
        final frames = find.byType(ChoiceChip);
        final rect = t.getRect(frames.first);
        await t.tap(frames.at(1));
        await t.pumpAndSettle();
        expect(t.getRect(frames.first), rect);
        await t.longPress(frames.at(1));
        await t.pumpAndSettle();
        await t.longPress(frames.at(3));
        await t.pumpAndSettle();
        final repeat = find.byKey(const ValueKey('repeat-section'));
        expect(t.getRect(repeat).bottom, lessThanOrEqualTo(rect.top));
        await t.tap(repeat);
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('More passes'));
        await t.pumpAndSettle();
        expect(t.getRect(frames.first), rect);
        await t.tap(find.byTooltip('Apply repeat'));
        await t.pumpAndSettle();
        expect(s.frameCount, 5);
        expect(s.totalTicks, 11);
        expect(t.getRect(frames.first), rect);
      },
    );
  }
}
