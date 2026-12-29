import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppLifecycleState, Offset, Size;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/ink_mode.dart';
import 'package:ink_lab/ink_report.dart';
import 'package:ink_lab/ink_metrics.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

Future<void> _open(WidgetTester t, String action) async {
  await t.tap(find.byTooltip('Canvas actions'));
  await t.pumpAndSettle();
  await t.ensureVisible(find.text('Brush rendering'));
  await t.pumpAndSettle();
  await t.tap(find.text('Brush rendering'));
  await t.pumpAndSettle();
  await t.ensureVisible(find.text(action));
  await t.pumpAndSettle();
  await t.tap(find.text(action));
  await t.pump();
}

Future<void> _spin(
  WidgetTester t,
  Finder target, {
  Duration? realTimeout,
}) async {
  final watch = Stopwatch()..start();
  int frames = 0;
  while (realTimeout == null ? frames < 1000 : watch.elapsed < realTimeout) {
    if (target.evaluate().isNotEmpty) {
      if (realTimeout != null) {
        print(
          'Report opened after $frames pumps in ${watch.elapsedMilliseconds} ms',
        );
      }
      return;
    }
    frames++;
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 3)),
    );
    await t.pump(const Duration(milliseconds: 16));
    final e = t.takeException();
    if (e != null) throw e;
  }
  expect(
    target,
    findsWidgets,
    reason: 'After $frames pumps in ${watch.elapsedMilliseconds} ms',
  );
}

void main() {
  testWidgets(
    'Run quick test from a drawing, compare all modes and reopen results',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      await t.binding.setSurfaceSize(const Size(390, 844));
      await t.pumpAndSettle();
      final Sketch doc = view.paper.widget.doc;
      final dir = t
          .widget<DrawingPage>(find.byType(DrawingPage))
          .brushDirectory!;
      doc
        ..inkMode = InkMode.stamps
        ..size = 24
        ..color = 0xff223344
        ..start(const Offset(40, 30), 1, 0, 0)
        ..extend(const Offset(68, 54), 1, 0, 0)
        ..finish();
      final token = doc.undoToken,
          revision = doc.artworkRevision,
          ink = doc.read(40, 30);
      await _open(t, 'Run quick test');
      // The worker ports, texture readbacks and report writes use real time.
      // Pump until the completed page appears, bounded by the 45 s quick
      // suite plus publication. Keep every trial budget and assertion below.
      await _spin(
        t,
        find.text('Rendering report'),
        realTimeout: const Duration(seconds: 60),
      );
      await t.pumpAndSettle();

      final data = (await t.runAsync(() => InkReportStore(dir).load()))!;
      print(data['summary']);
      expect(data['status'], 'Complete');
      expect(data['errors'], 0);
      expect(data['timeouts'], 0);
      expect(data['mismatches'], 0);
      final rows = (data['rows'] as List).cast<InkRow>();
      expect(rows.length, greaterThanOrEqualTo(48));
      final probes = rows
          .where((r) => r['case'] == 'burst-65536')
          .map((r) => r['interaction'] as InkRow)
          .toList();
      for (final p in probes) {
        print(
          'FOLLOW ${p['mode']} ${p['status']} down=${p['nextDownUs']} pan=${p['panDispatchUs']} debt=${p['afterLiftUs']} finish=${p['finishUs']} upload=${p['lastCommitToSettledUs']} peak=${p['drainPeakGapUs']} buffered=${p['buffered']} pending=${p['pendingAfterPan']} frames=${p['followingFrames']} committed=${p['commitCount']} undo=${p['undoSteps']} diff=${p['differentPixels']} input=${p['sameInput']}',
        );
      }
      expect(data['interactionChecks'], InkMode.values.length);
      expect(data['interactionIssues'], 0);
      expect(data['queueFullTriggers'], 0);
      expect(data['incompatibleDowns'], 0);
      final bursts = rows.map((r) => r['sustained']).whereType<InkRow>();
      expect(bursts, hasLength(2));
      expect(data['trialBudgetMs'], 1800);
      expect(data['sustainedBudgetMs'], 7200);
      expect(data['sustainedTimeouts'], 0, reason: data['summary']);
      for (final burst in bursts) {
        expect(burst['status'], 'ok', reason: data['summary']);
        expect(burst['contactsAccepted'], 8);
        expect(burst['commitCount'], 8);
        expect(burst['undoSteps'], 8);
        expect(burst['differentPixels'], 0);
        expect(burst['sameInput'], true);
        if (burst['mode'] == 'viewport') {
          expect(burst['queuedContactsPeak'], 7);
          expect(burst['orderedWorker']['completed'], 8);
          expect(burst['orderedWorker']['fallbacks'], 0);
        }
      }
      expect(probes.map((p) => p['tileSha256']).toSet(), hasLength(1));
      expect(probes.map((p) => p['inputSha256']).toSet(), hasLength(1));
      for (final p in probes) {
        expect(inkInteractionOK(p), true);
        expect(p['nextDownUs'], greaterThanOrEqualTo(0));
        expect(p['panDispatchUs'], greaterThanOrEqualTo(0));
        expect(p['drainPeakGapUs'], greaterThanOrEqualTo(p['drainGapP95Us']));
      }
      final follow = probes.singleWhere((p) => p['mode'] == 'viewport');
      expect(follow['buffered'], true);
      expect(follow['pendingAfterPan'], true);
      expect(follow['followingFrames'], greaterThan(0));
      for (final r in rows.where((r) => r['mode'] == 'viewport')) {
        print(
          'VIEW ${r['case']} requested=${r["workerRequested"]} frames=${r["workerFrames"]} queue=${r["queuePeak"]} first=${r["firstVisibleUs"]} commit=${r["commitUs"]} post=${r["afterLiftUs"]} peak=${r["peakGapUs"]}',
        );
      }
      expect(rows.any((r) => r['workerRequested'] == true), isTrue);
      expect(rows.length, data['planned']);
      expect(rows.any((r) => r['resumeCalls'] > 0), true);
      expect(rows.any((r) => r['textureSubmissions'] > 0), true);
      expect(rows.any((r) => r['textureBytes'] > 0), true);
      for (final r in rows) {
        expect(
          r['textureSubmissionPeakUs'],
          lessThanOrEqualTo(r['textureSubmissionUs']),
        );
        expect(r['paperPaints'], greaterThan(0));
        if (r['mode'] != 'viewport') expect(r['spareSlices'], 0);
      }
      expect(rows.any((r) => r['actual'] == 'Row cache'), isTrue);
      expect(rows.any((r) => r['zoom'] > 1 && r['rotation'] != 0), isTrue);
      expect(rows.any((r) => r['firstVisibleUs'] != null), isTrue);
      expect(rows.any((r) => r['settledPng'] != null), isTrue);
      for (final id in rows.map((r) => r['case']).toSet()) {
        final group = rows.where((r) => r['case'] == id);
        expect(
          group.map((r) => r['mode']),
          unorderedEquals(InkMode.values.map((m) => m.name)),
        );
        expect(
          group.map((r) => r['tileSha256']).toSet(),
          hasLength(1),
          reason: id,
        );
        expect(group.map((r) => r['inputSha256']).toSet(), hasLength(1));
        expect(group.map((r) => r['recipeSha256']).toSet(), hasLength(1));
        for (final row in group) {
          expect(row['recipeSha256'], hasLength(64));
          expect(row['engineUs'], greaterThan(0));
          expect(row['commitUs'], greaterThanOrEqualTo(row['engineUs']));
          expect(row['gapP95Us'], lessThanOrEqualTo(row['peakGapUs']));
          expect(row['afterLiftUs'], greaterThanOrEqualTo(0));
          expect(row['actualSeed'], row['seed']);
          expect(row['dispatched'], row['points']);
        }
      }
      String? clipboard;
      final binding = t.binding.defaultBinaryMessenger;
      binding.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData')
          clipboard = call.arguments['text'];
        return null;
      });
      await t.ensureVisible(find.text('Copy summary'));
      await t.pumpAndSettle();
      await t.tap(find.text('Copy summary'));
      await t.pump();
      expect(clipboard, data['summary']);
      binding.setMockMethodCallHandler(SystemChannels.platform, null);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(doc.artworkRevision, revision);
      expect(doc.undoToken, same(token));
      expect(doc.read(40, 30), ink);
      expect(doc.inkMode, InkMode.stamps);
      expect(doc.size, 24);
      expect(doc.color, 0xff223344);
      await _open(t, 'Latest report');
      await _spin(t, find.text('Rendering report'));
      await t.pumpAndSettle();
      expect(find.text(data['headline']), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await view.close();
    },
    timeout: Timeout(Duration(minutes: 3)),
  );

  for (final detailed in [false, true]) {
  final action = detailed ? 'Eight strokes + timeline' : 'Eight-stroke test';
  testWidgets(
    '$action goes through Brush rendering and saves phase details',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final Sketch doc = view.paper.widget.doc;
      final dir = t
          .widget<DrawingPage>(find.byType(DrawingPage))
          .brushDirectory!;
      final old = doc.artworkRevision,
          mode = doc.inkMode,
          token = doc.undoToken;
      await _open(t, action);
      await _spin(
        t,
        find.text('Rendering report'),
        realTimeout: const Duration(seconds: 135),
      );
      await t.pumpAndSettle();
      final data = (await t.runAsync(() => InkReportStore(dir).load()))!;
      print(data['summary']);
      expect(data['suite'], 'phases');
      expect(data['status'], 'Complete');
      final rows = (data['rows'] as List).cast<InkRow>();
      expect(rows, hasLength(6));
      if (detailed) {
        final bytes = await t.runAsync(() => File('${dir.path}/TipStroke-brush-benchmark.json').length());
        print('Timeline report bytes $bytes');
        expect(bytes, inInclusiveRange(1, 1024 * 1024));
        expect(data['timelineVersion'], 1);
      }
      expect(data['device']['displayWidthPx'], isNotNull);
      for (final row in rows) {
        final p = row['phases'] as Map;
        print(
          'PHASE ${row["case"]} ${row["mode"]} events=${row["stylusEvents"]} commits=${row["commitCount"]} gap=${row["peakGapUs"]} wait=${p["peakDebtUs"]} images=${p["imagesReady"]}/${p["imageRequests"]} worker=${row["orderedWorker"]["completed"]}',
        );
        expect(row.containsKey('path'), isFalse);
        expect(row['status'], 'ok', reason: data['summary']);
        expect(row['stylusEvents'], 248);
        expect(row['contactsAccepted'], 8);
        expect(row['commitCount'], 8);
        expect(row['undoSteps'], 8);
        expect(row['phaseComplete'], true);
        if (row['mode'] == 'baseline') {
          final guide = p['orangeTrail'] as Map;
          expect(guide['inputs'], greaterThan(0));
          expect(guide['paints'], greaterThan(0));
          expect(guide['latestQueueToPaint']['count'], guide['paints']);
          expect(guide['latestQueueToPaint']['p95Us'], greaterThanOrEqualTo(0));
          expect(guide['latestQueueToPaint']['p99Us'], lessThanOrEqualTo(
            guide['firstQueueToPaint']['peakUs'],
          ));
        }
        expect(row['differentPixels'], 0);
        expect(row['sameInput'], true);
        expect(row['queueFullTriggers'], 0);
        if (detailed) {
          final trace = p['timeline'] as Map;
          expect(trace['spansUs']['snapshot'], everyElement(greaterThanOrEqualTo(0)));
          expect(trace['originUs'], greaterThan(0));
          expect(trace['spansUs']['input'], hasLength(480));
          expect(trace['spansUs']['lift'], hasLength(16));
          expect(trace['spansUs']['paperPaint'], isNotEmpty);
          expect(trace['spansUs']['snapshot'], isNotEmpty);
          expect(trace['workers'], hasLength(row['orderedWorker']['completed']));
          expect(row['commitsUs'], hasLength(8));
          expect(row['gapP99Us'], greaterThan(0));
        } else {
          expect(p.containsKey('timeline'), isFalse);
        }
        expect(p['debtsUs'], hasLength(8));
        expect(p['idleFrameGapsUs'], hasLength(4));
        expect(
          p['workerContacts'],
          hasLength(row['orderedWorker']['completed']),
        );
        expect(p['slowestFrame'][2], row['peakGapUs']);
        expect(p['costs']['input']['count'], 240);
        expect(p['costs']['lift']['count'], 8);
        expect(p['costs']['finish']['count'], 8);
        expect(p['imagesReady'], greaterThan(0));
        expect(p['lastPaperPaintUs'], greaterThanOrEqualTo(p['lastReadyUs']));
        expect(p['frames'].length + p['omittedFrames'], row['frames']);
      }
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(doc.artworkRevision, old);
      expect(doc.undoToken, same(token));
      expect(doc.inkMode, mode);
      await _open(t, 'Latest report');
      await _spin(t, find.text('Rendering report'));
      await t.pumpAndSettle();
      expect(find.text(data['headline']), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await view.close();
    },
    timeout: Timeout(Duration(minutes: 3)),
  );

  }
  testWidgets(
    'Mask comparison stays on scratch paper and reports both orders',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final Sketch doc = view.paper.widget.doc;
      final dir = t
          .widget<DrawingPage>(find.byType(DrawingPage))
          .brushDirectory!;
      doc
        ..inkMode = InkMode.stamps
        ..start(const Offset(35, 35), 1, 0, 0)
        ..finish();
      final token = doc.undoToken,
          revision = doc.artworkRevision,
          color = doc.read(35, 35);
      await _open(t, 'Compare mask processing');
      await _spin(
        t,
        find.text('Rendering report'),
        realTimeout: const Duration(seconds: 140),
      );
      await t.pumpAndSettle();
      final data = (await t.runAsync(() => InkReportStore(dir).load()))!;
      expect(data['status'], 'Complete');
      expect(data['comparison'], 'mask-word-abba-baab-v1');
      print(data['summary']);
      final rows = (data['rows'] as List).cast<InkRow>();
      expect(rows.map((r) => r['mode']), [
        'baseline','viewport','maskBatch','maskBatch','viewport',
        'maskBatch','viewport','viewport','maskBatch',
      ]);
      for (final key in ['inputSha256','tileSha256','recipeSha256','undoSha256','redoSha256']) {
        expect(rows.first[key], isA<String>());
        expect(rows.map((r) => r[key]).toSet(), hasLength(1));
      }
      for (final r in rows) {
        expect(r['phaseComplete'], true);
        expect(r['historyMatches'], true);
        expect(r['case'], 'trial-dual');
        expect(r['differentPixels'], 0);
        expect(r['peakGapOverlap']['gapUs'], r['peakGapUs']);
        expect(r['maskBatches'], r['mode'] == 'maskBatch'
            ? contains(greaterThan(0)) : isEmpty);
      }
      expect(data['summary'], contains('Four matched mask pairs verified'));
      expect(utf8.encode(jsonEncode(data)).length, inInclusiveRange(1, 1024 * 1024));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(doc.undoToken, same(token));
      expect(doc.artworkRevision, revision);
      expect(doc.read(35, 35), color);
      expect(doc.inkMode, InkMode.stamps);
      await _open(t, 'Latest report');
      await _spin(t, find.text('Rendering report'));
      await t.pumpAndSettle();
      expect(find.textContaining('Standard reference'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await view.close();
    },
    timeout: Timeout(Duration(minutes: 3)),
  );

  testWidgets(
    'Worker comparison stays on scratch paper and reports both orders',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final Sketch doc = view.paper.widget.doc;
      final dir = t
          .widget<DrawingPage>(find.byType(DrawingPage))
          .brushDirectory!;
      doc
        ..inkMode = InkMode.stamps
        ..start(const Offset(35, 35), 1, 0, 0)
        ..finish();
      final token = doc.undoToken,
          revision = doc.artworkRevision,
          color = doc.read(35, 35);
      await _open(t, 'Compare worker timing');
      await _spin(
        t,
        find.text('Rendering report'),
        realTimeout: const Duration(seconds: 140),
      );
      await t.pumpAndSettle();
      final data = (await t.runAsync(() => InkReportStore(dir).load()))!;
      expect(data['status'], 'Complete');
      expect(data['comparison'], 'early-worker-abba-v1');
      expect(data['summary'], contains('Early worker'));
      final rows = (data['rows'] as List).cast<InkRow>();
      expect(rows.map((r) => r['mode']), [
        'baseline',
        'viewport',
        'earlyWorker',
        'earlyWorker',
        'viewport',
      ]);
      expect(rows.map((r) => r['pair']), [0, 1, 1, 2, 2]);
      for (final k in [
        'tileSha256',
        'inputSha256',
        'recipeSha256',
        'undoSha256',
        'redoSha256',
      ]) {
        expect(rows.first[k], isA<String>());
        expect(rows.map((r) => r[k]).toSet(), hasLength(1));
      }
      for (final row in rows) {
        expect(row['usesFallbackBrush'], true);
        expect(row['case'], 'native-oil');
        expect(row['historyMatches'], true);
        expect(row['phaseComplete'], true);
        expect(row['sameInput'], true);
        expect(row['differentPixels'], 0);
        expect(row['gapP99Us'], isA<int>());
        expect(row['redoSha256'], row['tileSha256']);
        expect(row['commitCount'], 8);
        if (row['mode'] == 'earlyWorker') {
          expect(row['heldTurns'], greaterThan(0));
          expect(row['orderedWorker']['completed'], 8);
        } else {
          expect(row.containsKey('heldTurns'), false);
          if (row['mode'] == 'viewport') {
            // The frozen scheduler promotes a contact only if it has
            // already lifted when the preceding contact commits. A faster
            // worker can empty the FIFO during a still-moving contact.
            final lifts = (row['phases']['liftsUs'] as List).cast<int>();
            final commits = (row['commitsUs'] as List).cast<int>();
            final liftedInQueue = [
              for (int i = 1; i < 8; i++)
                if (lifts[i] <= commits[i - 1]) i,
            ];
            expect(liftedInQueue, isNotEmpty);
            expect(row['orderedWorker']['completed'], liftedInQueue.length);
          }
        }
      }
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(doc.undoToken, same(token));
      expect(doc.artworkRevision, revision);
      expect(doc.read(35, 35), color);
      expect(doc.inkMode, InkMode.stamps);
      await _open(t, 'Latest report');
      await _spin(t, find.text('Rendering report'));
      await t.pumpAndSettle();
      expect(find.textContaining('Standard reference'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await view.close();
    },
    timeout: Timeout(Duration(minutes: 3)),
  );
  testWidgets('Cancel the early worker without changing the open sketch', (
    t,
  ) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 256, height: 256));
    final Sketch doc = view.paper.widget.doc;
    final dir = t.widget<DrawingPage>(find.byType(DrawingPage)).brushDirectory!;
    final mode = doc.inkMode, token = doc.undoToken;
    await _open(t, 'Compare worker timing');
    await _spin(
      t,
      find.textContaining('2 of 5  ·  Early worker'),
      realTimeout: const Duration(seconds: 120),
    );
    for (int i = 0; i < 4; i++) {
      await view.cycle();
    }
    await t.tap(find.text('Cancel'));
    await _spin(t, find.text('Rendering report'));
    await t.pumpAndSettle();
    final saved = (await t.runAsync(() => InkReportStore(dir).load()))!;
    expect(saved['status'], 'Cancelled');
    expect(saved['rows'], hasLength(2));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(doc.undoToken, same(token));
    expect(doc.inkMode, mode);
    expect(doc.tiles, isEmpty);
    expect(doc.wetStroke, isFalse);
    await view.close();
  }, timeout: Timeout(Duration(minutes: 3)));

  testWidgets('stress stops cleanly on cancel', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 384, height: 256));
    await t.binding.setSurfaceSize(const Size(1152, 720));
    await t.pumpAndSettle();
    final Sketch doc = view.paper.widget.doc;
    await _open(t, 'Stress test');
    await _spin(t, find.textContaining('of '));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Cancel'));
    await _spin(t, find.text('Rendering report'));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(doc.wetStroke, isFalse);
    expect(doc.tiles, isEmpty);
    expect(doc.undoCount, 0);
    await view.close();
  });

  testWidgets(
    'background keeps completed rows and thermal stop preserves them',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 384, height: 256));
      await t.pumpAndSettle();
      final Sketch doc = view.paper.widget.doc;
      final dir = t
          .widget<DrawingPage>(find.byType(DrawingPage))
          .brushDirectory!;
      await _open(t, 'Stress test');
      await _spin(t, find.textContaining('2 of '));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _spin(t, find.text('Rendering report'));
      await t.pumpAndSettle();
      final partial = (await t.runAsync(() => InkReportStore(dir).load()))!;
      expect(partial['status'], 'Interrupted');
      expect((partial['rows'] as List).length, 2);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      const channel = MethodChannel('dev.tipstroke/brush-test');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'thermal');
        return 3;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await _open(t, 'Run quick test');
      await _spin(t, find.text('Rendering report'));
      await t.pumpAndSettle();
      expect(find.textContaining('Device too warm'), findsOneWidget);
      expect(await t.runAsync(() => InkReportStore(dir).load()), partial);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(doc.tiles, isEmpty);
      expect(doc.undoCount, 0);
      await view.close();
    },
  );

  testWidgets(
    'Latest report retains the source after a bad save and confirms the real download receipt',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      await t.binding.setSurfaceSize(const Size(360, 760));
      await t.pumpAndSettle();
      final dir = t
          .widget<DrawingPage>(find.byType(DrawingPage))
          .brushDirectory!;
      final store = InkReportStore(dir);
      final report = <String, dynamic>{
        'version': 1,
        'summary': 'Last completed report',
        'rows': [],
        'payload': 'Ω' * 281886,
      };
      await t.runAsync(() => store.save(report));
      await _open(t, 'Latest report');
      await _spin(t, find.text('Rendering report'));
      await t.pumpAndSettle();
      final messenger = t.binding.defaultBinaryMessenger;
      const media = MethodChannel('dev.tipstroke/media');
      var count = 0;
      int? length;
      messenger.setMockMethodCallHandler(media, (call) async {
        final args = call.arguments as Map;
        final file = File(args['path']);
        expect(jsonDecode(file.readAsStringSync()), report);
        length = file.lengthSync();
        expect(length, greaterThan(560000));
        expect(args['verifyBytes'], length);
        expect(args['mime'], 'application/json');
        count++;
        if (count == 1) {
          expect(call.method, 'saveFileFromPath');
          throw PlatformException(code: 'export_file');
        }
        expect(call.method, 'saveDownloadFromPath');
        return {'bytes': count == 2 ? 0 : length, 'name': 'benchmark (1).json'};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(media, null));
      for (final action in [
        'Save as…',
        'Save JSON to Downloads',
        'Save JSON to Downloads',
      ]) {
        final control = find.text(action);
        await t.ensureVisible(control);
        await t.pumpAndSettle();
        final previous = count;
        await t.tap(control);
        await t.pump();
        if (previous < 2) {
          await _spin(t, find.textContaining('Save could not be verified'));
          expect(find.textContaining('bytes verified'), findsNothing);
          expect(find.text('Share JSON'), findsOneWidget);
          expect(find.text('Copy summary'), findsOneWidget);
        } else {
          await _spin(t, find.textContaining('bytes verified'));
          expect(
            find.text(
              'Downloads/TipStroke/benchmark (1).json · $length bytes verified',
            ),
            findsOneWidget,
          );
          expect(find.text('Downloaded'), findsOneWidget);
        }
        expect(await t.runAsync(() => store.load()), report);
      }
      expect(count, 3);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await view.close();
    },
  );
}
