import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/ink_phases.dart';

class _Clock extends Stopwatch {
  int us = 0;

  @override
  int get elapsedMicroseconds => us;
}

void main() {
  test('trail measures first and latest queued samples once per paint', () {
    final clock = _Clock();
    final phases = InkPhases(clock, detailed: true);
    phases.trailInput();
    phases.trailPaint();
    expect(phases.report([]), isNot(contains('orangeTrail')));

    clock.start();
    phases.trailInput();
    clock.us = 5;
    phases.trailInput();
    clock.us = 11;
    phases.trailInput();
    clock.us = 19;
    phases.trailPaint();
    clock.us = 20;
    phases.trailPaint();
    phases.trailInput();
    phases.trailPaint();
    clock.stop();
    phases.trailInput();

    final data = jsonDecode(jsonEncode(phases.report([])));
    final trail = data['orangeTrail'];
    expect(trail['inputs'], 4);
    expect(trail['paints'], 2);
    expect(trail['coalescedInputs'], 2);
    expect(trail['pendingInputs'], 0);
    expect(trail['firstQueueToPaint']['peakUs'], 19);
    expect(trail['latestQueueToPaint']['peakUs'], 8);
    expect(trail['latestQueueToPaint']['peakEndUs'], 19);
    expect(data['costs'], isEmpty);
    expect(data['timeline']['spansUs'], isEmpty);
    expect(data['lastPaperPaintUs'], isNull);
  });

  test('reset clears unpainted samples without inventing latency', () {
    final clock = _Clock()..start();
    final phases = InkPhases(clock);
    phases.trailInput();
    phases.trailInput();
    phases.trailClear();
    phases.trailClear();
    phases.trailPaint();
    clock.us = 100;
    phases.trailInput();
    expect(phases.report([])['orangeTrail'], {
      'inputs': 3,
      'paints': 0,
      'coalescedInputs': 0,
      'clearedInputs': 2,
      'pendingInputs': 1,
    });
    clock.us = 103;
    phases.trailPaint();
    final trail = phases.report([])['orangeTrail'];
    expect(trail['firstQueueToPaint']['peakUs'], 3);
    expect(trail['latestQueueToPaint']['peakUs'], 3);
    expect(trail['clearedInputs'], 2);
  });

  test('trail percentiles are bounded but both peaks cover late paints', () {
    final clock = _Clock()..start();
    final phases = InkPhases(clock);
    for (var i = 1; i <= 2049; i++) {
      phases.trailInput();
      clock.us += i;
      phases.trailInput();
      clock.us += i;
      phases.trailPaint();
    }
    final trail = phases.report([])['orangeTrail'];
    expect(trail['coalescedInputs'], 2049);
    final first = trail['firstQueueToPaint'];
    final latest = trail['latestQueueToPaint'];
    expect(first['p95Samples'], 2048);
    expect(latest['p99Samples'], 2048);
    expect(first['p95Us'], 3892);
    expect(first['p99Us'], 4056);
    expect(first['peakUs'], 4098);
    expect(latest['p95Us'], 1946);
    expect(latest['p99Us'], 2028);
    expect(latest['peakUs'], 2049);
  });
}
