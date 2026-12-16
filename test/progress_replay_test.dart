import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/progress_recording.dart';
import 'package:ink_lab/progress_replay.dart';
import 'package:ink_lab/sketch.dart';

class _Recording extends ProgressRecording {
  _Recording() : super(Directory.systemTemp) {
    bytes = 1024;
  }
  @override
  Future<void> prepareOriginalPlayback() async {}
  bool enabled = false;
  @override
  bool get unlimited => enabled;
  @override
  Future<void> setUnlimited(bool value) async => enabled = value;
  final frames = List.generate(3, (_) => Completer<Sketch>());
  @override
  int get count => frames.length;
  @override
  Future<Sketch> frame(int index) => frames[index].future;
}

void main() {
  testWidgets('unlimited recording is reachable with large text on a phone', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final recording = _Recording();
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(1.4)),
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
    final control = find.byType(Switch);
    await t.ensureVisible(control);
    await t.pump();
    await t.tap(control);
    await t.pump();
    expect(recording.unlimited, isTrue);
    expect(t.widget<Switch>(control).value, isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'scrubbing reports the displayed frame and keeps controls in place',
    (t) async {
      final recording = _Recording();
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showDrawingProgress(context, recording, 'Replay'),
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
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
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
      recording.frames[1].completeError(
        const FormatException('Damaged skipped step'),
      );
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
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
}
