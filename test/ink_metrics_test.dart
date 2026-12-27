import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_cases.dart';
import 'package:ink_lab/ink_metrics.dart';
import 'package:ink_lab/ink_mode.dart';

void main() {
  test('peak overlap clips concurrent work without adding nested spans', () {
    final result = peakInkOverlap({
      'phases': {
        'slowestFrame': [3, 120, 20],
        'timeline': {
          'workers': [[0, 20, 30, 111, 115, 119, 130]],
          'spansUs': {'paperPaint': [95, 22], 'syncImage': [102, 5, 111, 3]},
          'omitted': 0,
        },
      },
    });
    expect(result['gapUs'], 20);
    expect(result['workerRasterUs'], 11);
    expect(result['workerApplyUs'], 1);
    expect(result['paperPaintUs'], 17);
    expect(result['syncImageUs'], 8);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  test('reference identifies changed input, pigment and missing baselines', () {
    final job = inkCases([], stress: false).first;
    InkTestSketch paint(InkMode mode, {int? color, double dx = 0}) {
      final doc = InkTestSketch(job, mode);
      if (color != null) doc.color = color;
      for (final (i, p) in job.points.indexed) {
        final pos = p.point + Offset(dx, 0);
        doc.strokeSpeed = p.speed;
        if (i == 0) {
          doc.start(pos, p.pressure, p.tilt, p.direction);
        } else {
          doc.extend(pos, p.pressure, p.tilt, p.direction);
        }
      }
      expect(doc.finish(), isTrue);
      return doc;
    }

    final ref = InkReference();
    final first = ref.compare(paint(InkMode.sliced));
    expect(first['differentPixels'], isNull);
    expect(first['sameInput'], isNull);
    final base = ref.compare(paint(InkMode.baseline));
    expect(base['paintedPixels'], greaterThan(0));
    final same = ref.compare(paint(InkMode.sliced));
    expect(same['differentPixels'], 0);
    expect(same['tileSha256'], base['tileSha256']);
    final other = ref.compare(paint(InkMode.preview, color: 0xff0033dd));
    expect(other['sameInput'], isTrue);
    expect(other['differentPixels'], greaterThan(0));
    expect(other['tileSha256'], isNot(base['tileSha256']));
    final shifted = ref.compare(paint(InkMode.visible, dx: 8));
    expect(shifted['sameInput'], isFalse);
    expect(shifted['differentPixels'], greaterThan(0));
  });

  test(
    'timeout and error never become successful matches or timing samples',
    () {
      InkRow row(String status, int first, int? diff) => {
        'mode': 'baseline',
        'status': status,
        'firstVisibleUs': first,
        'differentPixels': diff,
        'gapsUs': [first, first + 4],
      };
      final summary = inkSummary(
        [
          row('timeout', 99999, 0),
          row('error', 99999, 0),
          row('ok', 2, 3),
          row('ok', 8, null),
          row('ok', 9, 0)..['paintedPixels'] = 0,
        ],
        'Interrupted',
        8,
      );
      expect(summary['timeouts'], 1);
      expect(summary['errors'], 1);
      expect(summary['mismatches'], 1);
      expect(summary['unmatched'], 1);
      expect(summary['noMark'], 1);
      final group = (summary['groups'] as List).single;
      expect(group['firstVisibleUs'], 8);
      expect(group['gapP95Us'], 13);
      expect(group['runs'], 3);
    },
  );

  test('only completed strokes extend the bounded eight-contact check', () {
    const budget = InkTrialBudget(1800, 8);
    const seven = [235000, 580000, 860000, 1120000, 1420000, 1560000, 1730000];
    expect(budget.expired(1800000, seven, 250), isNull);
    expect(budget.expired(2060000, [...seven, 2040000], 520), isNull);
    expect(budget.expired(1800000, [], 90), 'no progress');
    expect(budget.expired(3530000, seven, 310), 'no progress');
    expect(budget.expired(3531000, [...seven, 3530000], 310), 'no progress');
    expect(
      budget.expired(7200000, [1700000, 3300000, 4900000, 6500000], 900),
      'trial',
    );
    expect(budget.expired(1200000, [], 2001), 'frame limit');
    for (final n in [1, 2]) {
      expect(InkTrialBudget(1800, n).expired(1800000, [1500000], 100), 'trial');
      expect(InkTrialBudget(3600, n).expired(3600000, [3500000], 100), 'trial');
    }
  });

  test('a partial burst is a timeout, never a fast completed lift', () {
    final data = inkSummary(
      [
        {
          'status': 'ok',
          'mode': 'baseline',
          'differentPixels': 0,
          'gapsUs': [5],
          'sustained': <String, dynamic>{
            'mode': 'viewport',
            'status': 'timeout',
            'contactsAccepted': 8,
            'commitCount': 7,
            'afterLiftUs': 1621400,
            'timeoutReason': 'no progress',
          },
        },
      ],
      'Complete',
      1,
    );
    expect(data['timeouts'], 0);
    expect(data['sustainedTimeouts'], 1);
    expect(data['headline'], contains('Eight-stroke checks timed out'));
    expect(data['summary'], contains('7 commits · timed out (no progress)'));
    expect(data['summary'], isNot(contains('1621.4')));
  });

  test('follow-up failures stay distinct from completed single strokes', () {
    InkRow trial(InkRow interaction, int delay) => {
      'mode': 'viewport',
      'status': 'ok',
      'paintedPixels': 42,
      'differentPixels': 0,
      'afterLiftUs': delay,
      'drainPeakGapUs': delay ~/ 2,
      'gapsUs': [10, 12],
      'interaction': {'mode': 'viewport', ...interaction},
    };
    final ok = <String, dynamic>{
      'status': 'ok',
      'nextAccepted': true,
      'panMoved': true,
      'commitCount': 2,
      'undoSteps': 2,
      'sameInput': true,
      'paintedPixels': 42,
      'differentPixels': 0,
    };
    expect(inkInteractionOK(ok), true);
    for (final error in <InkRow>[
      {'status': 'timeout'},
      {'sameInput': false},
      {'differentPixels': null},
      {'panMoved': false},
      {'nextAccepted': false},
      {'undoSteps': 1},
      {'paintedPixels': 0},
    ]) {
      final summary = inkSummary(
        [
          trial({...ok, ...error}, 70),
          {...trial(ok, 10)}..remove('interaction'),
        ],
        'Complete',
        2,
      );
      expect(summary['interactionIssues'], 1);
      expect(summary['mismatches'], 0);
      expect(summary['timeouts'], 0);
      final group = (summary['groups'] as List).single;
      expect(group['afterLiftUs'], 10);
      expect(group['p95AfterLiftUs'], 70);
      expect(group['worstAfterLiftUs'], 70);
      expect(group['drainPeakGapUs'], 35);
    }
  });

  test('late timings link by frame ID across trials without guessing gaps', () {
    final log = InkFrameLog();
    final a = <String, dynamic>{'firstVisibleFrame': 2},
        b = <String, dynamic>{};
    log.mark(10, a, 1);
    log.mark(11, a, 2);
    log.mark(21, b, 1);
    FrameTiming timing(int id) => FrameTiming(
      vsyncStart: 0,
      buildStart: 1,
      buildFinish: 3,
      rasterStart: 4,
      rasterFinish: 4 + id,
      rasterFinishWallTime: 100,
      frameNumber: id,
    );
    expect(log.metrics(a)['timedFrames'], 0);
    log.receive([timing(11), timing(99), timing(21), timing(10)]);
    expect(log.metrics(a)['timedFrames'], 2);
    expect(log.metrics(a).containsKey('frameBuildRasterUs'), isFalse);
    a['phases'] = {'timeline': {}};
    expect(log.metrics(a)['frameBuildRasterUs'], [[2, 2, 11], [1, 2, 10]]);
    expect(log.metrics(a)['rasterP95Us'], 11);
    expect(log.metrics(a)['firstVisibleFrameRasterDurationUs'], 11);
    expect(log.metrics(b)['rasterPeakUs'], 21);
    expect(log.metrics(b)['firstVisibleFrameRasterDurationUs'], isNull);
  });

  test(
    'canvas probe ignores tiny readback noise and rejects resized views',
    () {
      final blank = InkReadback(Uint8List(8), 2, 1);
      final stroke = InkReadback(
        Uint8List.fromList([3, 0, 0, 3, 4, 4, 4, 4]),
        2,
        1,
      );
      expect(stroke.difference(blank), 1);
      expect(
        () => stroke.difference(InkReadback(Uint8List(8), 1, 2)),
        throwsStateError,
      );
    },
  );
}
