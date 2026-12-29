import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/progress_settings.dart';
import 'package:ink_lab/progress_replay.dart';
import 'package:ink_lab/sketch.dart';

class _Recording extends ProgressRecording {
  @override
  int get width => 8;
  @override
  int get height => 8;
  _Recording() : super(Directory.systemTemp) {
    bytes = 1024;
  }
  @override
  Future<void> prepareOriginalPlayback() async {}
  @override
  Future<void> configure(ProgressSettings value) async {
    settings = value;
  }

  final frames = List.generate(3, (_) => Completer<Sketch>());
  @override
  int get count => frames.length;
  final requested = <int>[];
  @override
  Future<Sketch> frame(int index) {
    requested.add(index);
    return frames[index].future;
  }
}

void main() {
  for (final size in [const Size(320, 640), const Size(1080, 768)]) {
    testWidgets('Active time is centered only in replay $size', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final clock = ValueNotifier<int?>(3720);
      final recording = _Recording()..frames.first.complete(Sketch(width: 8, height: 8));
      await t.pumpWidget(MaterialApp(
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(padding: const EdgeInsets.only(left: 14),
            textScaler: TextScaler.linear(1.6)), child: child!),
        home: Builder(builder: (ctx) => TextButton(
          onPressed: () => showDrawingProgress(ctx, recording, 'Replay', elapsed: clock),
          child: const Text('Open')))));
      final timer = find.bySemanticsIdentifier('editor-active-time');
      expect(timer, findsNothing);
      await t.tap(find.text('Open'));
      for (int i = 0; i < 80 && timer.evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
        await t.pump(const Duration(milliseconds: 16));
      }
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump();
      expect(find.text('1h02'), findsOneWidget);
      final rect = t.getRect(timer);
      expect(rect.center.dx, closeTo(size.width / 2, .5));
      expect(rect.center.dy, closeTo(t.getCenter(find.byTooltip('Close')).dy, .5));
      expect(rect.right, lessThan(t.getRect(size.width < 400 ? find.byTooltip('Export') : find.text('Export')).left));
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      expect(timer, findsNothing);
    });
  }

  testWidgets('on-canvas replay switches length and carries custom time to export', (t) async {
    final recording = _Recording();
    recording.frames.addAll(List.generate(297, (_) => Completer<Sketch>()));
    recording.frames.first.complete(Sketch(width: 8, height: 8));
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDrawingProgress(context, recording, 'Replay'),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pump();
    for (var i = 0; i < 80 && find.text("1 / 300 steps · 1.0 KiB").evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
      await t.pump(const Duration(milliseconds: 16));
    }
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('00:15'), findsOneWidget);
    await t.tapAt(const Offset(300, 220));
    await t.pump();
    expect(find.text('Export'), findsNothing);
    await t.tapAt(const Offset(300, 220));
    await t.pump();
    Future<void> length(String label) async {
      await t.tap(find.byTooltip('Replay length'));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
    }

    await length('Full · all steps');
    expect(find.text('00:25'), findsOneWidget);
    await length('Custom duration…');
    await t.enterText(find.byType(TextFormField), '8');
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    expect(find.text('00:08'), findsOneWidget);
    await t.tap(find.byTooltip('Playback speed'));
    await t.pumpAndSettle();
    await t.tap(find.text('2×'));
    await t.pumpAndSettle();
    expect(find.text('00:04'), findsOneWidget);
    await t.tap(find.byTooltip('Export format'));
    await t.pumpAndSettle();
    await t.tap(find.text('MP4 video'));
    await t.pumpAndSettle();
    expect(find.text('MP4'), findsOneWidget);
    await t.tap(find.byTooltip('Export size'));
    await t.pumpAndSettle();
    await t.tap(find.text('50% · 4 × 4'));
    await t.pumpAndSettle();
    expect(find.textContaining('4 px'), findsOneWidget);
  });

  for (final full in [true, false]) {
    testWidgets('slow ${full ? "Full" : "Quick"} decode catches up on the presentation clock', (t) async {
      final r = _Recording()..frames.addAll(List.generate(297, (_) => Completer<Sketch>()));
      Sketch state() => Sketch(width: 8, height: 8);
      r.frames.first.complete(state());
      await t.pumpWidget(MaterialApp(home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDrawingProgress(context, r, 'Replay'),
          child: const Text('Open'),
        ),
      )));
      await t.tap(find.text('Open'));
      Future<void> until(bool Function() ready) async {
        for (var i = 0; i < 100 && !ready(); i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await t.pump();
        }
        expect(ready(), isTrue);
      }
      String elapsed() => t.widget<Text>(find.byKey(const ValueKey('replay-elapsed'))).data!;
      bool shown(int n) => find.text('$n / 300 steps · 1.0 KiB').evaluate().isNotEmpty;
      await until(() => shown(1));
      if (full) {
        await t.tap(find.byTooltip('Replay length'));
        await t.pumpAndSettle();
        await t.tap(find.text('Full · all steps'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Playback speed'));
        await t.pumpAndSettle();
        await t.tap(find.text('4×'));
        await t.pumpAndSettle();
      }
      await t.tap(find.byTooltip('Play'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 1500));
      // Only one decode in progress, clock cannot claim an unseen edit.
      expect(r.requested, [0, 1]);
      expect(shown(1), isTrue);
      expect(elapsed(), full ? '00:00.02' : '00:00.06');
      r.frames[1].complete(state());
      await until(() => r.requested.length == 3);
      final catchUp = r.requested.last;
      expect(catchUp, full ? 72 : 30);
      r.frames[catchUp].complete(state());
      await until(() => shown(catchUp + 1));
      expect(elapsed(), '00:01.50');
      await t.tap(find.byTooltip('Pause'));
      await t.pump();
      final pending = r.requested.last;
      r.frames[pending].complete(state());
      await t.pump(const Duration(seconds: 5));
      expect(shown(catchUp + 1), isTrue);
      expect(elapsed(), '00:01.50');
      await t.tap(find.byTooltip('Play'));
      await t.pump();
      await t.pump(const Duration(seconds: 20));
      await until(() => r.requested.last == 299);
      r.frames.last.complete(state());
      await until(() => shown(300));
      expect(elapsed(), full ? '00:06.25' : '00:15.00');
      expect(find.byTooltip('Play'), findsOneWidget);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('recording options are reachable with large text on a phone', (t) async {
    await t.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final recording = _Recording();
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.4)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDrawingProgress(context, recording, 'Replay'),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    final control = find.byTooltip('Recording settings');
    await t.ensureVisible(control);
    await t.pump();
    await t.tap(control);
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    expect(find.text('Recording'), findsOneWidget);
    expect(find.text('Warn at'), findsOneWidget);
    expect(find.text('Default · 100 MB'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    DropdownButton<int> warning() => t.widget<DropdownButton<int>>(find.byType(DropdownButton<int>).last);
    recording.bytes = 99999999;
    await t.pump();
    expect(warning().items!.map((e) => e.value), [-2, 100, 250, 500, 1000, 2000]);
    recording.bytes = 100000000;
    await t.pump();
    expect(warning().items!.map((e) => e.value), [250, 500, 1000, 2000]);
    expect(warning().value, isNull);
    warning().onChanged!(250);
    await t.pump();
    recording.bytes = 2000000000;
    await t.pump();
    expect(warning().onChanged, isNull);
    expect(warning().items, isEmpty);
    await t.tap(find.text('Save'));
    await t.pump();
    expect(recording.settings.warnMB, isNull);
    expect(t.takeException(), isNull);
  });

  testWidgets('scrubbing reports the displayed frame and keeps controls in place', (t) async {
    final recording = _Recording();
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDrawingProgress(context, recording, 'Replay'),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('0 / 3 steps · 1.0 KiB'), findsOneWidget);
    final slider = find.byType(Slider);
    final position = t.getCenter(slider);
    Future<void> waitFor(String label) async {
      for (var i = 0; i < 160 && find.text(label).evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 12)));
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(find.text(label), findsOneWidget);
    }

    recording.frames.first.complete(Sketch(width: 8, height: 8));
    await waitFor('1 / 3 steps · 1.0 KiB');
    expect(t.getCenter(slider), position);
    t.widget<Slider>(slider).onChanged!(1);
    await t.pump();
    t.widget<Slider>(slider).onChanged!(2);
    recording.frames[1].completeError(const FormatException('Damaged skipped step'));
    await t.pump();
    expect(find.text('1 / 3 steps · 1.0 KiB'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    recording.frames.last.complete(Sketch(width: 8, height: 8));
    await waitFor('3 / 3 steps · 1.0 KiB');
    expect(t.getCenter(slider), position);
    expect(find.textContaining('could not be replayed'), findsNothing);
    await t.tap(find.byTooltip('Play'));
    await t.pump();
    await t.tap(find.byTooltip('Restart'));
    await t.pump();
    expect(find.byTooltip('Play'), findsOneWidget);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('warning marks both the canvas actions icon and menu row', (t) async {
    final recording = _Recording();
    for (final size in [const Size(320, 640), const Size(1024, 768)]) {
      await t.binding.setSurfaceSize(size);
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                ProgressWarning(recording: recording, child: const Icon(Icons.more_horiz)),
                ProgressWarning(
                  recording: recording,
                  menu: true,
                  child: const Text('Replay drawing progress'),
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.warning_rounded), findsNothing);
      recording.warning.value = true;
      await t.pump();
      expect(find.byIcon(Icons.warning_rounded), findsNWidgets(2));
      recording.warning.value = false;
      await t.pump();
      expect(find.byIcon(Icons.warning_rounded), findsNothing);
      expect(t.takeException(), isNull);
    }
  });
}
