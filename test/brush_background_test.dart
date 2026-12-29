import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/brush_performance.dart';
import 'package:ink_lab/brush_performance_dialog.dart';
import 'package:ink_lab/brush_performance_run.dart';
import 'package:ink_lab/editor_chrome.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const host = MethodChannel('dev.tipstroke/brush-test');
  const timing = BrushTiming(1, 2, 3);
  final probes = [BrushProbe.builtIn('Round', InkNib.direct)];
  Future<void> sendFromHost(String method) async {
    await messenger.handlePlatformMessage(
      host.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
      (_) {},
    );
  }

  tearDown(() {
    tipTest.value = null;
    messenger.setMockMethodCallHandler(host, null);
  });
  testWidgets(
    'hide, draw, lock, resume and reopen a single batch with frozen tip settings',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 530);
      addTearDown(t.view.reset);
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(host, (m) async {
        calls.add(m);
        return m.method == 'start' ? true : null;
      });
      final brush = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      ).first..size = 17;
      var drawing = 0;
      final measured = <double>[];
      final gates = List.generate(6, (_) => Completer<BrushTiming>());
      await t.pumpWidget(
        MaterialApp(
          theme: tipStrokeTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  TextButton(
                    onPressed: () => drawing++,
                    child: const Text('Draw'),
                  ),
                  StudioTestButton(
                    start: () => showBrushPerformance(
                      context,
                      [BrushProbe.library(brush)],
                      measure: (trial) {
                        measured.add(trial.probe.brush!.size);
                        return gates[measured.length - 1].future;
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Test tip performance'));
      await t.pumpAndSettle();
      final run = tipTest.value!;
      expect(find.text('Run in background').hitTestable(), findsOneWidget);
      await t.tap(find.text('Run in background'));
      await t.pumpAndSettle();
      expect(find.byType(BrushPerformanceDialog), findsNothing);
      await t.tap(find.text('Draw'));
      expect(drawing, 1);
      brush.size = 83;
      run.didChangeAppLifecycleState(AppLifecycleState.paused);
      for (final gate in gates.take(3)) {
        gate.complete(timing);
        await t.pump();
      }
      expect(run.completed, 3);
      expect(run.ranOffscreen, isTrue);
      run.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.tap(find.text('Tip test · 3/6'));
      await t.pumpAndSettle();
      expect(find.textContaining('Testing 4 of 6'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      for (final gate in gates.skip(3)) {
        gate.complete(timing);
        await t.pump();
      }
      await t.pumpAndSettle();
      expect(run.finished, isTrue);
      expect(run.completed, 6);
      expect(measured, List.filled(6, 17.0));
      expect(calls.map((m) => m.method), [
        'start',
        ...List.filled(6, 'progress'),
        'finish',
      ]);
      expect(calls.last.arguments, true);
      await t.tap(find.text('View test report'));
      await t.pumpAndSettle();
      expect(find.text('Copy report'), findsOneWidget);
      expect(tipTest.value, same(run));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'stop during one measurement never starts the next size or loses completed rows',
    (t) async {
      final gate = Completer<BrushTiming>();
      var attempts = 0;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(host, (call) async {
        calls.add(call);
        return call.method == 'start' ? true : null;
      });
      final run = BrushPerformanceRun(
        probes,
        'Factory defaults',
        host: host,
        measure: (_) => ++attempts == 1 ? Future.value(timing) : gate.future,
      );
      await t.pumpWidget(
        MaterialApp(home: Scaffold(body: BrushPerformanceDialog.view(run))),
      );
      await t.pumpAndSettle();
      expect(attempts, 2);
      await t.tap(find.text('Stop'));
      await t.pump();
      gate.complete(timing);
      await t.pumpAndSettle();
      expect(run.completed, 1);
      expect(attempts, 2);
      expect(calls.last.method, 'finish');
      expect(calls.last.arguments, false);
      expect(find.text('Copy report'), findsOneWidget);
      expect(find.textContaining('Stopped after 1 of 6'), findsOneWidget);
      expect(find.textContaining('Incomplete'), findsOneWidget);
    },
  );
  testWidgets(
    'notification Stop cancels a hidden batch and releases the host',
    (t) async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(host, (call) async {
        calls.add(call);
        return call.method == 'start' ? true : null;
      });
      final gate = Completer<BrushTiming>();
      var attempts = 0;
      final run = BrushPerformanceRun(
        probes,
        'Current tuning',
        host: host,
        measure: (_) {
          attempts++;
          return gate.future;
        },
      );
      final work = run.start();
      await t.pump();
      run.didChangeAppLifecycleState(AppLifecycleState.paused);
      await sendFromHost('stop');
      expect(run.stopped, isTrue);
      gate.complete(timing);
      await work;
      expect(attempts, 1);
      expect(run.completed, 0);
      expect(calls.map((m) => m.method), ['start', 'finish']);
      expect(calls.last.arguments, false);
    },
  );

  testWidgets('late background expiry invalidates the interrupted size', (
    t,
  ) async {
    messenger.setMockMethodCallHandler(
      host,
      (call) async => call.method == 'start' ? true : null,
    );
    final gate = Completer<BrushTiming>();
    final sizes = <int>[];
    final run = BrushPerformanceRun(
      probes,
      'Visible tips',
      host: host,
      measure: (trial) {
        sizes.add(trial.diameter);
        return sizes.length == 2 ? gate.future : Future.value(timing);
      },
    );
    final work = run.start();
    await t.pump();
    expect(run.completed, 1);
    run.didChangeAppLifecycleState(AppLifecycleState.paused);
    run.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await sendFromHost('suspend');
    gate.complete(const BrushTiming(double.infinity, 1, 1));
    await work;
    expect(run.limited, isTrue);
    expect(sizes, [16, 96, 96, 512, 1024, 4096, 65536]);
    expect(run.results.values.single[96], timing);
  });

  testWidgets('background time denied retries interrupted sample on resume', (
    t,
  ) async {
    messenger.setMockMethodCallHandler(host, (call) async => false);
    final first = Completer<BrushTiming>();
    final sizes = <int>[];
    final run = BrushPerformanceRun(
      probes,
      'Current tuning',
      host: host,
      measure: (trial) {
        sizes.add(trial.diameter);
        return sizes.length == 1 ? first.future : Future.value(timing);
      },
    );
    final work = run.start();
    await t.pump();
    run.didChangeAppLifecycleState(AppLifecycleState.hidden);
    first.complete(const BrushTiming(double.infinity, 1, 1));
    await t.pump();
    expect(run.completed, 0);
    expect(run.paused, isTrue);
    run.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await work;
    expect(sizes, [16, 16, 96, 512, 1024, 4096, 65536]);
    expect(run.results.values.single[16], timing);
  });
}
