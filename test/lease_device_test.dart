import 'dart:convert';

import 'dart:ui' show Size;

import 'package:flutter/services.dart' show MethodChannel;

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/ink_report.dart';
import 'package:ink_lab/ink_metrics.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

Future<void> openReport(WidgetTester t) async {
  await t.tap(find.byTooltip('Canvas actions'));
  await t.pumpAndSettle();
  await t.ensureVisible(find.text('Brush rendering'));
  await t.pumpAndSettle();
  await t.tap(find.text('Brush rendering'));
  await t.pumpAndSettle();
  await t.ensureVisible(find.text('Compare 4K workers'));
  await t.pumpAndSettle();
  await t.tap(find.text('Compare 4K workers'));
  await t.pump();
}

void main() {
  testWidgets(
    '4K scratch test skips unavailable memory without replacing a report',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final dir = t
          .widget<DrawingPage>(find.byType(DrawingPage))
          .brushDirectory!;
      final store = InkReportStore(dir);
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final before = <String, dynamic>{
        'version': 1,
        'summary': 'previous',
        'rows': <dynamic>[],
      };
      await t.runAsync(() => store.save(before));
      await openReport(t);
      for (
        int n = 0;
        n < 150 && find.textContaining('4K test skipped').evaluate().isEmpty;
        n++
      ) {
        await view.cycle();
      }
      await t.pumpAndSettle();
      expect(find.textContaining('4K test skipped'), findsOneWidget);
      expect(await t.runAsync(store.load), before);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await view.close();
    },
  );

  testWidgets(
    '4K scratch worker comparison verifies both orders without editing the open document',
    (t) async {
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      t.view.devicePixelRatio = 2.5;
      t.view.physicalSize = const Size(2880, 1800);
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final dir = t
          .widget<DrawingPage>(find.byType(DrawingPage))
          .brushDirectory!;
      await t.pumpAndSettle();
      const channel = MethodChannel('dev.tipstroke/media');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async =>
            call.method == 'canvasLayerBytes' ? 32 * 1024 * 1024 : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final doc = view.paper.widget.doc,
          revision = doc.artworkRevision,
          undo = doc.undoToken,
          mode = doc.inkMode;
      await openReport(t);
      final watch = Stopwatch()..start();
      final target = find.text('Rendering report');
      while (watch.elapsed < const Duration(seconds: 255) &&
          target.evaluate().isEmpty) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 9)),
        );
        await t.pump(const Duration(milliseconds: 16));
        final e = t.takeException();
        if (e != null) throw e;
      }
      expect(target, findsWidgets);
      await t.pumpAndSettle();
      final data = (await t.runAsync(() => InkReportStore(dir).load()))!;
      final rows = (data['rows'] as List).cast<InkRow>();
      print('LEASE REPORT ${data['summary']}');

      expect(data['status'], 'Complete');
      expect(data['suite'], 'lease4k');
      expect(
        find.textContaining('Two matched 4K pairs verified'),
        findsWidgets,
      );
      expect(data['comparison'], 'lease-abba-4k-v1');
      expect(rows.map((r) => r['mode']), [
        'baseline',
        'viewport',
        'expandedLease',
        'expandedLease',
        'viewport',
      ]);
      expect(rows.every((r) => r['case'].contains('trial-dual')), true);
      for (final r in rows) {
        expect(r['status'], 'ok', reason: data['summary']);
        expect(r['phaseComplete'], true);
        expect(r['historyMatches'], true);
        expect(r['sameInput'], true);
        expect(r['differentPixels'], 0);
        expect(r['commitCount'], 4);
      }
      for (final r in rows.where((r) => r['mode'] == 'expandedLease')) {
        expect(r['orderedWorker']['expandedLeases'], greaterThan(0));
        expect(r['orderedWorker']['peakLeasedTiles'], greaterThan(96));
      }
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(doc.artworkRevision, revision);
      expect(doc.undoToken, same(undo));
      expect(doc.inkMode, mode);
      expect(data['leaseVerified'], true);
      for (final r in rows) {
        expect(r['usesFallbackBrush'], isTrue);
        expect(r['leaseLayerBytes'], 32 * 1024 * 1024);
        expect(r['contactsAccepted'], 4);
        expect(r['stylusEvents'], 124);
        expect(r['gapP99Us'], isA<int>());
        expect(r['afterLiftUs'], isA<int>());
        expect(r['settledUs'], isA<int>());
        expect(r['tileSha256'], rows.first['tileSha256']);
        expect(r['redoSha256'], rows.first['tileSha256']);
        expect(r['undoSha256'], rows.first['undoSha256']);
        expect(r['inputSha256'], rows.first['inputSha256']);
        if (r['mode'] != 'expandedLease') {
          expect(r['orderedWorker']['expandedLeases'], 0);
        }
      }
      expect(inkSummary(rows, 'Interrupted', 5)['leaseVerified'], false);
      final denied = rows.map((row) => Map<String, dynamic>.of(row)).toList();
      denied[2]['orderedWorker'] = {
        ...denied[2]['orderedWorker'] as Map,
        'expandedLeases': 0,
      };
      expect(inkSummary(denied, 'Complete', 5)['leaseVerified'], false);
      expect(
        utf8.encode(jsonEncode(data)).length,
        inInclusiveRange(1, 1024 * 1024),
      );
      await view.close();
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
